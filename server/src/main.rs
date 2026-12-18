mod model;
use argon2::{Argon2, PasswordHash, PasswordHasher, PasswordVerifier, password_hash::SaltString};
use axum::{
    Json, Router,
    extract::{DefaultBodyLimit, Path, Query, Request, State},
    http::{HeaderMap, HeaderValue, StatusCode as Status, header},
    middleware::{self, Next},
    response::{IntoResponse, Response},
    routing::{get, post},
};
use model::{WireSet, document};
use rand::{RngCore, rngs::OsRng};
use rusqlite::{Connection, OptionalExtension, params};
use rustls as _; // Select the ring provider via Cargo features for axum-server.
use serde::Deserialize;
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::{
    env,
    sync::{Arc, Mutex},
    time::{Duration, Instant},
};
use tower_http::{services::ServeDir, set_header::SetResponseHeaderLayer};

const LIMIT: usize = 512 * 1024;
type Reply = Result<Json<Value>, Status>;

struct Budget {
    start: Instant,
    left: u32,
    limit: u32,
}
impl Budget {
    fn new(limit: u32) -> Self {
        Self {
            start: Instant::now(),
            left: limit,
            limit,
        }
    }
    fn take(&mut self) -> Result<(), Status> {
        if self.start.elapsed() >= Duration::from_secs(60) {
            *self = Self::new(self.limit);
        }
        self.left = self.left.checked_sub(1).ok_or(Status::TOO_MANY_REQUESTS)?;
        Ok(())
    }
}

#[derive(Clone)]
struct App {
    db: Arc<Mutex<Connection>>,
    key: HeaderValue,
    secure: bool,
    logins: Arc<Mutex<Budget>>,
    uploads: Arc<Mutex<Budget>>,
    requests: Arc<Mutex<Budget>>,
    hashing: Arc<tokio::sync::Semaphore>,
}
fn internal(e: impl std::fmt::Display) -> Status {
    eprintln!("Storage error: {e}");
    Status::INTERNAL_SERVER_ERROR
}
fn token() -> String {
    let mut bytes = [0u8; 24];
    OsRng.fill_bytes(&mut bytes);
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}
fn add_admin(
    db: &Connection,
    login: &str,
    password: &str,
) -> Result<(), Box<dyn std::error::Error>> {
    if login.is_empty()
        || login.len() > 64
        || login.trim() != login
        || !(12..=256).contains(&password.len())
    {
        return Err("Expected login (1-64 bytes) and password (12-256 bytes)".into());
    }
    let hash = Argon2::default()
        .hash_password(password.as_bytes(), &SaltString::generate(&mut OsRng))
        .map_err(|_| "Password hashing failed")?
        .to_string();
    db.execute(
        "INSERT INTO admins(login,password_hash) VALUES(?,?)",
        params![login, hash],
    )?;
    Ok(())
}

