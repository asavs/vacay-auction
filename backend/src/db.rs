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
    feed_token      TEXT,
    -- 'active' people appear in the app; a 'pending' join request waits on the manager.
    status          TEXT    NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'pending')),
    -- SHA-256 of the manager's passcode; NULL means sign-in needs no passcode.
    passcode_hash   TEXT
);

CREATE TABLE IF NOT EXISTS rounds (
    id                INTEGER PRIMARY KEY AUTOINCREMENT,
    name              TEXT    NOT NULL,
    year              INTEGER NOT NULL,
    status            TEXT    NOT NULL CHECK (status IN ('draft', 'open', 'closed')),
    max_off_per_day   INTEGER NOT NULL,
    current_staff_id  INTEGER REFERENCES staff(id),
    approval          TEXT    NOT NULL DEFAULT 'manager',
    show_names        INTEGER NOT NULL DEFAULT 0,
    turn_hours        INTEGER,
    -- When the current person's clock runs out; NULL while no clock is running.
    turn_deadline_at  TEXT,
    -- Time left on a clock paused while the current person's bid waits on the manager.
    turn_remaining_secs INTEGER
);

CREATE TABLE IF NOT EXISTS rules_seen (
    round_id INTEGER NOT NULL REFERENCES rounds(id) ON DELETE CASCADE,
    staff_id INTEGER NOT NULL REFERENCES staff(id) ON DELETE CASCADE,
    PRIMARY KEY (round_id, staff_id)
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
    late          INTEGER NOT NULL DEFAULT 0,
    UNIQUE (round_id, staff_id)
);

-- Days with a limit other than the round's max_off_per_day. max_off 0 blocks the days.
CREATE TABLE IF NOT EXISTS round_limits (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    round_id    INTEGER NOT NULL REFERENCES rounds(id),
    start_date  TEXT    NOT NULL,
    end_date    TEXT    NOT NULL,
    max_off     INTEGER NOT NULL,
    label       TEXT
);

-- Who did what, in plain words, oldest first. The actor's name is copied in so
-- the log still reads correctly after a person is removed.
CREATE TABLE IF NOT EXISTS events (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    at          TEXT    NOT NULL,
    actor_id    INTEGER,
    actor_name  TEXT    NOT NULL,
    action      TEXT    NOT NULL,
    summary     TEXT    NOT NULL,
    round_id    INTEGER
);
";

/// Columns added after the first release, so older databases get them on open.
const ADDED_COLUMNS: &[(&str, &str, &str)] = &[
    ("staff", "feed_token", "TEXT"),
    ("staff", "status", "TEXT NOT NULL DEFAULT 'active'"),
    ("staff", "passcode_hash", "TEXT"),
    ("rounds", "approval", "TEXT NOT NULL DEFAULT 'manager'"),
    ("rounds", "show_names", "INTEGER NOT NULL DEFAULT 0"),
    ("rounds", "turn_hours", "INTEGER"),
    ("rounds", "turn_deadline_at", "TEXT"),
    ("rounds", "turn_remaining_secs", "INTEGER"),
    ("bids", "late", "INTEGER NOT NULL DEFAULT 0"),
];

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

/// True when `SEED_DEMO` asks for demo data on start-up.
pub fn seed_demo_requested() -> bool {
    std::env::var("SEED_DEMO").is_ok_and(|v| !v.is_empty() && v != "0" && v != "false")
}

/// Fill the seeded draft round with a believable mid-bidding state, for demos:
/// two approved bids and one waiting on the manager (set `SEED_DEMO=1`).
/// Does nothing unless the round is still a fresh draft.
pub fn seed_demo(conn: &Connection) -> Result<(), String> {
    use crate::bidding;

    let draft = bidding::list_rounds(conn)
        .map_err(|e| e.to_string())?
        .into_iter()
        .find(|r| r.status == "draft");
    let Some(round) = draft else { return Ok(()) };
    bidding::open_round(conn, round.id).map_err(|e| e.to_string())?;

    let approved: [&[&str]; 2] = [
        &["2027-07-05", "2027-07-06", "2027-07-07", "2027-07-08", "2027-07-09"],
        &["2027-07-12", "2027-07-13", "2027-07-14"],
    ];
    for dates in approved {
        let bid = next_person_bids(conn, round.id, dates)?;
        bidding::approve_bid(conn, bid.id).map_err(|e| e.to_string())?;
    }
    // The third person's bid waits on the manager, so the demo has a decision to make.
    next_person_bids(conn, round.id, &["2027-08-02", "2027-08-03", "2027-08-04"])?;
    Ok(())
}

