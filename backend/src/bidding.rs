//! Bidding rules and data access: validation, the seniority queue, and
//! advancing the round. No HTTP here; handlers in `api.rs` call into this.

use std::collections::{BTreeMap, HashSet};

use chrono::{DateTime, Datelike, Duration, NaiveDate, SecondsFormat, Utc};
use rusqlite::{params, Connection, OptionalExtension, Row};

use crate::models::*;
use crate::view;

#[derive(Debug)]
pub enum Error {
    NotFound(String),
    BadRequest(String),
    Forbidden(String),
    Unauthorized(String),
    Conflict(String),
    Db(rusqlite::Error),
}

impl From<rusqlite::Error> for Error {
    fn from(e: rusqlite::Error) -> Self {
        Error::Db(e)
    }
}

impl std::fmt::Display for Error {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Error::NotFound(m) | Error::BadRequest(m) | Error::Forbidden(m) | Error::Unauthorized(m)
            | Error::Conflict(m) => {
                f.write_str(m)
            }
            Error::Db(e) => write!(f, "database error: {e}"),
        }
    }
}

pub type Result<T> = std::result::Result<T, Error>;

fn stamp(t: DateTime<Utc>) -> String {
    t.to_rfc3339_opts(SecondsFormat::Secs, true)
}

pub fn parse_stamp(s: &str) -> Option<DateTime<Utc>> {
    DateTime::parse_from_rfc3339(s).ok().map(|t| t.with_timezone(&Utc))
}

// ---------------------------------------------------------------- staff

const STAFF_COLS: &str =
    "id, name, email, seniority_rank, allotment_days, role, status, passcode_hash";

/// Vacation days a person starts with until the manager adjusts them.
const DEFAULT_ALLOTMENT_DAYS: i64 = 20;

fn staff_from_row(r: &Row) -> rusqlite::Result<Staff> {
    Ok(Staff {
        id: r.get(0)?,
        name: r.get(1)?,
        email: r.get(2)?,
        seniority_rank: r.get(3)?,
        allotment_days: r.get(4)?,
        role: r.get(5)?,
        status: r.get(6)?,
        passcode_hash: r.get(7)?,
    })
}

/// Everyone who can use the app. Pending join requests are not included.
pub fn list_staff(conn: &Connection) -> Result<Vec<Staff>> {
    let mut stmt = conn.prepare(&format!(
        "SELECT {STAFF_COLS} FROM staff WHERE status = 'active' ORDER BY seniority_rank, id"
    ))?;
    let rows = stmt.query_map([], staff_from_row)?;
    Ok(rows.collect::<rusqlite::Result<_>>()?)
}

pub fn get_staff(conn: &Connection, id: i64) -> Result<Option<Staff>> {
    Ok(conn
        .query_row(&format!("SELECT {STAFF_COLS} FROM staff WHERE id = ?1"), [id], staff_from_row)
        .optional()?)
}

/// Resolve the `X-Staff-Id` caller: the profile must be active, and a manager
/// whose passcode is set must send it too. Every rejected case is 401.
pub fn authenticate(conn: &Connection, id: i64, passcode: Option<&str>) -> Result<Staff> {
    let staff = get_staff(conn, id)?
        .ok_or_else(|| Error::Unauthorized("unknown staff id".into()))?;
    if staff.status != "active" {
        return Err(Error::Unauthorized("this profile is waiting for the manager to approve it".into()));
    }
    if let Some(hash) = staff.passcode_hash.as_deref() {
        let given = passcode.map(str::trim).filter(|p| !p.is_empty()).map(sha256_hex);
        if given.as_deref() != Some(hash) {
            return Err(Error::Unauthorized("manager passcode required".into()));
        }
    }
    Ok(staff)
}

fn sha256_hex(s: &str) -> String {
    use sha2::{Digest, Sha256};
    let digest = Sha256::digest(s.as_bytes());
    digest.iter().map(|b| format!("{b:02x}")).collect()
}

/// Set the manager's sign-in passcode; `None` or an empty string clears it.
pub fn set_manager_passcode(conn: &Connection, staff_id: i64, passcode: Option<&str>) -> Result<()> {
    let staff = get_staff(conn, staff_id)?
        .ok_or_else(|| Error::NotFound("staff not found".into()))?;
    if !staff.is_manager() {
        return Err(Error::Forbidden("Only the manager can set a passcode.".into()));
    }
    let hash = passcode.map(str::trim).filter(|p| !p.is_empty()).map(sha256_hex);
    conn.execute("UPDATE staff SET passcode_hash = ?1 WHERE id = ?2", params![hash, staff_id])?;
    Ok(())
}

/// Join requests waiting for the manager, oldest first.
pub fn list_join_requests(conn: &Connection) -> Result<Vec<JoinRequest>> {
    let mut stmt = conn.prepare(
        "SELECT id, name, email FROM staff WHERE status = 'pending' ORDER BY id",
    )?;
    let rows = stmt.query_map([], |r| {
        Ok(JoinRequest { id: r.get(0)?, name: r.get(1)?, email: r.get(2)? })
    })?;
    Ok(rows.collect::<rusqlite::Result<_>>()?)
}

/// Ask to be added to the list. No identity needed; the manager decides.
pub fn request_to_join(conn: &Connection, new: NewJoin) -> Result<JoinRequest> {
    let name = new.name.trim();
    if name.is_empty() {
        return Err(Error::BadRequest("Enter your name.".into()));
    }
    let email = new.email.trim();
    if !email.is_empty() {
        let on_list: bool = conn.query_row(
            "SELECT EXISTS(SELECT 1 FROM staff WHERE status = 'active' AND lower(email) = lower(?1))",
            [email], |r| r.get(0),
        )?;
        if on_list {
            return Err(Error::Conflict("That email is already on the list.".into()));
        }
        let waiting: bool = conn.query_row(
            "SELECT EXISTS(SELECT 1 FROM staff WHERE status = 'pending' AND lower(email) = lower(?1))",
            [email], |r| r.get(0),
        )?;
        if waiting {
            return Err(Error::Conflict("You already asked to join — the manager will confirm it.".into()));
        }
    }
    let rank: i64 = conn.query_row("SELECT COALESCE(MAX(seniority_rank), 0) + 1 FROM staff", [], |r| r.get(0))?;
    conn.execute(
        "INSERT INTO staff (name, email, seniority_rank, allotment_days, role, status)
         VALUES (?1, ?2, ?3, ?4, 'staff', 'pending')",
        params![name, email, rank, DEFAULT_ALLOTMENT_DAYS],
    )?;
    Ok(JoinRequest { id: conn.last_insert_rowid(), name: name.to_string(), email: email.to_string() })
}

pub fn approve_join(conn: &Connection, id: i64) -> Result<Staff> {
    let changed = conn.execute("UPDATE staff SET status = 'active' WHERE id = ?1 AND status = 'pending'", [id])?;
    if changed == 0 {
        return Err(Error::NotFound("no join request with that id".into()));
    }
    get_staff(conn, id)?.ok_or_else(|| Error::NotFound("staff not found".into()))
}

pub fn reject_join(conn: &Connection, id: i64) -> Result<JoinRequest> {
    let staff = get_staff(conn, id)?
        .filter(|s| s.status == "pending")
        .ok_or_else(|| Error::NotFound("no join request with that id".into()))?;
    conn.execute("DELETE FROM staff WHERE id = ?1 AND status = 'pending'", [id])?;
    Ok(JoinRequest { id: staff.id, name: staff.name, email: staff.email })
}

/// Change a person's details. A rank change reshuffles the queue, so it is only
/// allowed while no round is open; the other fields can change at any time.
pub fn update_staff(conn: &Connection, id: i64, upd: StaffUpdate) -> Result<Staff> {
    let staff = get_staff(conn, id)?.ok_or_else(|| Error::NotFound("staff not found".into()))?;
    let name = upd.name.as_deref().map(str::trim).unwrap_or(&staff.name).to_string();
    if name.is_empty() {
        return Err(Error::BadRequest("Enter a name.".into()));
    }
    let role = upd.role.unwrap_or_else(|| staff.role.clone());
    if role != ROLE_MANAGER && role != ROLE_STAFF {
        return Err(Error::BadRequest("Choose Staff or Manager.".into()));
    }
    let rank = upd.seniority_rank.unwrap_or(staff.seniority_rank);
    if rank < 0 {
        return Err(Error::BadRequest("Seniority rank must be zero or higher.".into()));
    }
    let allotment = upd.allotment_days.unwrap_or(staff.allotment_days);
    if allotment < 0 {
        return Err(Error::BadRequest("Vacation days must be zero or higher.".into()));
    }
    if rank != staff.seniority_rank {
        let open: bool = conn.query_row(
            "SELECT EXISTS(SELECT 1 FROM rounds WHERE status = 'open')", [], |r| r.get(0),
        )?;
        if open {
            return Err(Error::Conflict("Seniority can change once no round is open.".into()));
        }
    }
    if staff.is_manager() && role != ROLE_MANAGER {
        let others: i64 = conn.query_row(
            "SELECT COUNT(*) FROM staff WHERE role = 'manager' AND status = 'active' AND id != ?1",
            [id], |r| r.get(0),
        )?;
        if others == 0 {
            return Err(Error::Conflict("The list needs at least one manager.".into()));
        }
    }
    conn.execute(
        "UPDATE staff SET name = ?1, email = ?2, seniority_rank = ?3, allotment_days = ?4, role = ?5
         WHERE id = ?6",
        params![name, upd.email.as_deref().map(str::trim).unwrap_or(&staff.email), rank, allotment, role, id],
    )?;
    get_staff(conn, id)?.ok_or_else(|| Error::NotFound("staff not found".into()))
}