#[tokio::main(worker_threads = 2)]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    let db = Connection::open(env::var("SADHANA_DB").unwrap_or("sadhana.sqlite".into()))?;
    db.execute_batch(include_str!("schema.sql"))?;
    if let Some(cmd) = env::args().nth(1) {
        if cmd != "add-admin" {
            return Err("Usage: sadhana-server add-admin LOGIN < password-file".into());
        }
        let mut password = String::new();
        std::io::stdin().read_line(&mut password)?;
        return add_admin(
            &db,
            &env::args().nth(2).ok_or("Missing login")?,
            password.trim_end_matches(['\r', '\n']),
        );
    }
    let key = env::var("SADHANA_APP_KEY")?;
    if key.trim().len() < 32 {
        return Err("Set SADHANA_APP_KEY to a random key of at least 32 characters".into());
    }
    let addr = env::var("SADHANA_BIND").unwrap_or("127.0.0.1:8787".into());
    let listener = tokio::net::TcpListener::bind(&addr).await?;
    let secure = env::var("SADHANA_LOCAL_HTTP").as_deref() != Ok("1");
    if !secure && !listener.local_addr()?.ip().is_loopback() {
        return Err("Local HTTP requires loopback".into());
    }
    let app = router(db, key.parse()?, secure);
    match (
        env::var_os("SADHANA_TLS_CERT"),
        env::var_os("SADHANA_TLS_KEY"),
    ) {
        (Some(cert), Some(key)) if secure => {
            let config = axum_server::tls_rustls::RustlsConfig::from_pem_file(cert, key).await?;
            println!("Sadhana listening on https://{addr}");
            axum_server::from_tcp_rustls(listener.into_std()?, config)?
                .serve(app.into_make_service())
                .await?;
        }
        (None, None) => {
            println!("Sadhana listening on http://{addr}");
            axum::serve(listener, app).await?;
        }
        _ => {
            return Err(
                "Set both SADHANA_TLS_CERT and SADHANA_TLS_KEY without SADHANA_LOCAL_HTTP".into(),
            );
        }
    }
    Ok(())
}
fn router(db: Connection, key: HeaderValue, secure: bool) -> Router {
    let state = App {
        db: Arc::new(Mutex::new(db)),
        key,
        secure,
        logins: Arc::new(Mutex::new(Budget::new(20))),
        uploads: Arc::new(Mutex::new(Budget::new(30))),
        requests: Arc::new(Mutex::new(Budget::new(600))),
        hashing: Arc::new(tokio::sync::Semaphore::new(1)),
    };
    let mobile = Router::new()
        .route("/sets", get(public).post(upload))
        .route("/download", post(download))
        .route_layer(middleware::from_fn_with_state(state.clone(), app_key));
    let admin = Router::new()
        .route("/login", post(login))
        .route("/logout", post(logout))
        .route("/sets", get(list).post(create))
        .route("/sets/{id}", get(detail).put(update).delete(remove))
        .route("/claim", post(claim))
        .route_layer(middleware::from_fn_with_state(state.clone(), authorize));
    Router::new()
        .nest("/api/mobile", mobile)
        .nest("/api/admin", admin)
        .fallback_service(ServeDir::new(
            env::var("SADHANA_STATIC").unwrap_or("../admin/dist".into()),
        ))
        .layer(DefaultBodyLimit::max(LIMIT + 1024))
        .layer(tower_http::decompression::RequestDecompressionLayer::new().gzip(true))
        .layer(tower_http::limit::RequestBodyLimitLayer::new(LIMIT + 4096))
        .layer(tower_http::compression::CompressionLayer::new().gzip(true))
        .layer(SetResponseHeaderLayer::overriding(
            header::CACHE_CONTROL,
            HeaderValue::from_static("no-store"),
        ))
        .layer(SetResponseHeaderLayer::overriding(
            header::CONTENT_SECURITY_POLICY,
            HeaderValue::from_static(
                "default-src 'self'; frame-ancestors 'none'; base-uri 'none'; object-src 'none'",
            ),
        ))
        .with_state(state)
}

