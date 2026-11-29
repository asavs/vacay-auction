//! SQLite schema and first-run seed data.

use rusqlite::{params, Connection};

const SCHEMA: &str = "
PRAGMA foreign_keys = ON;

CREATE TABLE IF NOT EXISTS staff (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
    name            TEXT    NOT NULL,
    email           TEXT    NOT NULL,
    seniority_rank  INTEGER NOT NULL,
    allotment_days  INTEGER NOT NULL,
    role            TEXT    NOT NULL CHECK (role IN ('manager', 'staff')),
    feed_token      TEXT
);

CREATE TABLE IF NOT EXISTS rounds (
    id                INTEGER PRIMARY KEY AUTOINCREMENT,
    name              TEXT    NOT NULL,
    year              INTEGER NOT NULL,
    status            TEXT    NOT NULL CHECK (status IN ('draft', 'open', 'closed')),
    max_off_per_day   INTEGER NOT NULL,
    current_staff_id  INTEGER REFERENCES staff(id)
);

-- One bid row per (round, staff). A returned bid is overwritten on resubmit.
-- dates is a JSON array of 'YYYY-MM-DD' strings.
CREATE TABLE IF NOT EXISTS bids (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    round_id      INTEGER NOT NULL REFERENCES rounds(id),
    staff_id      INTEGER NOT NULL REFERENCES staff(id),
    dates         TEXT    NOT NULL,
    status        TEXT    NOT NULL CHECK (status IN ('pending', 'approved', 'returned', 'skipped')),
    note          TEXT,
    submitted_at  TEXT,
    decided_at    TEXT,
    UNIQUE (round_id, staff_id)
);
";

/// Open (or create) the database at `path`, apply the schema and seed if empty.
pub fn open(path: &str) -> rusqlite::Result<Connection> {
    let conn = Connection::open(path)?;
    init(&conn)?;
    Ok(conn)
}

/// In-memory database with schema and seed data (used by tests).
#[cfg(test)]
pub fn open_in_memory() -> rusqlite::Result<Connection> {
    let conn = Connection::open_in_memory()?;
    init(&conn)?;
    Ok(conn)
}

fn init(conn: &Connection) -> rusqlite::Result<()> {
    conn.execute_batch(SCHEMA)?;
    // Databases created before calendar feeds existed lack this column.
    let has_feed_token = conn.prepare("SELECT 1 FROM pragma_table_info('staff') WHERE name = 'feed_token'")?.exists([])?;
    if !has_feed_token {
        conn.execute_batch("ALTER TABLE staff ADD COLUMN feed_token TEXT")?;
    }
    let staff_count: i64 = conn.query_row("SELECT COUNT(*) FROM staff", [], |r| r.get(0))?;
    if staff_count == 0 {
        seed(conn)?;
    }
    Ok(())
}

fn seed(conn: &Connection) -> rusqlite::Result<()> {
    let tx = conn.unchecked_transaction()?;
    let people: [(&str, &str, i64, i64, &str); 7] = [
        ("Morgan Reyes", "morgan.reyes@example.org", 0, 0, "manager"),
        ("Avery Chen", "avery.chen@example.org", 1, 20, "staff"),
        ("Jordan Patel", "jordan.patel@example.org", 2, 18, "staff"),
        ("Riley Okafor", "riley.okafor@example.org", 3, 16, "staff"),
        ("Casey Nguyen", "casey.nguyen@example.org", 4, 14, "staff"),
        ("Taylor Brooks", "taylor.brooks@example.org", 5, 12, "staff"),
        ("Sam Alvarez", "sam.alvarez@example.org", 6, 10, "staff"),
    ];
    for (name, email, rank, allot, role) in people {
        tx.execute(
            "INSERT INTO staff (name, email, seniority_rank, allotment_days, role) VALUES (?1, ?2, ?3, ?4, ?5)",
            params![name, email, rank, allot, role],
        )?;
    }
    tx.execute(
        "INSERT INTO rounds (name, year, status, max_off_per_day, current_staff_id) VALUES (?1, ?2, 'draft', ?3, NULL)",
        params!["2027 Vacation Bid", 2027, 2],
    )?;
    tx.commit()
}
