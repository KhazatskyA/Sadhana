PRAGMA foreign_keys=ON;
PRAGMA journal_mode=WAL;
CREATE TABLE IF NOT EXISTS admins(
  id INTEGER PRIMARY KEY,
  login TEXT UNIQUE NOT NULL,
  password_hash TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS sessions(
  digest BLOB PRIMARY KEY,
  admin INTEGER NOT NULL REFERENCES admins(id),
  expires INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS sets(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  public_uid TEXT UNIQUE NOT NULL,
  uid TEXT UNIQUE NOT NULL,
  admin_uid TEXT UNIQUE NOT NULL,
  mobile INTEGER NOT NULL,
  public INTEGER NOT NULL DEFAULT 0,
  revision INTEGER NOT NULL DEFAULT 1,
  name TEXT NOT NULL CHECK(length(trim(name))>0),
  description TEXT NOT NULL,
  url TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS practices(
  set_id INTEGER NOT NULL REFERENCES sets(id) ON DELETE CASCADE,
  id TEXT NOT NULL,
  position INTEGER NOT NULL,
  ru TEXT NOT NULL,
  en TEXT NOT NULL,
  timed INTEGER NOT NULL,
  supports_ticks INTEGER NOT NULL,
  ticks_by_default INTEGER NOT NULL,
  source TEXT NOT NULL,
  coefficient REAL NOT NULL,
  unit_label TEXT,
  PRIMARY KEY(set_id,id),
  UNIQUE(set_id,position)
);
CREATE TABLE IF NOT EXISTS steps(
  set_id INTEGER NOT NULL,
  parent_id TEXT NOT NULL,
  position INTEGER NOT NULL,
  practice_id TEXT NOT NULL,
  seconds INTEGER NOT NULL CHECK(seconds>=60 AND seconds%60=0),
  PRIMARY KEY(set_id,parent_id,position),
  FOREIGN KEY(set_id,parent_id) REFERENCES practices(set_id,id) ON DELETE CASCADE,
  FOREIGN KEY(set_id,practice_id) REFERENCES practices(set_id,id) ON DELETE CASCADE
);
CREATE INDEX IF NOT EXISTS published ON sets(public,id);
CREATE TABLE IF NOT EXISTS editors(
  admin INTEGER NOT NULL REFERENCES admins(id),
  set_id INTEGER NOT NULL REFERENCES sets(id) ON DELETE CASCADE,
  PRIMARY KEY(admin,set_id)
);
CREATE TABLE IF NOT EXISTS step_ticks(
  set_id INTEGER NOT NULL,
  parent_id TEXT NOT NULL,
  position INTEGER NOT NULL,
  tick_seconds INTEGER NOT NULL CHECK(tick_seconds BETWEEN 0 AND 2147483647),
  PRIMARY KEY(set_id,parent_id,position),
  FOREIGN KEY(set_id,parent_id,position) REFERENCES steps(set_id,parent_id,position) ON DELETE CASCADE
);