async fn app_key(State(app): State<App>, req: Request, next: Next) -> Result<Response, Status> {
    if req.headers().get("x-app-key") != Some(&app.key) {
        return Err(Status::UNAUTHORIZED);
    }
    app.requests.lock().map_err(internal)?.take()?;
    Ok(next.run(req).await)
}
fn session(headers: &HeaderMap) -> Result<Vec<u8>, Status> {
    let id = headers
        .get(header::COOKIE)
        .and_then(|v| v.to_str().ok())
        .and_then(|s| s.split(';').find_map(|s| s.trim().strip_prefix("sadhana=")))
        .ok_or(Status::UNAUTHORIZED)?;
    Ok(Sha256::digest(id.as_bytes()).to_vec())
}
async fn authorize(
    State(app): State<App>,
    mut req: Request,
    next: Next,
) -> Result<Response, Status> {
    // Require a non-simple header. No cross-origin requests are granted.
    if req.headers().get("x-admin").and_then(|v| v.to_str().ok()) != Some("1") {
        return Err(Status::FORBIDDEN);
    }
    if req.uri().path() != "/login" {
        let digest = session(req.headers())?;
        let id: i64 = app
            .db
            .lock()
            .map_err(internal)?
            .query_row(
                "SELECT admin FROM sessions WHERE digest=? AND expires>unixepoch()",
                [digest],
                |r| r.get(0),
            )
            .optional()
            .map_err(internal)?
            .ok_or(Status::UNAUTHORIZED)?;
        req.extensions_mut().insert(id);
    }
    Ok(next.run(req).await)
}
#[derive(Deserialize)]
struct Credentials {
    login: String,
    password: String,
}
fn cookie(app: &App, value: &str, age: u32) -> String {
    format!(
        "sadhana={value}; Path=/api/admin; HttpOnly; SameSite=Strict; Max-Age={age}{}",
        if app.secure { "; Secure" } else { "" }
    )
}
async fn login(State(app): State<App>, Json(data): Json<Credentials>) -> Result<Response, Status> {
    app.logins.lock().map_err(internal)?.take()?;
    if data.password.len() > 256 || data.login.len() > 64 {
        return Err(Status::BAD_REQUEST);
    }
    let (id, hash): (i64, String) = app
        .db
        .lock()
        .map_err(internal)?
        .query_row(
            "SELECT id,password_hash FROM admins WHERE login=?",
            [data.login],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )
        .optional()
        .map_err(internal)?
        .ok_or(Status::UNAUTHORIZED)?;
    let guard = app
        .hashing
        .clone()
        .try_acquire_owned()
        .map_err(|_| Status::TOO_MANY_REQUESTS)?;
    let valid = tokio::task::spawn_blocking(move || {
        let _guard = guard;
        PasswordHash::new(&hash).is_ok_and(|hash| {
            Argon2::default()
                .verify_password(data.password.as_bytes(), &hash)
                .is_ok()
        })
    })
    .await
    .map_err(internal)?;
    if !valid {
        return Err(Status::UNAUTHORIZED);
    }
    let token = token();
    let db = app.db.lock().map_err(internal)?;
    db.execute("DELETE FROM sessions WHERE expires<=unixepoch()", [])
        .map_err(internal)?;
    db.execute(
        "INSERT INTO sessions VALUES(?,?,unixepoch()+28800)",
        params![Sha256::digest(&token).to_vec(), id],
    )
    .map_err(internal)?;
    Ok((
        [(header::SET_COOKIE, cookie(&app, &token, 28800))],
        Json(json!({})),
    )
        .into_response())
}
async fn logout(State(app): State<App>, headers: HeaderMap) -> Result<Response, Status> {
    app.db
        .lock()
        .map_err(internal)?
        .execute("DELETE FROM sessions WHERE digest=?", [session(&headers)?])
        .map_err(internal)?;
    Ok(([(header::SET_COOKIE, cookie(&app, "", 0))], Json(json!({}))).into_response())
}

use axum::Extension;
#[derive(Deserialize)]
struct Code {
    uid: String,
    #[serde(default, rename = "maxVersion")]
    max_version: u8,
}
#[derive(Deserialize)]
struct Page {
    #[serde(default)]
    offset: u32,
}

fn insert(app: App, admin: Option<i64>, document: WireSet, uid: Option<String>) -> Reply {
    let data = document.decode().ok_or(Status::UNPROCESSABLE_ENTITY)?;
    let mut db = app.db.lock().map_err(internal)?;
    let tx = db.transaction().map_err(internal)?;
    let uid = uid.unwrap_or_else(token);
    // A public download code must never be usable to shadow another set.
    if tx
        .query_row(
            "SELECT EXISTS(SELECT 1 FROM sets WHERE uid=?1 OR public_uid=?1 OR admin_uid=?1)",
            [&uid],
            |r| r.get::<_, bool>(0),
        )
        .map_err(internal)?
    {
        return Err(Status::CONFLICT);
    }
    tx.execute(
        "INSERT INTO sets(uid,admin_uid,public_uid,mobile,name,description,url) VALUES(?,?,?,?,?,?,?)",
        params![uid,token(),token(),admin.is_none(),data.name,data.description,data.url],
    )
    .map_err(internal)?;
    let id = tx.last_insert_rowid();
    data.write_members(&tx, id).map_err(internal)?;
    check_size(&tx, id)?;
    if let Some(editor) = admin {
        tx.execute("INSERT INTO editors VALUES(?,?)", params![editor, id])
            .map_err(internal)?;
    }
    tx.commit().map_err(internal)?;
    Ok(Json(if admin.is_some() {
        json!({"id":id})
    } else {
        json!({"uid":uid})
    }))
}
#[derive(Deserialize)]
#[serde(untagged, deny_unknown_fields)]
enum Upload {
    WithUid { uid: String, document: WireSet },
    Legacy(WireSet),
}