/// Remove someone from the list. Refused while they have bids or the current turn,
/// so the history of a round is never rewritten.
pub fn delete_staff(conn: &Connection, id: i64, actor_id: i64) -> Result<Staff> {
    let staff = get_staff(conn, id)?.ok_or_else(|| Error::NotFound("staff not found".into()))?;
    if staff.id == actor_id {
        return Err(Error::Conflict("You can’t remove yourself.".into()));
    }
    let has_bids: bool = conn.query_row(
        "SELECT EXISTS(SELECT 1 FROM bids WHERE staff_id = ?1)", [id], |r| r.get(0),
    )?;
    if has_bids {
        return Err(Error::Conflict("This person has bids; remove them after the year is finished.".into()));
    }
    let on_turn: bool = conn.query_row(
        "SELECT EXISTS(SELECT 1 FROM rounds WHERE status = 'open' AND current_staff_id = ?1)", [id], |r| r.get(0),
    )?;
    if on_turn {
        return Err(Error::Conflict("It’s this person’s turn to bid; skip them first.".into()));
    }
    conn.execute("DELETE FROM rules_seen WHERE staff_id = ?1", [id])?;
    conn.execute("DELETE FROM staff WHERE id = ?1", [id])?;
    Ok(staff)
}

// ---------------------------------------------------------------- activity log

/// The name of whoever owns a bid, for log lines.
pub fn bid_owner_name(conn: &Connection, bid_id: i64) -> Result<String> {
    let bid = get_bid(conn, bid_id)?;
    Ok(get_staff(conn, bid.staff_id)?.map(|s| s.name).unwrap_or_default())
}

/// Record one action in plain words. `actor_name` is copied in so the log still
/// reads correctly after the person is removed.
pub fn log_event(
    conn: &Connection,
    actor_id: Option<i64>,
    actor_name: &str,
    action: &str,
    summary: impl Into<String>,
    round_id: Option<i64>,
) -> Result<()> {
    conn.execute(
        "INSERT INTO events (at, actor_id, actor_name, action, summary, round_id)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
        params![stamp(Utc::now()), actor_id, actor_name, action, summary.into(), round_id],
    )?;
    Ok(())
}

/// The newest `limit` events first.
pub fn list_events(conn: &Connection, limit: i64) -> Result<Vec<Event>> {
    let mut stmt = conn.prepare(
        "SELECT id, at, actor_id, actor_name, action, summary, round_id
         FROM events ORDER BY id DESC LIMIT ?1",
    )?;
    let rows = stmt.query_map([limit], |r| {
        Ok(Event {
            id: r.get(0)?,
            at: r.get(1)?,
            actor_id: r.get(2)?,
            actor_name: r.get(3)?,
            action: r.get(4)?,
            summary: r.get(5)?,
            round_id: r.get(6)?,
        })
    })?;
    Ok(rows.collect::<rusqlite::Result<_>>()?)
}

pub fn create_staff(conn: &Connection, new: NewStaff) -> Result<Staff> {
    let name = new.name.trim();
    if name.is_empty() {
        return Err(Error::BadRequest("Enter a name.".into()));
    }
    if new.role != ROLE_MANAGER && new.role != ROLE_STAFF {
        return Err(Error::BadRequest("Choose Staff or Manager.".into()));
    }
    if new.seniority_rank < 0 {
        return Err(Error::BadRequest("Seniority rank must be zero or higher.".into()));
    }
    if new.allotment_days < 0 {
        return Err(Error::BadRequest("Vacation days must be zero or higher.".into()));
    }
    conn.execute(
        "INSERT INTO staff (name, email, seniority_rank, allotment_days, role) VALUES (?1, ?2, ?3, ?4, ?5)",
        params![name, new.email.trim(), new.seniority_rank, new.allotment_days, new.role],
    )?;
    let id = conn.last_insert_rowid();
    get_staff(conn, id)?.ok_or_else(|| Error::NotFound("staff not found".into()))
}

// ---------------------------------------------------------------- rounds

const ROUND_COLS: &str =
    "id, name, year, status, max_off_per_day, current_staff_id, approval, show_names, turn_hours, turn_deadline_at";

fn round_from_row(r: &Row) -> rusqlite::Result<Round> {
    Ok(Round {
        id: r.get(0)?,
        name: r.get(1)?,
        year: r.get(2)?,
        status_label: view::status_label(&r.get::<_, String>(3)?),
        status: r.get(3)?,
        summary: view::round_summary(r.get(4)?),
        max_off_per_day: r.get(4)?,
        current_staff_id: r.get(5)?,
        approval: r.get(6)?,
        show_names: r.get(7)?,
        turn_hours: r.get(8)?,
        exceptions: Vec::new(),
        turn_deadline_at: r.get(9)?,
        rules: Vec::new(),
    })
}

/// Add what lives outside the rounds row (exceptions) and word the rules.
fn finish_round(conn: &Connection, mut round: Round) -> Result<Round> {
    let mut stmt = conn.prepare(
        "SELECT start_date, end_date, max_off, label FROM round_limits WHERE round_id = ?1 ORDER BY start_date, id",
    )?;
    let rows = stmt.query_map([round.id], |r| {
        Ok(DayLimit { start_date: r.get(0)?, end_date: r.get(1)?, max_off: r.get(2)?, label: r.get(3)? })
    })?;
    round.exceptions = rows.collect::<rusqlite::Result<_>>()?;
    round.rules = view::round_rules(&round);
    Ok(round)
}

pub fn list_rounds(conn: &Connection) -> Result<Vec<Round>> {
    let mut stmt = conn.prepare(&format!("SELECT {ROUND_COLS} FROM rounds ORDER BY year DESC, id DESC"))?;
    let rows: Vec<Round> = stmt.query_map([], round_from_row)?.collect::<rusqlite::Result<_>>()?;
    rows.into_iter().map(|r| finish_round(conn, r)).collect()
}

/// The picker has one destination per year. Older databases can have several
/// rounds in a year. Prefer its open round, then its latest closed round.
pub fn year_home(conn: &Connection, manager: bool) -> Result<YearHome> {
    let mut stmt = conn.prepare(
        "SELECT id, year FROM rounds WHERE ?1 OR status != 'draft'
         ORDER BY CASE status WHEN 'open' THEN 0 WHEN 'closed' THEN 1 ELSE 2 END,
                  year DESC, id DESC",
    )?;
    let rows = stmt.query_map([manager], |r| Ok(VacationYear { id: r.get(0)?, year: r.get(1)? }))?;
    let mut by_year = BTreeMap::new();
    let mut home_id = None;
    for row in rows {
        let item = row?;
        home_id.get_or_insert(item.id);
        by_year.entry(item.year).or_insert(item);
    }
    let years: Vec<_> = by_year.into_values().rev().collect();
    let last = years.first().map_or_else(|| Utc::now().year(), |item| item.year);
    let next_year = (manager && last < 9999).then_some(last + 1);
    Ok(YearHome { years, home_id, next_year })
}

fn require_unused_year(conn: &Connection, year: i32) -> Result<()> {
    let exists: bool = conn.query_row("SELECT EXISTS(SELECT 1 FROM rounds WHERE year = ?1)", [year], |r| r.get(0))?;
    if exists { return Err(Error::Conflict(format!("A vacation year already exists for {year}."))); }
    Ok(())
}

pub fn get_round(conn: &Connection, id: i64) -> Result<Round> {
    let round = conn
        .query_row(&format!("SELECT {ROUND_COLS} FROM rounds WHERE id = ?1"), [id], round_from_row)
        .optional()?
        .ok_or_else(|| Error::NotFound(format!("round {id} not found")))?;
    finish_round(conn, round)
}

/// Everything a manager chooses for a round, checked together.
struct Settings {
    name: String,
    year: i32,
    max_off_per_day: i64,
    approval: String,
    show_names: bool,
    turn_hours: Option<i64>,
    exceptions: Vec<DayLimit>,
}

/// Longest turn we accept: a year. Keeps deadline arithmetic in range.
const MAX_TURN_HOURS: i64 = 24 * 366;

impl Settings {
    /// Validate and normalise in place (trimmed text, sorted exceptions).
    fn check(&mut self) -> Result<()> {
        self.name = self.name.trim().to_string();
        if self.name.is_empty() {
            return Err(Error::BadRequest("Enter a name.".into()));
        }
        if !(1900..=9999).contains(&self.year) {
            return Err(Error::BadRequest("Enter a year between 1900 and 9999.".into()));
        }
        if self.max_off_per_day < 1 {
            return Err(Error::BadRequest("At least one person must be allowed off per day.".into()));
        }
        if self.approval != "manager" && self.approval != "auto" {
            return Err(Error::BadRequest("Choose manager review or automatic approval.".into()));
        }
        if let Some(h) = self.turn_hours {
            if !(1..=MAX_TURN_HOURS).contains(&h) {
                return Err(Error::BadRequest(format!(
                    "Choose a turn length between 1 and {MAX_TURN_HOURS} hours, or turn off the time limit."
                )));
            }
        }

        let mut spans = Vec::with_capacity(self.exceptions.len());
        for e in &mut self.exceptions {
            let start = parse_date(&e.start_date)?;
            let end = parse_date(&e.end_date)?;
            if start > end {
                return Err(Error::BadRequest(format!("{start} to {end}: the start date is after the end date")));
            }
            if start.year() != self.year || end.year() != self.year {
                return Err(Error::BadRequest(format!(
                    "{start} to {end} is outside the round's year ({})",
                    self.year
                )));
            }
            if e.max_off < 0 {
                return Err(Error::BadRequest("Enter zero to block these dates, or a positive daily limit.".into()));
            }
            e.start_date = start.to_string();
            e.end_date = end.to_string();
            e.label = e.label.as_ref().map(|l| l.trim().to_string()).filter(|l| !l.is_empty());
            spans.push((start, end));
        }
        // One limit per day: overlapping ranges are refused rather than guessed at.
        self.exceptions.sort_by(|a, b| a.start_date.cmp(&b.start_date));
        spans.sort();
        for pair in spans.windows(2) {
            let ((a0, a1), (b0, b1)) = (pair[0], pair[1]);
            if b0 <= a1 {
                return Err(Error::BadRequest(format!(
                    "{} overlaps {}; each day can have only one limit",
                    view::span_text(a0, a1),
                    view::span_text(b0, b1)
                )));
            }
        }
        Ok(())
    }

