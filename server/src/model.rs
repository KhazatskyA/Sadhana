use rusqlite::{Connection, Transaction, params};
use serde::Deserialize;
use serde_json::{Value, json};
use std::collections::HashMap;
use url::Url;

pub struct PracticeSet {
    pub name: String,
    pub description: String,
    pub url: String,
    practices: Vec<Practice>,
}

struct Practice {
    id: String,
    ru: String,
    en: String,
    timed: bool,
    supports_ticks: bool,
    ticks_by_default: bool,
    source: String,
    coefficient: f64,
    unit_label: Option<String>,
    steps: Vec<Step>,
}

struct Step {
    practice_id: String,
    seconds: i32,
    tick_seconds: Option<i32>,
}

fn title(s: &str) -> bool {
    !s.trim().is_empty() && s.encode_utf16().count() <= 200
}

impl PracticeSet {
    pub fn valid(&self) -> bool {
        if !title(&self.name)
            || self.description.encode_utf16().count() > 4000
            || self.practices.len() > 500
            || self.url.encode_utf16().count() > 2048
            || (!self.url.is_empty()
                && (!(self.url.starts_with("http://") || self.url.starts_with("https://"))
                    || self.url.contains(char::is_whitespace)
                    || self.url.contains('\\')
                    || self
                        .url
                        .split_once("://")
                        .is_none_or(|(_, rest)| rest.starts_with('/'))
                    || !Url::parse(&self.url).is_ok_and(|url| {
                        url.has_host() && url.username().is_empty() && url.password().is_none()
                    })))
        {
            return false;
        }
        let mut members = HashMap::new();
        for p in &self.practices {
            if p.id.is_empty()
                || p.id.len() > 64
                || !p
                    .id
                    .bytes()
                    .all(|c| c.is_ascii_alphanumeric() || matches!(c, b'-' | b'_'))
                || members
                    .insert(&p.id, p.timed && p.steps.is_empty())
                    .is_some()
                || !title(&p.ru)
                || !title(&p.en)
                || !(0.0..=1_000_000.0).contains(&p.coefficient)
                || !matches!(
                    p.source.as_str(),
                    "completion" | "minutes" | "quantity" | "kilometers"
                )
                || p.unit_label.as_deref().is_some_and(|s| !title(s))
                || (p.source == "quantity" && p.unit_label.is_none())
                || (p.supports_ticks && !p.timed)
                || (p.ticks_by_default && !p.supports_ticks)
                || (!p.steps.is_empty() && (!p.timed || p.supports_ticks || p.steps.len() > 500))
            {
                return false;
            }
        }
        self.practices.iter().flat_map(|p| &p.steps).all(|s| {
            s.tick_seconds.is_none_or(|t| t >= 0)
                && s.seconds >= 60
                && s.seconds % 60 == 0
                && members.get(&s.practice_id) == Some(&true)
        })
    }
}

// A column list occurs once per table. Rows retain practice and step order.
const META: &[&str] = &["name", "description", "url"];
const PRACTICE: &[&str] = &[
    "id",
    "ru",
    "en",
    "timed",
    "supportsTicks",
    "ticksByDefault",
    "source",
    "coefficient",
    "unitLabel",
];
const STEP: &[&str] = &["parentId", "practiceId", "seconds"];
const TIMED_STEP: &[&str] = &["parentId", "practiceId", "seconds", "tickSeconds"];