async fn upload(State(app): State<App>, Json(data): Json<Upload>) -> Reply {
    app.uploads.lock().map_err(internal)?.take()?;
    match data {
        Upload::Legacy(document) => insert(app, None, document, None),
        Upload::WithUid { uid, document } => {
            if uid.len() != 48 || !uid.bytes().all(|c| matches!(c, b'0'..=b'9' | b'a'..=b'f')) {
                return Err(Status::UNPROCESSABLE_ENTITY);
            }
            insert(app, None, document, Some(uid))
        }
    }
}
fn check_size(db: &Connection, id: i64) -> Result<(), Status> {
    if serde_json::to_vec(&document(db, id, true).map_err(internal)?)
        .map_err(internal)?
        .len()
        > LIMIT
    {
        return Err(Status::PAYLOAD_TOO_LARGE);
    }
    Ok(())
}
async fn download(State(app): State<App>, Json(code): Json<Code>) -> Reply {
    let db = app.db.lock().map_err(internal)?;
    let id: i64 = db
        .query_row(
            "SELECT id FROM sets WHERE uid=?1 OR (public=1 AND public_uid=?1)",
            [code.uid],
            |r| r.get(0),
        )
        .optional()
        .map_err(internal)?
        .ok_or(Status::NOT_FOUND)?;
    Ok(Json(
        document(&db, id, code.max_version >= 2).map_err(internal)?,
    ))
}
async fn public(State(app): State<App>, Query(page): Query<Page>) -> Reply {
    let db = app.db.lock().map_err(internal)?;
    let mut query = db
        .prepare(
            "SELECT public_uid,name,substr(description,1,160),
        (SELECT count(*) FROM practices WHERE set_id=sets.id)
        FROM sets WHERE public=1 ORDER BY id DESC LIMIT 50 OFFSET ?",
        )
        .map_err(internal)?;
    let rows = query
        .query_map([page.offset], |r| {
            Ok((
                r.get::<_, String>(0)?,
                r.get::<_, String>(1)?,
                r.get::<_, String>(2)?,
                r.get::<_, i64>(3)?,
            ))
        })
        .map_err(internal)?
        .collect::<Result<Vec<_>, _>>()
        .map_err(internal)?;
    Ok(Json(
        json!({"fields":["uid","name","description","count"],"rows":rows}),
    ))
}
async fn create(
    State(app): State<App>,
    Extension(admin): Extension<i64>,
    Json(data): Json<WireSet>,
) -> Reply {
    insert(app, Some(admin), data, None)
}
async fn claim(
    State(app): State<App>,
    Extension(admin): Extension<i64>,
    Json(code): Json<Code>,
) -> Reply {
    let db = app.db.lock().map_err(internal)?;
    let id: i64 = db
        .query_row(
            "SELECT id FROM sets WHERE admin_uid=?1 OR (mobile=1 AND uid=?1)",
            [code.uid],
            |r| r.get(0),
        )
        .optional()
        .map_err(internal)?
        .ok_or(Status::NOT_FOUND)?;
    db.execute(
        "INSERT OR IGNORE INTO editors VALUES(?,?)",
        params![admin, id],
    )
    .map_err(internal)?;
    Ok(Json(json!({"id":id})))
}