    fn save(&self, conn: &Connection, round_id: i64) -> Result<()> {
        conn.execute(
            "UPDATE rounds SET name = ?2, year = ?3, max_off_per_day = ?4, approval = ?5, show_names = ?6,
                turn_hours = ?7 WHERE id = ?1",
            params![
                round_id,
                self.name,
                self.year,
                self.max_off_per_day,
                self.approval,
                self.show_names,
                self.turn_hours
            ],
        )?;
        conn.execute("DELETE FROM round_limits WHERE round_id = ?1", [round_id])?;
        for e in &self.exceptions {
            conn.execute(
                "INSERT INTO round_limits (round_id, start_date, end_date, max_off, label) VALUES (?1, ?2, ?3, ?4, ?5)",
                params![round_id, e.start_date, e.end_date, e.max_off, e.label],
            )?;
        }
        Ok(())
    }
}

pub fn create_round(conn: &Connection, new: NewRound) -> Result<Round> {
    let mut settings = Settings {
        name: new.name,
        year: new.year,
        max_off_per_day: new.max_off_per_day,
        approval: new.approval.unwrap_or_else(|| "manager".into()),
        show_names: new.show_names.unwrap_or(false),
        turn_hours: new.turn_hours,
        exceptions: new.exceptions.unwrap_or_default(),
    };
    settings.check()?;
    let tx = conn.unchecked_transaction()?;
    require_unused_year(&tx, settings.year)?;
    tx.execute(
        "INSERT INTO rounds (name, year, status, max_off_per_day, current_staff_id) VALUES (?1, ?2, 'draft', ?3, NULL)",
        params![settings.name, settings.year, settings.max_off_per_day],
    )?;
    let id = tx.last_insert_rowid();
    settings.save(&tx, id)?;
    tx.commit()?;
    get_round(conn, id)
}

/// Change a draft round's settings. Once the round is open they are fixed.
pub fn update_round(conn: &Connection, round_id: i64, upd: RoundUpdate) -> Result<Round> {
    let round = get_round(conn, round_id)?;
    if round.status != "draft" {
        return Err(Error::Conflict("Year settings are locked once bidding opens.".into()));
    }
    let mut settings = Settings {
        name: upd.name.unwrap_or(round.name),
        year: upd.year.unwrap_or(round.year),
        max_off_per_day: upd.max_off_per_day.unwrap_or(round.max_off_per_day),
        approval: upd.approval.unwrap_or(round.approval),
        show_names: upd.show_names.unwrap_or(round.show_names),
        turn_hours: upd.turn_hours.unwrap_or(round.turn_hours),
        exceptions: upd.exceptions.unwrap_or(round.exceptions),
    };
    settings.check()?;
    let tx = conn.unchecked_transaction()?;
    if settings.year != round.year { require_unused_year(&tx, settings.year)?; }
    settings.save(&tx, round_id)?;
    tx.commit()?;
    get_round(conn, round_id)
}

/// The daily limit on any date of a round: the default unless an exception covers it.
struct Limits {
    default: i64,
    ranges: Vec<(NaiveDate, NaiveDate, i64)>,
}

impl Limits {
    fn new(round: &Round) -> Self {
        let ranges = round
            .exceptions
            .iter()
            .filter_map(|e| Some((e.start_date.parse().ok()?, e.end_date.parse().ok()?, e.max_off)))
            .collect();
        Self { default: round.max_off_per_day, ranges }
    }

    fn on(&self, date: NaiveDate) -> i64 {
        self.ranges.iter().find(|(s, e, _)| (*s..=*e).contains(&date)).map(|r| r.2).unwrap_or(self.default)
    }

    /// Every date whose limit differs from the default.
    fn special_days(&self) -> Vec<(NaiveDate, i64)> {
        let mut out = Vec::new();
        for &(start, end, max) in self.ranges.iter().filter(|r| r.2 != self.default) {
            let mut d = start;
            while d <= end {
                out.push((d, max));
                d += Duration::days(1);
            }
        }
        out
    }
}

// ---------------------------------------------------------------- bids

const BID_COLS: &str = "id, round_id, staff_id, dates, status, note, submitted_at, decided_at, late";

fn bid_from_row(r: &Row) -> rusqlite::Result<Bid> {
    let dates_json: String = r.get(3)?;
    let dates: Vec<String> = serde_json::from_str(&dates_json).map_err(|e| {
        rusqlite::Error::FromSqlConversionFailure(3, rusqlite::types::Type::Text, Box::new(e))
    })?;
    Ok(Bid {
        id: r.get(0)?,
        round_id: r.get(1)?,
        staff_id: r.get(2)?,
        date_ranges: view::date_ranges(&dates),
        dates,
        status: r.get(4)?,
        note: r.get(5)?,
        submitted_at: r.get(6)?,
        decided_at: r.get(7)?,
        late: r.get(8)?,
    })
}

fn get_bid(conn: &Connection, id: i64) -> Result<Bid> {
    conn.query_row(&format!("SELECT {BID_COLS} FROM bids WHERE id = ?1"), [id], bid_from_row)
        .optional()?
        .ok_or_else(|| Error::NotFound(format!("bid {id} not found")))
}

fn bid_for(conn: &Connection, round_id: i64, staff_id: i64) -> Result<Option<Bid>> {
    Ok(conn
        .query_row(
            &format!("SELECT {BID_COLS} FROM bids WHERE round_id = ?1 AND staff_id = ?2"),
            [round_id, staff_id],
            bid_from_row,
        )
        .optional()?)
}

fn bids_for_round(conn: &Connection, round_id: i64) -> Result<Vec<Bid>> {
    let mut stmt = conn.prepare(&format!("SELECT {BID_COLS} FROM bids WHERE round_id = ?1"))?;
    let rows = stmt.query_map([round_id], bid_from_row)?;
    Ok(rows.collect::<rusqlite::Result<_>>()?)
}

/// Insert or replace the (round, staff) bid row.
#[allow(clippy::too_many_arguments)]
fn upsert_bid(
    conn: &Connection,
    round_id: i64,
    staff_id: i64,
    dates: &[String],
    status: &str,
    submitted_at: Option<&str>,
    decided_at: Option<&str>,
    late: bool,
) -> Result<i64> {
    let dates_json = serde_json::to_string(dates).expect("serialize dates");
    conn.execute(
        "INSERT INTO bids (round_id, staff_id, dates, status, note, submitted_at, decided_at, late)
         VALUES (?1, ?2, ?3, ?4, NULL, ?5, ?6, ?7)
         ON CONFLICT (round_id, staff_id) DO UPDATE SET
            dates = excluded.dates, status = excluded.status, note = NULL,
            submitted_at = excluded.submitted_at, decided_at = excluded.decided_at, late = excluded.late",
        params![round_id, staff_id, dates_json, status, submitted_at, decided_at, late],
    )?;
    Ok(conn.query_row(
        "SELECT id FROM bids WHERE round_id = ?1 AND staff_id = ?2",
        [round_id, staff_id],
        |r| r.get(0),
    )?)
}

/// Bids that hold days: approved, or waiting on the manager.
fn holds_days(b: &Bid) -> bool {
    b.status == "approved" || b.status == "pending"
}

/// Per-date counts of approved + pending bids in a round.
fn day_counts(bids: &[Bid]) -> BTreeMap<String, i64> {
    let mut counts = BTreeMap::new();
    for b in bids.iter().filter(|b| holds_days(b)) {
        for d in &b.dates {
            *counts.entry(d.clone()).or_insert(0) += 1;
        }
    }
    counts
}

/// A skipped person may bid at any time afterwards, open round or closed,
/// from whatever is left. A withdrawn late bid leaves them skipped again.
pub fn may_bid_late(bid: &Bid) -> bool {
    bid.status == "skipped" || (bid.late && bid.status == "returned")
}

// ---------------------------------------------------------------- round detail