#[derive(Deserialize)]
#[serde(untagged)]
enum StepRow {
    Legacy(String, String, i32),
    Ticks(String, String, i32, Option<i32>),
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct WireSet {
    version: u8,
    set: Table<(String, String, String)>,
    practices: Table<PracticeRow>,
    steps: Table<StepRow>,
}
type PracticeRow = (
    String,
    String,
    String,
    bool,
    bool,
    bool,
    String,
    f64,
    Option<String>,
);
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Table<T> {
    fields: Vec<String>,
    rows: Vec<T>,
}

impl WireSet {
    pub fn decode(self) -> Option<PracticeSet> {
        let fields = match self.version {
            1 => STEP,
            2 => TIMED_STEP,
            _ => return None,
        };
        if self.set.fields != META
            || self.practices.fields != PRACTICE
            || self.steps.fields != fields
            || self.set.rows.len() != 1
            || self.practices.rows.len() > 500
        {
            return None;
        }
        let (name, description, url) = self.set.rows.into_iter().next()?;
        let mut practices = Vec::new();
        let mut index = HashMap::new();
        for (
            id,
            ru,
            en,
            timed,
            supports_ticks,
            ticks_by_default,
            source,
            coefficient,
            unit_label,
        ) in self.practices.rows
        {
            index.insert(id.clone(), practices.len());
            practices.push(Practice {
                id,
                ru,
                en,
                timed,
                supports_ticks,
                ticks_by_default,
                source,
                coefficient,
                unit_label,
                steps: vec![],
            });
        }
        for row in self.steps.rows {
            let (parent, practice_id, seconds, tick_seconds) = match (self.version, row) {
                (1, StepRow::Legacy(p, id, duration)) => (p, id, duration, None),
                (2, StepRow::Ticks(p, id, duration, ticks)) => (p, id, duration, ticks),
                _ => return None,
            };
            practices[*index.get(&parent)?].steps.push(Step {
                practice_id,
                seconds,
                tick_seconds,
            });
        }
        let doc = PracticeSet {
            name,
            description,
            url,
            practices,
        };
        doc.valid().then_some(doc)
    }
}

impl PracticeSet {
    pub fn write_members(&self, tx: &Transaction, id: i64) -> rusqlite::Result<()> {
        tx.execute("DELETE FROM practices WHERE set_id=?", [id])?;
        let mut practice=tx.prepare("INSERT INTO practices(set_id,id,position,ru,en,timed,supports_ticks,ticks_by_default,source,coefficient,unit_label)
            VALUES(?,?,?,?,?,?,?,?,?,?,?)")?;
        for (i, p) in self.practices.iter().enumerate() {
            practice.execute(params![
                id,
                p.id,
                i,
                p.ru,
                p.en,
                p.timed,
                p.supports_ticks,
                p.ticks_by_default,
                p.source,
                p.coefficient,
                p.unit_label
            ])?;
        }
        let mut step = tx.prepare(
            "INSERT INTO steps(set_id,parent_id,position,practice_id,seconds) VALUES(?,?,?,?,?)",
        )?;
        let mut ticks = tx.prepare(
            "INSERT INTO step_ticks(set_id,parent_id,position,tick_seconds) VALUES(?,?,?,?)",
        )?;
        for p in &self.practices {
            for (i, s) in p.steps.iter().enumerate() {
                step.execute(params![id, p.id, i, s.practice_id, s.seconds])?;
                if let Some(interval) = s.tick_seconds {
                    ticks.execute(params![id, p.id, i, interval])?;
                }
            }
        }
        Ok(())
    }
}

pub fn document(db: &Connection, id: i64, include_ticks: bool) -> rusqlite::Result<Value> {
    let meta = db.query_row(
        "SELECT name,description,url FROM sets WHERE id=?",
        [id],
        |r| {
            Ok((
                r.get::<_, String>(0)?,
                r.get::<_, String>(1)?,
                r.get::<_, String>(2)?,
            ))
        },
    )?;
    let mut practices = db.prepare(
        "SELECT id,ru,en,timed,supports_ticks,ticks_by_default,source,coefficient,unit_label
        FROM practices WHERE set_id=? ORDER BY position",
    )?;
    let rows = practices
        .query_map([id], |r| -> rusqlite::Result<PracticeRow> {
            Ok((
                r.get(0)?,
                r.get(1)?,
                r.get(2)?,
                r.get(3)?,
                r.get(4)?,
                r.get(5)?,
                r.get(6)?,
                r.get(7)?,
                r.get(8)?,
            ))
        })?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    let mut steps = db.prepare(
        "SELECT s.parent_id,s.practice_id,s.seconds,t.tick_seconds FROM steps s
        LEFT JOIN step_ticks t USING (set_id,parent_id,position)
        JOIN practices p ON p.set_id=s.set_id AND p.id=s.parent_id
        WHERE s.set_id=? ORDER BY p.position,s.position",
    )?;
    let members = steps
        .query_map([id], |r| {
            Ok((
                r.get::<_, String>(0)?,
                r.get::<_, String>(1)?,
                r.get::<_, i32>(2)?,
                r.get::<_, Option<i32>>(3)?,
            ))
        })?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    let timed = include_ticks && members.iter().any(|row| row.3.is_some());
    let fields = if timed { TIMED_STEP } else { STEP };
    let members: Vec<_> = members
        .into_iter()
        .map(|(parent, practice, seconds, ticks)| {
            if timed {
                json!([parent, practice, seconds, ticks])
            } else {
                json!([parent, practice, seconds])
            }
        })
        .collect();
    Ok(
        json!({"version":if timed {2} else {1},"set":{"fields":META,"rows":[meta]},
        "practices":{"fields":PRACTICE,"rows":rows},"steps":{"fields":fields,"rows":members}}),
    )
}