fn next_person_bids(conn: &Connection, round_id: i64, dates: &[&str]) -> Result<crate::models::Bid, String> {
    use crate::bidding;
    let detail = bidding::round_detail(conn, round_id).map_err(|e| e.to_string())?;
    let id = detail.round.current_staff_id.ok_or("demo seed: nobody is on turn")?;
    let staff = bidding::get_staff(conn, id)
        .map_err(|e| e.to_string())?
        .ok_or("demo seed: current staff missing")?;
    bidding::submit_bid(conn, round_id, &staff, dates.iter().map(|d| d.to_string()).collect())
        .map_err(|e| e.to_string())
}

fn init(conn: &Connection) -> rusqlite::Result<()> {
    conn.execute_batch(SCHEMA)?;
    // CREATE TABLE IF NOT EXISTS leaves older tables alone, so add what they lack.
    for (table, column, decl) in ADDED_COLUMNS {
        let has = conn
            .prepare(&format!("SELECT 1 FROM pragma_table_info('{table}') WHERE name = ?1"))?
            .exists([column])?;
        if !has {
            conn.execute_batch(&format!("ALTER TABLE {table} ADD COLUMN {column} {decl}"))?;
        }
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

#[cfg(test)]
mod tests {
    use super::*;
    use crate::bidding;

    /// The schema as it was before round settings, with a round already under way.
    const OLD_SCHEMA: &str = "
        CREATE TABLE staff (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, email TEXT NOT NULL,
            seniority_rank INTEGER NOT NULL, allotment_days INTEGER NOT NULL,
            role TEXT NOT NULL CHECK (role IN ('manager', 'staff')));
        CREATE TABLE rounds (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, year INTEGER NOT NULL,
            status TEXT NOT NULL CHECK (status IN ('draft', 'open', 'closed')),
            max_off_per_day INTEGER NOT NULL, current_staff_id INTEGER REFERENCES staff(id));
        CREATE TABLE bids (id INTEGER PRIMARY KEY AUTOINCREMENT, round_id INTEGER NOT NULL REFERENCES rounds(id),
            staff_id INTEGER NOT NULL REFERENCES staff(id), dates TEXT NOT NULL,
            status TEXT NOT NULL CHECK (status IN ('pending', 'approved', 'returned', 'skipped')),
            note TEXT, submitted_at TEXT, decided_at TEXT, UNIQUE (round_id, staff_id));
        INSERT INTO staff (name, email, seniority_rank, allotment_days, role) VALUES
            ('Boss', 'b@example.org', 0, 0, 'manager'),
            ('Ann', 'a@example.org', 1, 10, 'staff'),
            ('Ben', 'n@example.org', 2, 10, 'staff');
        INSERT INTO rounds (name, year, status, max_off_per_day, current_staff_id) VALUES ('Old', 2027, 'open', 2, 3);
        INSERT INTO bids (round_id, staff_id, dates, status, submitted_at, decided_at)
            VALUES (1, 2, '[\"2027-07-05\"]', 'approved', '2026-01-01T00:00:00Z', '2026-01-02T00:00:00Z');
    ";

    #[test]
    fn old_database_migrates() {
        let conn = Connection::open_in_memory().unwrap();
        conn.execute_batch(OLD_SCHEMA).unwrap();
        init(&conn).unwrap();
        init(&conn).unwrap(); // running it again changes nothing

        let round = bidding::get_round(&conn, 1).unwrap();
        assert_eq!((round.approval.as_str(), round.show_names, round.turn_hours), ("manager", false, None));
        assert!(round.exceptions.is_empty() && round.turn_deadline_at.is_none());
        let detail = bidding::round_detail(&conn, 1).unwrap();
        assert_eq!(detail.queue[0].state, "approved");
        assert!(!detail.queue[0].bid.as_ref().unwrap().late);
        assert_eq!(detail.queue[1].state, "current");
        assert_eq!((detail.calendar[0].limit, detail.calendar[0].blocked), (2, false));
        // Not reseeded: the old people are still the only ones.
        assert_eq!(bidding::list_staff(&conn).unwrap().len(), 3);

        // The old round keeps working under the new rules.
        let ben = bidding::get_staff(&conn, 3).unwrap().unwrap();
        let bid = bidding::submit_bid(&conn, 1, &ben, vec!["2027-07-05".into()]).unwrap();
        let detail = bidding::approve_bid(&conn, bid.id).unwrap();
        assert_eq!(detail.round.status, "closed");
    }
}