pub fn round_detail(conn: &Connection, round_id: i64) -> Result<RoundDetail> {
    let round = get_round(conn, round_id)?;
    let bids = bids_for_round(conn, round_id)?;
    let staff = list_staff(conn)?;

    let queue = staff
        .iter()
        .filter(|s| s.role == ROLE_STAFF)
        .map(|staff| {
            let bid = bids.iter().find(|b| b.staff_id == staff.id).cloned();
            let state = match bid.as_ref() {
                Some(b) if b.status == "approved" => "approved",
                Some(b) if b.status == "skipped" => "skipped",
                Some(b) if b.status == "pending" => "pending_approval",
                // A withdrawn bid is stored as "returned" with no decision time.
                Some(b) if b.status == "returned" && b.decided_at.is_some() => "returned",
                // Withdrawing a late bid leaves the person skipped, free to bid late again.
                Some(b) if b.late => "skipped",
                // Withdrawing an on-turn bid: the person is simply up again, earlier picks kept.
                _ if round.current_staff_id == Some(staff.id) => "current",
                _ => "waiting",
            };
            QueueEntry {
                staff: staff.clone(),
                state: state.to_string(),
                state_label: view::state_label(state),
                detail: String::new(),
                is_you: false,
                bid,
            }
        })
        .collect();

    // Who holds each day, by seniority (staff is already in seniority order).
    let mut days: BTreeMap<String, Vec<String>> = BTreeMap::new();
    for s in &staff {
        for b in bids.iter().filter(|b| b.staff_id == s.id && holds_days(b)) {
            for d in &b.dates {
                days.entry(d.clone()).or_default().push(s.name.clone());
            }
        }
    }
    let limits = Limits::new(&round);
    for (d, _) in limits.special_days() {
        days.entry(d.to_string()).or_default();
    }
    let calendar = days
        .into_iter()
        .map(|(date, names)| {
            let limit = date.parse().map(|d| limits.on(d)).unwrap_or(limits.default);
            let count = names.len() as i64;
            CalendarDay { full: count >= limit, blocked: limit == 0, limit, count, names, date }
        })
        .collect();

    let mut stmt = conn.prepare("SELECT staff_id FROM rules_seen WHERE round_id = ?1")?;
    let rules_seen_by = stmt.query_map([round.id], |row| row.get(0))?.collect::<rusqlite::Result<_>>()?;
    Ok(RoundDetail { round, queue, calendar, rules_seen_by, turn_label: None, viewer: None, manager: None })
}

pub fn mark_rules_seen(conn: &Connection, id: i64, staff_id: i64) -> Result<()> {
    get_round(conn, id)?;
    conn.execute("INSERT INTO rules_seen (round_id, staff_id) VALUES (?1, ?2) ON CONFLICT DO NOTHING",
                 params![id, staff_id])?;
    Ok(())
}

// ---------------------------------------------------------------- turn clock

/// Start a fresh clock for whoever is up, if the round has a time limit.
fn start_clock(conn: &Connection, round_id: i64, now: DateTime<Utc>) -> Result<()> {
    let hours: Option<i64> = conn.query_row("SELECT turn_hours FROM rounds WHERE id = ?1", [round_id], |r| r.get(0))?;
    conn.execute(
        "UPDATE rounds SET turn_deadline_at = ?2, turn_remaining_secs = NULL WHERE id = ?1",
        params![round_id, hours.map(|h| stamp(now + Duration::hours(h)))],
    )?;
    Ok(())
}

/// Stop the clock while a bid waits on the manager, keeping the time that was left.
fn pause_clock(conn: &Connection, round_id: i64, now: DateTime<Utc>) -> Result<()> {
    let deadline: Option<String> =
        conn.query_row("SELECT turn_deadline_at FROM rounds WHERE id = ?1", [round_id], |r| r.get(0))?;
    let left = deadline.as_deref().and_then(parse_stamp).map(|d| (d - now).num_seconds().max(0));
    conn.execute(
        "UPDATE rounds SET turn_deadline_at = NULL, turn_remaining_secs = ?2 WHERE id = ?1",
        params![round_id, left],
    )?;
    Ok(())
}

/// Carry on from a paused clock (after a withdraw), so withdrawing never buys extra time.
fn resume_clock(conn: &Connection, round_id: i64, now: DateTime<Utc>) -> Result<()> {
    let left: Option<i64> =
        conn.query_row("SELECT turn_remaining_secs FROM rounds WHERE id = ?1", [round_id], |r| r.get(0))?;
    if let Some(secs) = left {
        conn.execute(
            "UPDATE rounds SET turn_deadline_at = ?2, turn_remaining_secs = NULL WHERE id = ?1",
            params![round_id, stamp(now + Duration::seconds(secs))],
        )?;
    }
    Ok(())
}

/// Skip whoever is up in any open round whose turn clock ran out by `now`.
/// Safe to call as often as you like: the next person's clock starts at `now`,
/// so one call skips at most one person per round. Returns how many were skipped.
pub fn expire_turns(conn: &Connection, now: DateTime<Utc>) -> Result<usize> {
    let mut stmt = conn.prepare(
        "SELECT id, current_staff_id, turn_deadline_at FROM rounds
         WHERE status = 'open' AND current_staff_id IS NOT NULL AND turn_deadline_at IS NOT NULL",
    )?;
    let due: Vec<(i64, i64, String)> =
        stmt.query_map([], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))?.collect::<rusqlite::Result<_>>()?;
    let mut skipped = 0;
    for (round_id, staff_id, deadline) in due {
        if !parse_stamp(&deadline).is_some_and(|d| d <= now) {
            continue;
        }
        // The clock is stopped while their bid is pending, but never skip over one.
        if bid_for(conn, round_id, staff_id)?.is_some_and(|b| b.status == "pending") {
            continue;
        }
        let tx = conn.unchecked_transaction()?;
        skip_person(&tx, round_id, staff_id, now)?;
        tx.commit()?;
        skipped += 1;
    }
    Ok(skipped)
}

// ---------------------------------------------------------------- queue movement

/// Most senior staff member (role=staff) who still needs a turn: no approved or
/// skipped bid, and no late bid (someone bidding late already had their turn).
fn next_in_line(conn: &Connection, round_id: i64) -> Result<Option<i64>> {
    Ok(conn
        .query_row(
            "SELECT s.id FROM staff s
             WHERE s.role = 'staff'
               AND NOT EXISTS (SELECT 1 FROM bids b WHERE b.round_id = ?1 AND b.staff_id = s.id
                               AND (b.status IN ('approved', 'skipped') OR b.late = 1))
             ORDER BY s.seniority_rank, s.id
             LIMIT 1",
            [round_id],
            |r| r.get(0),
        )
        .optional()?)
}

/// Set current_staff_id to the next person in line and start their clock,
/// or close the round if none remain.
fn advance(conn: &Connection, round_id: i64, now: DateTime<Utc>) -> Result<()> {
    match next_in_line(conn, round_id)? {
        Some(id) => {
            conn.execute(
                "UPDATE rounds SET status = 'open', current_staff_id = ?2 WHERE id = ?1",
                params![round_id, id],
            )?;
            start_clock(conn, round_id, now)?;
        }
        None => {
            conn.execute(
                "UPDATE rounds SET status = 'closed', current_staff_id = NULL,
                    turn_deadline_at = NULL, turn_remaining_secs = NULL WHERE id = ?1",
                [round_id],
            )?;
        }
    };
    Ok(())
}

pub fn open_round(conn: &Connection, round_id: i64) -> Result<RoundDetail> {
    let round = get_round(conn, round_id)?;
    if round.status != "draft" {
        return Err(Error::Conflict("Bidding has already opened for this year.".into()));
    }
    let tx = conn.unchecked_transaction()?;
    advance(&tx, round_id, Utc::now())?;
    tx.commit()?;
    round_detail(conn, round_id)
}

/// Normalise and validate one "YYYY-MM-DD" date string.
fn parse_date(s: &str) -> Result<NaiveDate> {
    let s = s.trim();
    let parsed = if s.len() == 10 { NaiveDate::parse_from_str(s, "%Y-%m-%d").ok() } else { None };
    parsed.ok_or_else(|| Error::BadRequest(format!("invalid date \"{s}\"; expected YYYY-MM-DD")))
}

/// Submit days. The person who is up bids on their turn; someone who was
/// skipped may bid late at any time, which never moves the queue. In an
/// "auto" round a valid bid comes back already approved.
pub fn submit_bid(conn: &Connection, round_id: i64, caller: &Staff, dates: Vec<String>) -> Result<Bid> {
    let round = get_round(conn, round_id)?;
    let existing = bid_for(conn, round_id, caller.id)?;
    if existing.as_ref().is_some_and(holds_days) {
        return Err(Error::Conflict("You already submitted a bid for this year.".into()));
    }
    let late = existing.as_ref().is_some_and(may_bid_late);
    if !late {
        if round.status != "open" {
            return Err(Error::Conflict("Bidding is not open for this year.".into()));
        }
        if round.current_staff_id != Some(caller.id) {
            return Err(Error::Forbidden("It isn’t your turn to bid.".into()));
        }
    }

    if dates.is_empty() {
        return Err(Error::BadRequest("Choose at least one date.".into()));
    }
    let mut seen = HashSet::new();
    let mut parsed = Vec::with_capacity(dates.len());
    for raw in &dates {
        let d = parse_date(raw)?;
        if !seen.insert(d) {
            return Err(Error::BadRequest(format!("{d} is listed more than once")));
        }
        if d.year() != round.year {
            return Err(Error::BadRequest(format!("{d} is outside the round's year ({})", round.year)));
        }
        parsed.push(d);
    }
    if parsed.len() as i64 > caller.allotment_days {
        return Err(Error::BadRequest(format!(
            "Choose up to {}.",
            view::plural(caller.allotment_days, "day")
        )));
    }

    parsed.sort();
    let limits = Limits::new(&round);
    let counts = day_counts(&bids_for_round(conn, round_id)?);
    let blocked: Vec<String> = parsed.iter().filter(|d| limits.on(**d) == 0).map(|d| d.to_string()).collect();
    if !blocked.is_empty() {
        return Err(Error::BadRequest(format!("nobody can be off on {}", view::date_ranges(&blocked).join(", "))));
    }
    let full: Vec<String> = parsed
        .iter()
        .filter(|d| counts.get(&d.to_string()).copied().unwrap_or(0) >= limits.on(**d))
        .map(|d| d.to_string())
        .collect();
    if !full.is_empty() {
        return Err(Error::BadRequest(format!("already full: {}", full.join(", "))));
    }

    let normalized: Vec<String> = parsed.iter().map(|d| d.to_string()).collect();
    let now = Utc::now();
    let ts = stamp(now);
    let auto = round.approval == "auto";
    let (status, decided_at) = if auto { ("approved", Some(ts.as_str())) } else { ("pending", None) };
    let tx = conn.unchecked_transaction()?;
    let id = upsert_bid(&tx, round_id, caller.id, &normalized, status, Some(&ts), decided_at, late)?;
    if !late {
        if auto {
            advance(&tx, round_id, now)?;
        } else {
            pause_clock(&tx, round_id, now)?;
        }
    }
    tx.commit()?;
    get_bid(conn, id)
}

