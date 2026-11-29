//! Bidding rules and data access: validation, the seniority queue, and
//! advancing the round. No HTTP here; handlers in `api.rs` call into this.

use std::collections::{BTreeMap, HashSet};

use chrono::{Datelike, NaiveDate, SecondsFormat, Utc};
use rusqlite::{params, Connection, OptionalExtension, Row};

use crate::models::*;
use crate::view;

#[derive(Debug)]
pub enum Error {
    NotFound(String),
    BadRequest(String),
    Forbidden(String),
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
            Error::NotFound(m) | Error::BadRequest(m) | Error::Forbidden(m) | Error::Conflict(m) => {
                f.write_str(m)
            }
            Error::Db(e) => write!(f, "database error: {e}"),
        }
    }
}

pub type Result<T> = std::result::Result<T, Error>;

fn now() -> String {
    Utc::now().to_rfc3339_opts(SecondsFormat::Secs, true)
}

// ---------------------------------------------------------------- staff

const STAFF_COLS: &str = "id, name, email, seniority_rank, allotment_days, role";

fn staff_from_row(r: &Row) -> rusqlite::Result<Staff> {
    Ok(Staff {
        id: r.get(0)?,
        name: r.get(1)?,
        email: r.get(2)?,
        seniority_rank: r.get(3)?,
        allotment_days: r.get(4)?,
        role: r.get(5)?,
    })
}

pub fn list_staff(conn: &Connection) -> Result<Vec<Staff>> {
    let mut stmt =
        conn.prepare(&format!("SELECT {STAFF_COLS} FROM staff ORDER BY seniority_rank, id"))?;
    let rows = stmt.query_map([], staff_from_row)?;
    Ok(rows.collect::<rusqlite::Result<_>>()?)
}

pub fn get_staff(conn: &Connection, id: i64) -> Result<Option<Staff>> {
    Ok(conn
        .query_row(&format!("SELECT {STAFF_COLS} FROM staff WHERE id = ?1"), [id], staff_from_row)
        .optional()?)
}

pub fn create_staff(conn: &Connection, new: NewStaff) -> Result<Staff> {
    let name = new.name.trim();
    if name.is_empty() {
        return Err(Error::BadRequest("name is required".into()));
    }
    if new.role != ROLE_MANAGER && new.role != ROLE_STAFF {
        return Err(Error::BadRequest("role must be \"manager\" or \"staff\"".into()));
    }
    if new.seniority_rank < 0 {
        return Err(Error::BadRequest("seniority_rank must be >= 0".into()));
    }
    if new.allotment_days < 0 {
        return Err(Error::BadRequest("allotment_days must be >= 0".into()));
    }
    conn.execute(
        "INSERT INTO staff (name, email, seniority_rank, allotment_days, role) VALUES (?1, ?2, ?3, ?4, ?5)",
        params![name, new.email.trim(), new.seniority_rank, new.allotment_days, new.role],
    )?;
    let id = conn.last_insert_rowid();
    get_staff(conn, id)?.ok_or_else(|| Error::NotFound("staff not found".into()))
}

// ---------------------------------------------------------------- rounds

const ROUND_COLS: &str = "id, name, year, status, max_off_per_day, current_staff_id";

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
    })
}

pub fn list_rounds(conn: &Connection) -> Result<Vec<Round>> {
    let mut stmt = conn.prepare(&format!("SELECT {ROUND_COLS} FROM rounds ORDER BY year DESC, id DESC"))?;
    let rows = stmt.query_map([], round_from_row)?;
    Ok(rows.collect::<rusqlite::Result<_>>()?)
}

pub fn get_round(conn: &Connection, id: i64) -> Result<Round> {
    conn.query_row(&format!("SELECT {ROUND_COLS} FROM rounds WHERE id = ?1"), [id], round_from_row)
        .optional()?
        .ok_or_else(|| Error::NotFound(format!("round {id} not found")))
}

pub fn create_round(conn: &Connection, new: NewRound) -> Result<Round> {
    let name = new.name.trim();
    if name.is_empty() {
        return Err(Error::BadRequest("name is required".into()));
    }
    if !(1900..=9999).contains(&new.year) {
        return Err(Error::BadRequest("year must be between 1900 and 9999".into()));
    }
    if new.max_off_per_day < 1 {
        return Err(Error::BadRequest("max_off_per_day must be at least 1".into()));
    }
    conn.execute(
        "INSERT INTO rounds (name, year, status, max_off_per_day, current_staff_id) VALUES (?1, ?2, 'draft', ?3, NULL)",
        params![name, new.year, new.max_off_per_day],
    )?;
    get_round(conn, conn.last_insert_rowid())
}

// ---------------------------------------------------------------- bids