const ACCESS: &str = "id IN (SELECT set_id FROM editors WHERE admin=?1)";
async fn list(State(app): State<App>, Extension(admin): Extension<i64>) -> Reply {
    let db = app.db.lock().map_err(internal)?;
    let mut query = db
        .prepare(&format!(
            "SELECT id,name,mobile,public,(SELECT count(*) FROM practices WHERE set_id=sets.id)
        FROM sets WHERE {ACCESS} ORDER BY id DESC"
        ))
        .map_err(internal)?;
    let sets = query
        .query_map([admin], |r| {
            Ok(json!({
                "id":r.get::<_,i64>(0)?,"name":r.get::<_,String>(1)?,"mobile":r.get::<_,bool>(2)?,
                "public":r.get::<_,bool>(3)?,"count":r.get::<_,i64>(4)?
            }))
        })
        .map_err(internal)?
        .collect::<Result<Vec<_>, _>>()
        .map_err(internal)?;
    let login: String = db
        .query_row("SELECT login FROM admins WHERE id=?", [admin], |r| r.get(0))
        .map_err(internal)?;
    Ok(Json(json!({"login":login,"sets":sets})))
}
async fn detail(
    State(app): State<App>,
    Extension(admin): Extension<i64>,
    Path(id): Path<i64>,
) -> Reply {
    let db = app.db.lock().map_err(internal)?;
    let mut value=db.query_row(&format!("SELECT uid,admin_uid,mobile,public,revision FROM sets WHERE {ACCESS} AND id=?2"),
        [admin,id],|r|Ok(json!({"id":id,"uid":r.get::<_,String>(0)?,"adminUid":r.get::<_,String>(1)?,
            "mobile":r.get::<_,bool>(2)?,"public":r.get::<_,bool>(3)?,"revision":r.get::<_,i64>(4)?})))
        .optional().map_err(internal)?.ok_or(Status::NOT_FOUND)?;
    value["document"] = document(&db, id, true).map_err(internal)?;
    Ok(Json(value))
}
#[derive(Deserialize)]
struct Change {
    revision: i64,
    public: bool,
    document: WireSet,
}
#[derive(Deserialize)]
struct Revision {
    revision: i64,
}

fn check_revision(db: &Connection, admin: i64, id: i64, revision: i64) -> Result<(), Status> {
    let current: i64 = db
        .query_row(
            &format!("SELECT revision FROM sets WHERE {ACCESS} AND id=?2"),
            [admin, id],
            |r| r.get(0),
        )
        .optional()
        .map_err(internal)?
        .ok_or(Status::NOT_FOUND)?;
    if revision != current {
        return Err(Status::CONFLICT);
    }
    Ok(())
}
async fn update(
    State(app): State<App>,
    Extension(admin): Extension<i64>,
    Path(id): Path<i64>,
    Json(data): Json<Change>,
) -> Reply {
    let doc = data.document.decode().ok_or(Status::UNPROCESSABLE_ENTITY)?;
    let mut db = app.db.lock().map_err(internal)?;
    let tx = db.transaction().map_err(internal)?;
    check_revision(&tx, admin, id, data.revision)?;
    tx.execute(
        "UPDATE sets SET public=?,name=?,description=?,url=?,revision=revision+1 WHERE id=?",
        params![data.public, doc.name, doc.description, doc.url, id],
    )
    .map_err(internal)?;
    doc.write_members(&tx, id).map_err(internal)?;
    check_size(&tx, id)?;
    tx.commit().map_err(internal)?;
    Ok(Json(json!({"id":id})))
}
async fn remove(
    State(app): State<App>,
    Extension(admin): Extension<i64>,
    Path(id): Path<i64>,
    Json(data): Json<Revision>,
) -> Reply {
    let db = app.db.lock().map_err(internal)?;
    check_revision(&db, admin, id, data.revision)?;
    db.execute("DELETE FROM sets WHERE id=?", [id])
        .map_err(internal)?;
    Ok(Json(json!({})))
}

#[cfg(test)]
mod tests;