fn pending_bid(conn: &Connection, bid_id: i64) -> Result<Bid> {
    let bid = get_bid(conn, bid_id)?;
    if bid.status != "pending" {
        return Err(Error::Conflict("This bid is no longer awaiting approval.".into()));
    }
    Ok(bid)
}

/// Approve a waiting bid. An on-turn bid moves the queue on; a late one does not.
pub fn approve_bid(conn: &Connection, bid_id: i64) -> Result<RoundDetail> {
    let bid = pending_bid(conn, bid_id)?;
    let now = Utc::now();
    let tx = conn.unchecked_transaction()?;
    tx.execute(
        "UPDATE bids SET status = 'approved', decided_at = ?2 WHERE id = ?1",
        params![bid_id, stamp(now)],
    )?;
    if !bid.late {
        advance(&tx, bid.round_id, now)?;
    }
    tx.commit()?;
    round_detail(conn, bid.round_id)
}

/// Send a bid back. For the person who is up, their clock starts again in full.
pub fn return_bid(conn: &Connection, bid_id: i64, note: Option<String>) -> Result<RoundDetail> {
    let bid = pending_bid(conn, bid_id)?;
    let note = note.map(|n| n.trim().to_string()).filter(|n| !n.is_empty());
    let now = Utc::now();
    let tx = conn.unchecked_transaction()?;
    tx.execute(
        "UPDATE bids SET status = 'returned', note = ?2, decided_at = ?3 WHERE id = ?1",
        params![bid_id, note, stamp(now)],
    )?;
    if !bid.late {
        start_clock(&tx, bid.round_id, now)?;
    }
    tx.commit()?;
    round_detail(conn, bid.round_id)
}

/// Take back a bid the manager has not decided yet, picks kept. On a turn the
/// person is up again with the time they had left; a late bidder is skipped again.
pub fn withdraw_bid(conn: &Connection, bid_id: i64, caller: &Staff) -> Result<RoundDetail> {
    let bid = get_bid(conn, bid_id)?;
    if bid.staff_id != caller.id {
        return Err(Error::Forbidden("You can only withdraw your own bid.".into()));
    }
    if bid.status != "pending" {
        return Err(Error::Conflict("This bid is no longer awaiting approval.".into()));
    }
    let tx = conn.unchecked_transaction()?;
    tx.execute(
        "UPDATE bids SET status = 'returned', note = NULL, submitted_at = NULL, decided_at = NULL WHERE id = ?1",
        [bid_id],
    )?;
    if !bid.late {
        resume_clock(&tx, bid.round_id, Utc::now())?;
    }
    tx.commit()?;
    round_detail(conn, bid.round_id)
}

/// Mark someone skipped and move the queue on. They can still bid late.
fn skip_person(conn: &Connection, round_id: i64, staff_id: i64, now: DateTime<Utc>) -> Result<()> {
    upsert_bid(conn, round_id, staff_id, &[], "skipped", None, Some(&stamp(now)), false)?;
    advance(conn, round_id, now)
}

pub fn skip_current(conn: &Connection, round_id: i64) -> Result<RoundDetail> {
    let round = get_round(conn, round_id)?;
    if round.status != "open" {
        return Err(Error::Conflict("Bidding must be open to skip a turn.".into()));
    }
    let current = round
        .current_staff_id
        .ok_or_else(|| Error::Conflict("No one has a turn to skip.".into()))?;
    if bid_for(conn, round_id, current)?.is_some_and(|b| b.status == "pending") {
        return Err(Error::Conflict("This person has submitted a bid. Approve it or request changes.".into()));
    }
    let tx = conn.unchecked_transaction()?;
    skip_person(&tx, round_id, current, Utc::now())?;
    tx.commit()?;
    round_detail(conn, round_id)
}

// ---------------------------------------------------------------- tests

#[cfg(test)]
mod tests {
    use super::*;
    use crate::db;

    fn setup() -> (Connection, i64, Vec<Staff>) {
        let conn = db::open_in_memory().unwrap();
        let round_id = list_rounds(&conn).unwrap()[0].id;
        let staff: Vec<Staff> = list_staff(&conn).unwrap().into_iter().filter(|s| s.role == "staff").collect();
        (conn, round_id, staff)
    }

    fn days(start_day: u32, n: u32) -> Vec<String> {
        (0..n).map(|i| format!("2027-03-{:02}", start_day + i)).collect()
    }

    fn state_of(detail: &RoundDetail, staff_id: i64) -> String {
        detail.queue.iter().find(|q| q.staff.id == staff_id).unwrap().state.clone()
    }

    #[test]
    fn join_requests_wait_for_the_manager() {
        let (conn, _, _) = setup();
        let request = request_to_join(&conn, NewJoin {
            name: "  Dana White ".into(), email: "dana@example.org".into(),
        }).unwrap();
        assert_eq!(request.name, "Dana White");

        // Not on the list, and cannot sign in until approved.
        assert!(list_staff(&conn).unwrap().iter().all(|s| s.id != request.id));
        assert!(matches!(authenticate(&conn, request.id, None), Err(Error::Unauthorized(_))));

        // The manager sees it, approves it, and the person joins the queue.
        assert_eq!(list_join_requests(&conn).unwrap(), vec![request.clone()]);
        let staff = approve_join(&conn, request.id).unwrap();
        assert_eq!(staff.id, request.id);
        assert_eq!(staff.seniority_rank, 7); // one past the most junior seeded person
        assert_eq!(staff.allotment_days, DEFAULT_ALLOTMENT_DAYS);
        assert!(list_join_requests(&conn).unwrap().is_empty());
        assert_eq!(authenticate(&conn, request.id, None).unwrap().id, request.id);
    }

    #[test]
    fn a_rejected_join_request_disappears() {
        let (conn, _, _) = setup();
        let request = request_to_join(&conn, NewJoin { name: "Dana".into(), email: String::new() }).unwrap();
        reject_join(&conn, request.id).unwrap();
        assert!(list_join_requests(&conn).unwrap().is_empty());
        assert!(matches!(get_staff(&conn, request.id), Ok(None)));
        assert!(matches!(reject_join(&conn, request.id), Err(Error::NotFound(_))));
        // Approving an already-decided request fails the same way.
        assert!(matches!(approve_join(&conn, request.id), Err(Error::NotFound(_))));
    }

    #[test]
    fn duplicate_join_requests_are_turned_away() {
        let (conn, _, _) = setup();
        request_to_join(&conn, NewJoin { name: "Dana".into(), email: "dana@example.org".into() }).unwrap();
        let again = request_to_join(&conn, NewJoin { name: "Dana".into(), email: "Dana@example.org".into() });
        assert!(matches!(again, Err(Error::Conflict(_))));

        // An email already on the list is refused too.
        let known = request_to_join(&conn, NewJoin { name: "Dana".into(), email: "avery.chen@example.org".into() });
        assert!(matches!(known, Err(Error::Conflict(_))));
    }

    #[test]
    fn a_manager_passcode_guards_manager_calls() {
        let (conn, _, _) = setup();
        let manager = list_staff(&conn).unwrap().into_iter().find(|s| s.is_manager()).unwrap();

        // Before a passcode is set, no passcode is needed.
        assert!(authenticate(&conn, manager.id, None).is_ok());

        set_manager_passcode(&conn, manager.id, Some("correct horse")).unwrap();
        assert!(matches!(authenticate(&conn, manager.id, None), Err(Error::Unauthorized(_))));
        assert!(matches!(authenticate(&conn, manager.id, Some("wrong")), Err(Error::Unauthorized(_))));
        assert_eq!(authenticate(&conn, manager.id, Some("correct horse")).unwrap().id, manager.id);

        // Staff are never asked for one, even while a passcode is set.
        let staff = list_staff(&conn).unwrap().into_iter().find(|s| !s.is_manager()).unwrap();
        assert!(authenticate(&conn, staff.id, None).is_ok());

        // Only the manager can set one, and an empty string clears it.
        assert!(matches!(
            set_manager_passcode(&conn, staff.id, Some("nope")), Err(Error::Forbidden(_))
        ));
        set_manager_passcode(&conn, manager.id, Some("   ")).unwrap();
        assert!(authenticate(&conn, manager.id, None).is_ok());
    }

    #[test]
    fn approved_people_appear_in_the_bidding_queue() {
        let (conn, round, staff) = setup();
        let request = request_to_join(&conn, NewJoin { name: "Dana".into(), email: String::new() }).unwrap();
        approve_join(&conn, request.id).unwrap();
        let detail = round_detail(&conn, round).unwrap();
        let queue_ids: Vec<i64> = detail.queue.iter().map(|q| q.staff.id).collect();
        assert!(queue_ids.contains(&request.id));
        assert!(queue_ids.len() == staff.len() + 1);
    }

