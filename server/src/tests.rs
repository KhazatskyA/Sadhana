use super::*;
use axum::body::{Body, to_bytes};
use tower::ServiceExt;

fn example() -> Value {
    serde_json::from_str(include_str!("../../examples/strength.json")).unwrap()
}
async fn send(
    app: &Router,
    method: &str,
    path: &str,
    auth: &str,
    data: Value,
    status: u16,
) -> (Value, String) {
    let mut request = Request::builder()
        .method(method)
        .uri(format!("/api/{path}"))
        .header("content-type", "application/json");
    if path.starts_with("admin/") {
        request = request.header("x-admin", "1").header("cookie", auth)
    } else {
        request = request.header("x-app-key", auth)
    }
    let response = app
        .clone()
        .oneshot(request.body(Body::from(data.to_string())).unwrap())
        .await
        .unwrap();
    assert_eq!(response.status().as_u16(), status, "{method} {path}");
    let cookie = response
        .headers()
        .get(header::SET_COOKIE)
        .map(|v| v.to_str().unwrap().split(';').next().unwrap().to_owned())
        .unwrap_or_default();
    let body = to_bytes(response.into_body(), LIMIT).await.unwrap();
    (serde_json::from_slice(&body).unwrap_or(Value::Null), cookie)
}

#[tokio::test]
async fn sharing_and_privacy() {
    let db = Connection::open_in_memory().unwrap();
    db.execute_batch(include_str!("schema.sql")).unwrap();
    let password = "testing-password";
    for name in ["one", "two"] {
        add_admin(&db, name, password).unwrap()
    }
    let app = router(db, "key".parse().unwrap(), false);
    macro_rules! call {
        ($method:expr,$path:expr,$auth:expr,$body:expr,$status:expr) => {
            send(&app, $method, $path, $auth, $body, $status).await.0
        };
    }
    let empty = json!({});
    call!("GET", "admin/sets", "", empty.clone(), 401);
    call!("POST", "mobile/sets", "", example(), 401);
    call!(
        "POST",
        "admin/login",
        "",
        json!({"login":"one","password":"wrong"}),
        401
    );
    let (_, one) = send(
        &app,
        "POST",
        "admin/login",
        "",
        json!({"login":"one","password":password}),
        200,
    )
    .await;
    let (_, two) = send(
        &app,
        "POST",
        "admin/login",
        "",
        json!({"login":"two","password":password}),
        200,
    )
    .await;
    let uid = token();
    let submission = json!({"uid":uid,"document":example()});
    call!(
        "POST",
        "mobile/sets",
        "key",
        json!({"uid":"bad","document":example()}),
        422
    );
    let upload = call!("POST", "mobile/sets", "key", submission.clone(), 200);
    assert_eq!(upload["uid"], uid);
    let mut overwrite = submission.clone();
    overwrite["document"]["set"]["rows"][0][0] = json!("overwritten");
    call!("POST", "mobile/sets", "key", overwrite, 409);
    assert_eq!(upload.as_object().unwrap().len(), 1);
    assert_eq!(
        call!("GET", "mobile/sets", "key", empty.clone(), 200)["rows"],
        json!([])
    );
    let doc = call!("POST", "mobile/download", "key", upload.clone(), 200);
    assert_eq!(doc["set"], example()["set"]);
    assert_eq!(doc["steps"], example()["steps"]);
    assert!(doc.get("adminUid").is_none());
    assert_eq!(
        call!("GET", "admin/sets", &two, empty.clone(), 200)["sets"],
        json!([])
    );
    call!("GET", "admin/sets/1", &one, empty.clone(), 404);
    call!("POST", "admin/claim", &two, upload.clone(), 200);
    call!("GET", "admin/sets/1", &one, empty.clone(), 404);
    call!(
        "PUT",
        "admin/sets/1",
        &two,
        json!({"revision":1,"public":true,"document":example()}),
        200
    );
    let public = call!("GET", "mobile/sets", "key", empty.clone(), 200);
    let listed = json!({"uid":public["rows"][0][0]});
    assert_ne!(listed, upload);
    call!(
        "POST",
        "mobile/sets",
        "key",
        json!({"uid":listed["uid"],"document":example()}),
        409
    );
    call!("POST", "admin/claim", &one, listed.clone(), 404);
    call!("POST", "mobile/download", "key", listed.clone(), 200);
    call!(
        "PUT",
        "admin/sets/1",
        &two,
        json!({"revision":2,"public":false,"document":example()}),
        200
    );
    call!("POST", "mobile/download", "key", listed, 404);
    call!("POST", "mobile/download", "key", upload, 200);
    call!("POST", "admin/sets", &one, example(), 200);
    let sets = call!("GET", "admin/sets", &two, empty.clone(), 200);
    assert_eq!(sets["sets"].as_array().unwrap().len(), 1);
    assert_eq!(sets["sets"][0]["mobile"], true);
    let own = call!("GET", "admin/sets/2", &one, empty.clone(), 200);
    let change = json!({"document":example(),"revision":1,"public":true});
    call!("PUT", "admin/sets/2", &one, change.clone(), 200);
    call!("GET", "admin/sets/2", &two, empty.clone(), 404);
    call!("PUT", "admin/sets/2", &two, change.clone(), 404);
    call!("DELETE", "admin/sets/2", &two, json!({"revision":2}), 404);
    let published = call!("GET", "mobile/sets", "key", empty.clone(), 200);
    assert_ne!(published["rows"][0][0], own["uid"]);
    call!("POST", "admin/claim", &two, json!({"uid":own["uid"]}), 404);
    assert_eq!(published["rows"][0][1], example()["set"]["rows"][0][0]);
    let code = json!({"uid":own["adminUid"]});
    call!("POST", "mobile/download", "key", code.clone(), 404);
    call!("POST", "admin/claim", &two, code, 200);
    call!("PUT", "admin/sets/2", &two, change, 409);
    call!(
        "PUT",
        "admin/sets/2",
        &two,
        json!({"document":example(),"revision":2,"public":false}),
        200
    );
    assert_eq!(
        call!("GET", "mobile/sets", "key", empty.clone(), 200)["rows"],
        json!([])
    );
    call!("DELETE", "admin/sets/2", &two, json!({"revision":3}), 200);
    call!("POST", "admin/logout", &one, empty.clone(), 200);
    call!("GET", "admin/sets", &one, empty, 401);
}