const BID_COLS: &str = "id, round_id, staff_id, dates, status, note, submitted_at, decided_at";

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
fn upsert_bid(
    conn: &Connection,
    round_id: i64,
    staff_id: i64,
    dates: &[String],
    status: &str,
    submitted_at: Option<&str>,
    decided_at: Option<&str>,
) -> Result<i64> {
    let dates_json = serde_json::to_string(dates).expect("serialize dates");
    conn.execute(
        "INSERT INTO bids (round_id, staff_id, dates, status, note, submitted_at, decided_at)
         VALUES (?1, ?2, ?3, ?4, NULL, ?5, ?6)
         ON CONFLICT (round_id, staff_id) DO UPDATE SET
            dates = excluded.dates, status = excluded.status, note = NULL,
            submitted_at = excluded.submitted_at, decided_at = excluded.decided_at",
        params![round_id, staff_id, dates_json, status, submitted_at, decided_at],
    )?;
    Ok(conn.query_row(
        "SELECT id FROM bids WHERE round_id = ?1 AND staff_id = ?2",
        [round_id, staff_id],
        |r| r.get(0),
    )?)
}

/// Per-date counts of approved + pending bids in a round.
fn day_counts(bids: &[Bid]) -> BTreeMap<String, i64> {
    let mut counts = BTreeMap::new();
    for b in bids.iter().filter(|b| b.status == "approved" || b.status == "pending") {
        for d in &b.dates {
            *counts.entry(d.clone()).or_insert(0) += 1;
        }
    }
    counts
}

// ---------------------------------------------------------------- round detail

pub fn round_detail(conn: &Connection, round_id: i64) -> Result<RoundDetail> {
    let round = get_round(conn, round_id)?;
    let bids = bids_for_round(conn, round_id)?;

    let queue = list_staff(conn)?
        .into_iter()
        .filter(|s| s.role == ROLE_STAFF)
        .map(|staff| {
            let bid = bids.iter().find(|b| b.staff_id == staff.id).cloned();
            // A withdrawn bid is stored as "returned" with no decision time: the person
            // is simply up again, and their earlier picks are kept to start from.
            let withdrawn = bid.as_ref().is_some_and(|b| b.status == "returned" && b.decided_at.is_none());
            let state = match bid.as_ref().map(|b| b.status.as_str()) {
                Some("approved") => "approved",
                Some("skipped") => "skipped",
                Some("pending") => "pending_approval",
                Some("returned") if !withdrawn => "returned",
                _ if round.current_staff_id == Some(staff.id) => "current",
                _ => "waiting",
            };
            QueueEntry {
                staff,
                state: state.to_string(),
                state_label: view::state_label(state),
                detail: String::new(),
                is_you: false,
                bid,
            }
        })
        .collect();

    let calendar = day_counts(&bids)
        .into_iter()
        .map(|(date, count)| CalendarDay { full: count >= round.max_off_per_day, date, count })
        .collect();

    Ok(RoundDetail { round, queue, calendar, viewer: None, manager: None })
}

// ---------------------------------------------------------------- queue movement

/// Most senior staff member (role=staff) with no approved/skipped bid in this round.
fn next_in_line(conn: &Connection, round_id: i64) -> Result<Option<i64>> {
    Ok(conn
        .query_row(
            "SELECT s.id FROM staff s
             WHERE s.role = 'staff'
               AND NOT EXISTS (SELECT 1 FROM bids b WHERE b.round_id = ?1 AND b.staff_id = s.id
                               AND b.status IN ('approved', 'skipped'))
             ORDER BY s.seniority_rank, s.id
             LIMIT 1",
            [round_id],
            |r| r.get(0),
        )
        .optional()?)
}

/// Set current_staff_id to the next person in line, or close the round if none remain.
fn advance(conn: &Connection, round_id: i64) -> Result<()> {
    match next_in_line(conn, round_id)? {
        Some(id) => conn.execute(
            "UPDATE rounds SET status = 'open', current_staff_id = ?2 WHERE id = ?1",
            params![round_id, id],
        )?,
        None => conn.execute(
            "UPDATE rounds SET status = 'closed', current_staff_id = NULL WHERE id = ?1",
            [round_id],
        )?,
    };
    Ok(())
}

pub fn open_round(conn: &Connection, round_id: i64) -> Result<RoundDetail> {
    let round = get_round(conn, round_id)?;
    if round.status != "draft" {
        return Err(Error::Conflict(format!("round is {}; only a draft round can be opened", round.status)));
    }
    let tx = conn.unchecked_transaction()?;
    advance(&tx, round_id)?;
    tx.commit()?;
    round_detail(conn, round_id)
}

/// Normalise and validate one "YYYY-MM-DD" date string.
fn parse_date(s: &str) -> Result<NaiveDate> {
    let s = s.trim();
    let parsed = if s.len() == 10 { NaiveDate::parse_from_str(s, "%Y-%m-%d").ok() } else { None };
    parsed.ok_or_else(|| Error::BadRequest(format!("invalid date \"{s}\"; expected YYYY-MM-DD")))
}