    #[test]
    fn staff_details_can_be_edited_with_guards() {
        let (conn, round, staff) = setup();
        let edited = update_staff(&conn, staff[0].id, StaffUpdate {
            name: Some("  Avery C. ".into()), allotment_days: Some(15), ..Default::default()
        }).unwrap();
        assert_eq!(edited.name, "Avery C.");
        assert_eq!(edited.allotment_days, 15);

        // Rank reshuffles the queue, so it waits for a quiet moment.
        open_round(&conn, round).unwrap();
        assert!(matches!(
            update_staff(&conn, staff[0].id, StaffUpdate { seniority_rank: Some(5), ..Default::default() }),
            Err(Error::Conflict(_))
        ));
        // Name and allotment still change mid-round.
        assert!(update_staff(&conn, staff[0].id, StaffUpdate { allotment_days: Some(9), ..Default::default() }).is_ok());

        // The last manager cannot demote themselves.
        let manager = list_staff(&conn).unwrap().into_iter().find(|s| s.is_manager()).unwrap();
        assert!(matches!(
            update_staff(&conn, manager.id, StaffUpdate { role: Some("staff".into()), ..Default::default() }),
            Err(Error::Conflict(_))
        ));
    }

    #[test]
    fn people_can_be_removed_only_when_history_stays_intact() {
        let (conn, round, staff) = setup();
        let manager = list_staff(&conn).unwrap().into_iter().find(|s| s.is_manager()).unwrap();

        assert!(matches!(delete_staff(&conn, manager.id, manager.id), Err(Error::Conflict(_))));

        // Someone with a bid stays until the year is done.
        open_round(&conn, round).unwrap();
        let current = round_detail(&conn, round).unwrap().round.current_staff_id.unwrap();
        submit_bid(&conn, round, &staff.iter().find(|s| s.id == current).unwrap(), days(1, 2)).unwrap();
        assert!(matches!(delete_staff(&conn, current, manager.id), Err(Error::Conflict(_))));

        // A person without bids or a turn can go.
        let spare = staff.iter().find(|s| s.id != current).unwrap();
        let removed = delete_staff(&conn, spare.id, manager.id).unwrap();
        assert_eq!(removed.id, spare.id);
        assert!(get_staff(&conn, spare.id).unwrap().is_none());
    }

    #[test]
    fn the_activity_log_reads_newest_first() {
        let (conn, _, _) = setup();
        let manager = list_staff(&conn).unwrap().into_iter().find(|s| s.is_manager()).unwrap();
        log_event(&conn, Some(manager.id), &manager.name, "test.one", "First thing.", None).unwrap();
        log_event(&conn, Some(manager.id), &manager.name, "test.two", "Second thing.", Some(1)).unwrap();
        let events = list_events(&conn, 10).unwrap();
        assert_eq!(events.len(), 2);
        assert_eq!(events[0].summary, "Second thing.");
        assert_eq!(events[0].round_id, Some(1));
        assert_eq!(events[0].actor_name, manager.name);
        assert_eq!(events[1].summary, "First thing.");
    }

    #[test]
    fn home_follows_bidding_and_respects_draft_visibility() {
        let (conn, draft, _) = setup();
        assert_eq!(year_home(&conn, false).unwrap().home_id, None);
        assert_eq!(year_home(&conn, true).unwrap().home_id, Some(draft));
        let insert = |year, status: &str| {
            conn.execute("INSERT INTO rounds (year, name, status, max_off_per_day) VALUES (?1, 'Vacation', ?2, 2)",
                         params![year, status]).unwrap();
            conn.last_insert_rowid()
        };
        let closed = insert(2025, "closed");
        assert_eq!(year_home(&conn, true).unwrap().home_id, Some(closed));
        // A legacy database may also contain two rounds in one year.
        insert(2026, "closed");
        let open = insert(2026, "open");
        let home = year_home(&conn, true).unwrap();
        assert_eq!(home.home_id, Some(open));
        assert_eq!(home.years.iter().map(|r| r.year).collect::<Vec<_>>(), [2027, 2026, 2025]);
        assert_eq!(home.years[1].id, open);
        assert_eq!(home.next_year, Some(2028));
        let staff = year_home(&conn, false).unwrap();
        assert_eq!(staff.years.len(), 2);
        assert_eq!(staff.next_year, None);
        conn.execute("UPDATE rounds SET status = 'closed' WHERE id = ?1", [open]).unwrap();
        assert_eq!(year_home(&conn, false).unwrap().home_id, Some(open));
    }

    #[test]
    fn a_vacation_year_cannot_be_created_or_moved_onto_an_existing_year() {
        let (conn, _, _) = setup();
        let create = |year: i32| create_round(&conn, serde_json::from_value(serde_json::json!({
            "year": year, "name": "Vacation", "max_off_per_day": 2
        })).unwrap());
        assert!(matches!(create(2027), Err(Error::Conflict(_))));
        let next = create(2028).unwrap();
        let duplicate = serde_json::from_value(serde_json::json!({"year": 2027})).unwrap();
        assert!(matches!(update_round(&conn, next.id, duplicate), Err(Error::Conflict(_))));
        assert_eq!(get_round(&conn, next.id).unwrap().year, 2028);
    }

    #[test]
    fn seed_matches_contract() {
        let (conn, round_id, staff) = setup();
        let all = list_staff(&conn).unwrap();
        assert_eq!(all[0].name, "Morgan Reyes");
        assert!(all[0].is_manager());
        assert_eq!(staff.len(), 6);
        assert_eq!(staff.iter().map(|s| s.seniority_rank).collect::<Vec<_>>(), vec![1, 2, 3, 4, 5, 6]);
        assert_eq!(staff[0].allotment_days, 20);
        assert_eq!(staff[5].allotment_days, 10);
        let r = get_round(&conn, round_id).unwrap();
        assert_eq!((r.year, r.status.as_str(), r.max_off_per_day), (2027, "draft", 2));
    }

    #[test]
    fn happy_path_to_closed() {
        let (conn, round_id, staff) = setup();
        let d = open_round(&conn, round_id).unwrap();
        assert_eq!(d.round.status, "open");
        assert_eq!(d.round.current_staff_id, Some(staff[0].id));
        assert_eq!(state_of(&d, staff[0].id), "current");
        assert_eq!(state_of(&d, staff[1].id), "waiting");

        for (i, s) in staff.iter().enumerate() {
            // Distinct non-overlapping dates per person so nothing fills up.
            let bid = submit_bid(&conn, round_id, s, days(1 + i as u32 * 3, 3)).unwrap();
            assert_eq!(bid.status, "pending");
            assert!(bid.submitted_at.is_some());
            let d = round_detail(&conn, round_id).unwrap();
            assert_eq!(state_of(&d, s.id), "pending_approval");

            let d = approve_bid(&conn, bid.id).unwrap();
            assert_eq!(state_of(&d, s.id), "approved");
            if i + 1 < staff.len() {
                assert_eq!(d.round.current_staff_id, Some(staff[i + 1].id));
                assert_eq!(d.round.status, "open");
            } else {
                assert_eq!(d.round.current_staff_id, None);
                assert_eq!(d.round.status, "closed");
            }
        }
        let d = round_detail(&conn, round_id).unwrap();
        assert_eq!(d.calendar.len(), 18);
        assert!(d.calendar.iter().all(|c| c.count == 1 && !c.full));
    }

    #[test]
    fn over_allotment_rejected() {
        let (conn, round_id, staff) = setup();
        open_round(&conn, round_id).unwrap();
        let err = submit_bid(&conn, round_id, &staff[0], days(1, 21)).unwrap_err();
        assert!(matches!(err, Error::BadRequest(_)), "{err:?}");
        // Exactly the allotment is fine.
        submit_bid(&conn, round_id, &staff[0], days(1, 20)).unwrap();
    }

    #[test]
    fn other_validation() {
        let (conn, round_id, staff) = setup();
        open_round(&conn, round_id).unwrap();
        let s = &staff[0];
        for bad in [vec![], vec!["2027-03-01".into(), "2027-03-01".into()], vec!["2026-12-31".into()], vec!["03/01/2027".into()]] {
            assert!(matches!(submit_bid(&conn, round_id, s, bad).unwrap_err(), Error::BadRequest(_)));
        }
    }

    #[test]
    fn full_day_rejected() {
        let (conn, round_id, staff) = setup();
        open_round(&conn, round_id).unwrap();
        // Two people take 2027-07-04 (one approved, one pending); max_off_per_day = 2.
        let b = submit_bid(&conn, round_id, &staff[0], vec!["2027-07-04".into()]).unwrap();
        approve_bid(&conn, b.id).unwrap();
        submit_bid(&conn, round_id, &staff[1], vec!["2027-07-04".into(), "2027-07-05".into()]).unwrap();
        let d = round_detail(&conn, round_id).unwrap();
        let jul4 = d.calendar.iter().find(|c| c.date == "2027-07-04").unwrap();
        assert_eq!((jul4.count, jul4.full), (2, true));

        // Pending bid holds the slot, so after approval the third person is blocked.
        let pending = round_detail(&conn, round_id).unwrap().queue[1].bid.clone().unwrap();
        approve_bid(&conn, pending.id).unwrap();
        let err = submit_bid(&conn, round_id, &staff[2], vec!["2027-07-04".into()]).unwrap_err();
        assert!(matches!(err, Error::BadRequest(ref m) if m.contains("2027-07-04")), "{err:?}");
        submit_bid(&conn, round_id, &staff[2], vec!["2027-07-05".into()]).unwrap();
    }