#[test]
fn validate() {
    let valid =
        |data| serde_json::from_value::<WireSet>(data).is_ok_and(|set| set.decode().is_some());
    assert!(valid(example()));
    for (path, bad) in [
        ("/set/rows/0/0", json!("  ")),
        ("/version", json!(2)),
        ("/set/rows/0/2", json!("javascript:void(0)")),
        ("/practices/rows/1/0", json!("a")),
        ("/practices/rows/1/8", Value::Null),
        ("/steps/rows/0/1", json!("c")),
        ("/practices/rows/0/3", json!(false)),
        ("/steps/rows/0/2", json!(13)),
    ] {
        let mut data = example();
        *data.pointer_mut(path).unwrap() = bad;
        assert!(!valid(data), "{path}");
    }
    let mut data = example();
    data["entries"] = json!([]);
    assert!(!valid(data));
}

#[tokio::test]
async fn gzip_transfer() {
    use std::io::{Read, Write};
    let db = Connection::open_in_memory().unwrap();
    db.execute_batch(include_str!("schema.sql")).unwrap();
    let app = router(db, "key".parse().unwrap(), false);
    let mut encoder = flate2::write::GzEncoder::new(Vec::new(), flate2::Compression::fast());
    encoder.write_all(example().to_string().as_bytes()).unwrap();
    let req = Request::builder()
        .method("POST")
        .uri("/api/mobile/sets")
        .header("x-app-key", "key")
        .header("content-type", "application/json")
        .header("content-encoding", "gzip")
        .body(Body::from(encoder.finish().unwrap()))
        .unwrap();
    let uploaded = app.clone().oneshot(req).await.unwrap();
    assert_eq!(uploaded.status(), Status::OK);
    let req = Request::builder()
        .method("POST")
        .uri("/api/mobile/download")
        .header("x-app-key", "key")
        .header("content-type", "application/json")
        .header("accept-encoding", "gzip")
        .body(uploaded.into_body())
        .unwrap();
    let resp = app.oneshot(req).await.unwrap();
    assert_eq!(resp.headers()["content-encoding"], "gzip");
    let bytes = to_bytes(resp.into_body(), LIMIT).await.unwrap();
    let mut text = String::new();
    flate2::read::GzDecoder::new(bytes.as_ref())
        .read_to_string(&mut text)
        .unwrap();
    assert!(
        serde_json::from_str::<WireSet>(&text)
            .unwrap()
            .decode()
            .is_some()
    );
}

#[tokio::test]
async fn per_step_intervals_survive_download_and_allow_legacy_clients() {
    let db = Connection::open_in_memory().unwrap();
    db.execute_batch(include_str!("schema.sql")).unwrap();
    let app = router(db, "key".parse().unwrap(), false);
    let mut doc = example();
    doc["version"] = json!(2);
    doc["steps"]["fields"]
        .as_array_mut()
        .unwrap()
        .push(json!("tickSeconds"));
    for (i, ticks) in [Value::Null, json!(0), json!(7)].into_iter().enumerate() {
        doc["steps"]["rows"][i].as_array_mut().unwrap().push(ticks);
    }
    let uid = token();
    send(
        &app,
        "POST",
        "mobile/sets",
        "key",
        json!({"uid":uid,"document":doc}),
        200,
    )
    .await;
    for (request, expected) in [
        (json!({"uid":uid,"maxVersion":2}), doc.clone()),
        (json!({"uid":uid}), example()),
    ] {
        let (download, _) = send(&app, "POST", "mobile/download", "key", request, 200).await;
        assert_eq!(download["version"], expected["version"]);
        assert_eq!(download["steps"], expected["steps"]);
    }
    for invalid in [json!(-1), json!(1.5), json!(2147483648i64)] {
        doc["steps"]["rows"][0][3] = invalid;
        assert!(
            !serde_json::from_value::<WireSet>(doc.clone()).is_ok_and(|set| set.decode().is_some())
        );
    }
}