pub fn submit_bid(conn: &Connection, round_id: i64, caller: &Staff, dates: Vec<String>) -> Result<Bid> {
    let round = get_round(conn, round_id)?;
    if round.status != "open" {
        return Err(Error::Conflict(format!("round is {}; bids are only accepted while it is open", round.status)));
    }
    if round.current_staff_id != Some(caller.id) {
        return Err(Error::Forbidden("it is not your turn to bid".into()));
    }
    if let Some(existing) = bid_for(conn, round_id, caller.id)? {
        if existing.status != "returned" {
            return Err(Error::Conflict(format!("you already have a {} bid in this round", existing.status)));
        }
    }

    if dates.is_empty() {
        return Err(Error::BadRequest("pick at least one date".into()));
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
            "you picked {} days but your allotment is {}",
            parsed.len(),
            caller.allotment_days
        )));
    }

    let counts = day_counts(&bids_for_round(conn, round_id)?);
    let mut full: Vec<String> = parsed
        .iter()
        .map(|d| d.to_string())
        .filter(|d| counts.get(d).copied().unwrap_or(0) >= round.max_off_per_day)
        .collect();
    if !full.is_empty() {
        full.sort();
        return Err(Error::BadRequest(format!("already full: {}", full.join(", "))));
    }

    parsed.sort();
    let normalized: Vec<String> = parsed.iter().map(|d| d.to_string()).collect();
    let id = upsert_bid(conn, round_id, caller.id, &normalized, "pending", Some(&now()), None)?;
    get_bid(conn, id)
}

fn pending_bid(conn: &Connection, bid_id: i64) -> Result<Bid> {
    let bid = get_bid(conn, bid_id)?;
    if bid.status != "pending" {
        return Err(Error::Conflict(format!("bid is {}; only a pending bid can be decided", bid.status)));
    }
    Ok(bid)
}

pub fn approve_bid(conn: &Connection, bid_id: i64) -> Result<RoundDetail> {
    let bid = pending_bid(conn, bid_id)?;
    let tx = conn.unchecked_transaction()?;
    tx.execute(
        "UPDATE bids SET status = 'approved', decided_at = ?2 WHERE id = ?1",
        params![bid_id, now()],
    )?;
    advance(&tx, bid.round_id)?;
    tx.commit()?;
    round_detail(conn, bid.round_id)
}

pub fn return_bid(conn: &Connection, bid_id: i64, note: Option<String>) -> Result<RoundDetail> {
    let bid = pending_bid(conn, bid_id)?;
    let note = note.map(|n| n.trim().to_string()).filter(|n| !n.is_empty());
    conn.execute(
        "UPDATE bids SET status = 'returned', note = ?2, decided_at = ?3 WHERE id = ?1",
        params![bid_id, note, now()],
    )?;
    round_detail(conn, bid.round_id)
}

/// Take back a bid the manager has not decided yet. The person is up again with their picks kept.
pub fn withdraw_bid(conn: &Connection, bid_id: i64, caller: &Staff) -> Result<RoundDetail> {
    let bid = get_bid(conn, bid_id)?;
    if bid.staff_id != caller.id {
        return Err(Error::Forbidden("you can only withdraw your own bid".into()));
    }
    if bid.status != "pending" {
        return Err(Error::Conflict(format!(
            "bid is {}; only a bid that is awaiting approval can be withdrawn",
            bid.status
        )));
    }
    conn.execute(
        "UPDATE bids SET status = 'returned', note = NULL, submitted_at = NULL, decided_at = NULL WHERE id = ?1",
        [bid_id],
    )?;
    round_detail(conn, bid.round_id)
}

pub fn skip_current(conn: &Connection, round_id: i64) -> Result<RoundDetail> {
    let round = get_round(conn, round_id)?;
    if round.status != "open" {
        return Err(Error::Conflict(format!("round is {}; only an open round can skip", round.status)));
    }
    let current = round
        .current_staff_id
        .ok_or_else(|| Error::Conflict("nobody is currently up".into()))?;
    if bid_for(conn, round_id, current)?.is_some_and(|b| b.status == "pending") {
        return Err(Error::Conflict("they have a bid waiting; approve or return it instead".into()));
    }
    let tx = conn.unchecked_transaction()?;
    let ts = now();
    upsert_bid(&tx, round_id, current, &[], "skipped", None, Some(&ts))?;
    advance(&tx, round_id)?;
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
        // Skipped person can no longer bid.
        assert!(matches!(submit_bid(&conn, round_id, &staff[0], days(1, 1)).unwrap_err(), Error::Forbidden(_)));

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
}