    #[test]
    fn out_of_turn_rejected() {
        let (conn, round_id, staff) = setup();
        // Draft round: nobody can bid.
        let err = submit_bid(&conn, round_id, &staff[0], days(1, 1)).unwrap_err();
        assert!(matches!(err, Error::Conflict(_)), "{err:?}");
        open_round(&conn, round_id).unwrap();
        let err = submit_bid(&conn, round_id, &staff[1], days(1, 1)).unwrap_err();
        assert!(matches!(err, Error::Forbidden(_)), "{err:?}");
        // A second bid while one is pending is rejected.
        submit_bid(&conn, round_id, &staff[0], days(1, 1)).unwrap();
        let err = submit_bid(&conn, round_id, &staff[0], days(5, 1)).unwrap_err();
        assert!(matches!(err, Error::Conflict(_)), "{err:?}");
        // Opening twice is rejected.
        assert!(matches!(open_round(&conn, round_id).unwrap_err(), Error::Conflict(_)));
    }

    #[test]
    fn return_then_resubmit() {
        let (conn, round_id, staff) = setup();
        open_round(&conn, round_id).unwrap();
        let s = &staff[0];
        let bid = submit_bid(&conn, round_id, s, days(1, 5)).unwrap();
        let d = return_bid(&conn, bid.id, Some("Too many in March".into())).unwrap();
        assert_eq!(d.round.current_staff_id, Some(s.id));
        assert_eq!(state_of(&d, s.id), "returned");
        let returned = d.queue[0].bid.clone().unwrap();
        assert_eq!(returned.note.as_deref(), Some("Too many in March"));
        assert!(returned.decided_at.is_some());
        assert!(d.calendar.is_empty(), "returned bids don't occupy days");

        // Cannot decide a returned bid.
        assert!(matches!(approve_bid(&conn, bid.id).unwrap_err(), Error::Conflict(_)));

        let again = submit_bid(&conn, round_id, s, days(10, 3)).unwrap();
        assert_eq!(again.id, bid.id, "resubmission replaces the returned bid");
        assert_eq!((again.status.as_str(), again.note.clone(), again.decided_at.clone()), ("pending", None, None));
        assert_eq!(again.dates, days(10, 3));
        let d = approve_bid(&conn, again.id).unwrap();
        assert_eq!(d.round.current_staff_id, Some(staff[1].id));
    }

    #[test]
    fn skip_advances() {
        let (conn, round_id, staff) = setup();
        assert!(matches!(skip_current(&conn, round_id).unwrap_err(), Error::Conflict(_)));
        open_round(&conn, round_id).unwrap();
        let d = skip_current(&conn, round_id).unwrap();
        assert_eq!(state_of(&d, staff[0].id), "skipped");
        let skipped = d.queue[0].bid.clone().unwrap();
        assert!(skipped.dates.is_empty());
        assert_eq!(d.round.current_staff_id, Some(staff[1].id));
        // Someone still waiting cannot bid out of turn.
        assert!(matches!(submit_bid(&conn, round_id, &staff[2], days(1, 1)).unwrap_err(), Error::Forbidden(_)));

        // Skip someone with a returned bid too, then skip the rest: round closes.
        let b = submit_bid(&conn, round_id, &staff[1], days(1, 1)).unwrap();
        return_bid(&conn, b.id, None).unwrap();
        let mut d = skip_current(&conn, round_id).unwrap();
        assert_eq!(state_of(&d, staff[1].id), "skipped");
        while d.round.status == "open" {
            d = skip_current(&conn, round_id).unwrap();
        }
        assert_eq!(d.round.status, "closed");
        assert_eq!(d.round.current_staff_id, None);
        assert!(d.queue.iter().all(|q| q.state == "skipped"));
    }

    fn round_with(conn: &Connection, extra: serde_json::Value) -> i64 {
        conn.execute("UPDATE rounds SET year = 2026 WHERE id = 1", []).unwrap();
        let mut body = serde_json::json!({ "name": "Test", "year": 2027, "max_off_per_day": 2 });
        body.as_object_mut().unwrap().extend(extra.as_object().unwrap().clone());
        create_round(conn, serde_json::from_value(body).unwrap()).unwrap().id
    }

    fn deadline(conn: &Connection, round_id: i64) -> Option<DateTime<Utc>> {
        get_round(conn, round_id).unwrap().turn_deadline_at.as_deref().and_then(parse_stamp)
    }

    /// True when two instants are within a few seconds (tests run in real time).
    fn near(a: DateTime<Utc>, b: DateTime<Utc>) -> bool {
        (a - b).num_seconds().abs() <= 5
    }

    #[test]
    fn settings_default_to_todays_behaviour() {
        let (conn, round_id, _) = setup();
        let r = get_round(&conn, round_id).unwrap();
        assert_eq!((r.approval.as_str(), r.show_names, r.turn_hours), ("manager", false, None));
        assert!(r.exceptions.is_empty());
        let r = get_round(&conn, round_with(&conn, serde_json::json!({}))).unwrap();
        assert_eq!((r.approval.as_str(), r.show_names, r.turn_hours), ("manager", false, None));
    }

    #[test]
    fn auto_approval_advances_the_queue() {
        let (conn, _, staff) = setup();
        let round_id = round_with(&conn, serde_json::json!({ "approval": "auto" }));
        open_round(&conn, round_id).unwrap();
        let bid = submit_bid(&conn, round_id, &staff[0], days(1, 3)).unwrap();
        assert_eq!(bid.status, "approved");
        assert!(bid.decided_at.is_some());
        let d = round_detail(&conn, round_id).unwrap();
        assert_eq!(state_of(&d, staff[0].id), "approved");
        assert_eq!(d.round.current_staff_id, Some(staff[1].id));
        // Nothing to withdraw or decide.
        assert!(matches!(withdraw_bid(&conn, bid.id, &staff[0]).unwrap_err(), Error::Conflict(_)));
        assert!(matches!(return_bid(&conn, bid.id, None).unwrap_err(), Error::Conflict(_)));
        // Limits still apply.
        submit_bid(&conn, round_id, &staff[1], days(1, 1)).unwrap();
        let err = submit_bid(&conn, round_id, &staff[2], days(1, 1)).unwrap_err();
        assert!(matches!(err, Error::BadRequest(ref m) if m.contains("already full")), "{err:?}");
    }

    #[test]
    fn settings_are_checked() {
        let (conn, round_id, _) = setup();
        let bad = |v: serde_json::Value| {
            let upd: RoundUpdate = serde_json::from_value(v).unwrap();
            update_round(&conn, round_id, upd).unwrap_err()
        };
        for v in [
            serde_json::json!({ "approval": "sometimes" }),
            serde_json::json!({ "turn_hours": 0 }),
            serde_json::json!({ "max_off_per_day": 0 }),
            serde_json::json!({ "exceptions": [{ "start_date": "2027-12-26", "end_date": "2027-12-24", "max_off": 0 }] }),
            serde_json::json!({ "exceptions": [{ "start_date": "2028-01-01", "end_date": "2028-01-01", "max_off": 0 }] }),
            serde_json::json!({ "exceptions": [{ "start_date": "2027-12-24", "end_date": "2027-12-24", "max_off": -1 }] }),
        ] {
            assert!(matches!(bad(v.clone()), Error::BadRequest(_)), "{v}");
        }
        // Overlapping ranges are refused, whichever order they come in.
        let err = bad(serde_json::json!({ "exceptions": [
            { "start_date": "2027-12-25", "end_date": "2027-12-31", "max_off": 1 },
            { "start_date": "2027-12-20", "end_date": "2027-12-25", "max_off": 0 },
        ] }));
        assert!(matches!(err, Error::BadRequest(ref m) if m == "Dec 20 – Dec 25 overlaps Dec 25 – Dec 31; each day can have only one limit"), "{err:?}");
        // Moving the year away from the exceptions is refused too.
        let upd = serde_json::from_value(serde_json::json!({
            "exceptions": [{ "start_date": "2027-12-24", "end_date": "2027-12-26", "max_off": 0, "label": " Holiday " }]
        }))
        .unwrap();
        let r = update_round(&conn, round_id, upd).unwrap();
        assert_eq!(r.exceptions[0].label.as_deref(), Some("Holiday"));
        assert!(matches!(bad(serde_json::json!({ "year": 2028 })), Error::BadRequest(_)));
    }

    #[test]
    fn settings_edit_in_draft_and_lock_once_open() {
        let (conn, round_id, _) = setup();
        let upd = |v: serde_json::Value| update_round(&conn, round_id, serde_json::from_value(v).unwrap());
        let r = upd(serde_json::json!({ "approval": "auto", "show_names": true, "turn_hours": 48 })).unwrap();
        assert_eq!((r.approval.as_str(), r.show_names, r.turn_hours), ("auto", true, Some(48)));
        // Omitted fields are kept; null switches the time limit off.
        let r = upd(serde_json::json!({ "name": "Renamed" })).unwrap();
        assert_eq!((r.name.as_str(), r.turn_hours), ("Renamed", Some(48)));
        let r = upd(serde_json::json!({ "turn_hours": null })).unwrap();
        assert_eq!(r.turn_hours, None);

        open_round(&conn, round_id).unwrap();
        assert!(matches!(upd(serde_json::json!({ "show_names": false })).unwrap_err(), Error::Conflict(_)));
        assert!(get_round(&conn, round_id).unwrap().show_names);
    }

    #[test]
    fn exceptions_limit_bids_and_show_on_the_calendar() {
        let (conn, _, staff) = setup();
        let round_id = round_with(
            &conn,
            serde_json::json!({ "exceptions": [
                { "start_date": "2027-12-24", "end_date": "2027-12-26", "max_off": 0, "label": "Holiday" },
                { "start_date": "2027-03-01", "end_date": "2027-03-02", "max_off": 1 },
                { "start_date": "2027-08-01", "end_date": "2027-08-01", "max_off": 3 },
                { "start_date": "2027-09-01", "end_date": "2027-09-01", "max_off": 2 },
            ] }),
        );
        open_round(&conn, round_id).unwrap();

        // A blackout refuses the bid, naming the days.
        let err = submit_bid(&conn, round_id, &staff[0], vec!["2027-12-23".into(), "2027-12-25".into()]).unwrap_err();
        assert!(matches!(err, Error::BadRequest(ref m) if m == "nobody can be off on Sat Dec 25"), "{err:?}");

        // A lower limit fills sooner; a higher one later.
        let b = submit_bid(&conn, round_id, &staff[0], vec!["2027-03-01".into(), "2027-08-01".into()]).unwrap();
        approve_bid(&conn, b.id).unwrap();
        let err = submit_bid(&conn, round_id, &staff[1], vec!["2027-03-01".into()]).unwrap_err();
        assert!(matches!(err, Error::BadRequest(ref m) if m.contains("2027-03-01")), "{err:?}");
        let b = submit_bid(&conn, round_id, &staff[1], vec!["2027-08-01".into()]).unwrap();
        approve_bid(&conn, b.id).unwrap();
        submit_bid(&conn, round_id, &staff[2], vec!["2027-08-01".into()]).unwrap();

        let d = round_detail(&conn, round_id).unwrap();
        let day = |date: &str| d.calendar.iter().find(|c| c.date == date).cloned();
        let xmas = day("2027-12-25").unwrap();
        assert_eq!((xmas.count, xmas.limit, xmas.blocked, xmas.full), (0, 0, true, true));
        assert!(day("2027-12-24").is_some() && day("2027-12-26").is_some() && day("2027-12-27").is_none());
        let m1 = day("2027-03-01").unwrap();
        assert_eq!((m1.count, m1.limit, m1.blocked, m1.full), (1, 1, false, true));
        let m2 = day("2027-03-02").unwrap();
        assert_eq!((m2.count, m2.limit, m2.full), (0, 1, false));
        let aug = day("2027-08-01").unwrap();
        assert_eq!((aug.count, aug.limit, aug.full), (3, 3, true));
        assert_eq!(aug.names, vec![staff[0].name.clone(), staff[1].name.clone(), staff[2].name.clone()]);
        // Same as the default: not listed unless someone is off.
        assert!(day("2027-09-01").is_none());
        assert_eq!(d.calendar.len(), 3 + 2 + 1);
    }

    #[test]
    fn turn_clock_runs_out_and_skips() {
        let (conn, _, staff) = setup();
        let round_id = round_with(&conn, serde_json::json!({ "turn_hours": 48 }));
        let t0 = Utc::now();
        open_round(&conn, round_id).unwrap();
        let due = deadline(&conn, round_id).unwrap();
        assert!(near(due, t0 + Duration::hours(48)));

        assert_eq!(expire_turns(&conn, t0 + Duration::hours(47)).unwrap(), 0);
        let later = t0 + Duration::hours(49);
        assert_eq!(expire_turns(&conn, later).unwrap(), 1);
        let d = round_detail(&conn, round_id).unwrap();
        assert_eq!(state_of(&d, staff[0].id), "skipped");
        assert_eq!(d.round.current_staff_id, Some(staff[1].id));
        // The next clock starts when the turn passed, so calling again does nothing.
        assert!(near(deadline(&conn, round_id).unwrap(), later + Duration::hours(48)));
        assert_eq!(expire_turns(&conn, later).unwrap(), 0);
        assert_eq!(round_detail(&conn, round_id).unwrap().round.current_staff_id, Some(staff[1].id));
    }

    #[test]
    fn turn_clock_stops_while_pending_and_restarts_on_return() {
        let (conn, _, staff) = setup();
        let round_id = round_with(&conn, serde_json::json!({ "turn_hours": 48 }));
        open_round(&conn, round_id).unwrap();
        let first_due = deadline(&conn, round_id).unwrap();

        // Waiting on the manager: no clock, however long it takes.
        let bid = submit_bid(&conn, round_id, &staff[0], days(1, 2)).unwrap();
        assert_eq!(deadline(&conn, round_id), None);
        assert_eq!(expire_turns(&conn, Utc::now() + Duration::hours(1000)).unwrap(), 0);

        // Withdrawing carries on with the time that was left rather than a fresh clock.
        withdraw_bid(&conn, bid.id, &staff[0]).unwrap();
        assert!(near(deadline(&conn, round_id).unwrap(), first_due));

        // Returning gives the full time again.
        let bid = submit_bid(&conn, round_id, &staff[0], days(1, 2)).unwrap();
        let returned_at = Utc::now();
        return_bid(&conn, bid.id, None).unwrap();
        assert!(near(deadline(&conn, round_id).unwrap(), returned_at + Duration::hours(48)));
        assert_eq!(expire_turns(&conn, returned_at + Duration::hours(47)).unwrap(), 0);
        assert_eq!(expire_turns(&conn, returned_at + Duration::hours(49)).unwrap(), 1);
        let d = round_detail(&conn, round_id).unwrap();
        assert_eq!(state_of(&d, staff[0].id), "skipped");
        assert_eq!(d.round.current_staff_id, Some(staff[1].id));

        // No time limit: no clock at all.
        let (conn, round_id, _) = setup();
        open_round(&conn, round_id).unwrap();
        assert_eq!(deadline(&conn, round_id), None);
        assert_eq!(expire_turns(&conn, Utc::now() + Duration::hours(10_000)).unwrap(), 0);
    }

    #[test]
    fn late_bid_in_open_round_leaves_the_queue_alone() {
        let (conn, round_id, staff) = setup();
        open_round(&conn, round_id).unwrap();
        skip_current(&conn, round_id).unwrap();
        let late = submit_bid(&conn, round_id, &staff[0], days(1, 2)).unwrap();
        assert_eq!((late.status.as_str(), late.late), ("pending", true));
        let d = round_detail(&conn, round_id).unwrap();
        assert_eq!(state_of(&d, staff[0].id), "pending_approval");
        assert_eq!(state_of(&d, staff[1].id), "current");
        assert_eq!(d.round.current_staff_id, Some(staff[1].id));

        // The person who is up bids too: two bids wait on the manager.
        let on_turn = submit_bid(&conn, round_id, &staff[1], days(10, 2)).unwrap();
        assert!(!on_turn.late);
        let d = approve_bid(&conn, late.id).unwrap();
        assert_eq!(state_of(&d, staff[0].id), "approved");
        assert_eq!(d.round.current_staff_id, Some(staff[1].id), "approving a late bid doesn't move the queue");
        let d = approve_bid(&conn, on_turn.id).unwrap();
        assert_eq!(d.round.current_staff_id, Some(staff[2].id));
        // Their late days count against the daily limit like anyone's.
        assert_eq!(d.calendar.iter().find(|c| c.date == "2027-03-01").unwrap().count, 1);
    }

    #[test]
    fn late_bid_in_closed_round() {
        let (conn, _, staff) = setup();
        let round_id = round_with(&conn, serde_json::json!({ "approval": "auto" }));
        open_round(&conn, round_id).unwrap();
        let mut d = skip_current(&conn, round_id).unwrap();
        while d.round.status == "open" {
            d = skip_current(&conn, round_id).unwrap();
        }
        // Auto approval applies to late bids too, and the round stays closed.
        let late = submit_bid(&conn, round_id, &staff[3], days(1, 3)).unwrap();
        assert_eq!((late.status.as_str(), late.late), ("approved", true));
        let d = round_detail(&conn, round_id).unwrap();
        assert_eq!((d.round.status.as_str(), d.round.current_staff_id), ("closed", None));
        assert_eq!(state_of(&d, staff[3].id), "approved");
        // Approved once is final.
        assert!(matches!(submit_bid(&conn, round_id, &staff[3], days(9, 1)).unwrap_err(), Error::Conflict(_)));
    }

    #[test]
    fn late_bid_can_be_returned_resubmitted_and_withdrawn() {
        let (conn, round_id, staff) = setup();
        open_round(&conn, round_id).unwrap();
        skip_current(&conn, round_id).unwrap();
        let s = &staff[0];
        let late = submit_bid(&conn, round_id, s, days(1, 2)).unwrap();

        let d = return_bid(&conn, late.id, Some("Pick later dates".into())).unwrap();
        assert_eq!(state_of(&d, s.id), "returned");
        assert_eq!(d.round.current_staff_id, Some(staff[1].id));

        let again = submit_bid(&conn, round_id, s, days(5, 2)).unwrap();
        assert_eq!((again.id, again.status.as_str(), again.late), (late.id, "pending", true));

        let d = withdraw_bid(&conn, again.id, s).unwrap();
        assert_eq!(state_of(&d, s.id), "skipped", "withdrawing a late bid leaves them skipped");
        assert_eq!(d.round.current_staff_id, Some(staff[1].id));

        // Still skipped, so still allowed to bid late, and the queue still doesn't care.
        let third = submit_bid(&conn, round_id, s, days(5, 1)).unwrap();
        assert!(third.late);
        approve_bid(&conn, third.id).unwrap();
        let b = submit_bid(&conn, round_id, &staff[1], days(20, 1)).unwrap();
        let d = approve_bid(&conn, b.id).unwrap();
        assert_eq!(d.round.current_staff_id, Some(staff[2].id));
    }
}
