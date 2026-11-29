//! Calendar subscription feeds (iCalendar / .ics).
//!
//! Calendar apps cannot send the `X-Staff-Id` header, so each person gets an
//! unguessable token and the feed URL itself is the credential. A staff
//! member's feed holds their own approved days; a manager's feed holds
//! everyone's.

use chrono::{Duration, NaiveDate, Utc};
use rusqlite::{params, Connection, OptionalExtension};

use crate::bidding::Result;
use crate::models::Staff;

/// The feed token for a staff member, created on first use.
pub fn token_for(conn: &Connection, staff_id: i64) -> Result<String> {
    conn.execute(
        "UPDATE staff SET feed_token = lower(hex(randomblob(16))) WHERE id = ?1 AND feed_token IS NULL",
        params![staff_id],
    )?;
    Ok(conn.query_row("SELECT feed_token FROM staff WHERE id = ?1", params![staff_id], |r| r.get(0))?)
}

/// The .ics document for a feed token, or `None` if the token is unknown.
pub fn calendar_for_token(conn: &Connection, token: &str) -> Result<Option<String>> {
    let owner: Option<(i64, String, String)> = conn
        .query_row(
            "SELECT id, name, role FROM staff WHERE feed_token = ?1",
            params![token],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
        )
        .optional()?;
    let Some((owner_id, owner_name, role)) = owner else { return Ok(None) };
    let unit_wide = role == "manager";

    let mut stmt = conn.prepare(
        "SELECT b.id, b.dates, s.name FROM bids b JOIN staff s ON s.id = b.staff_id
         WHERE b.status = 'approved' AND (?1 OR b.staff_id = ?2)
         ORDER BY s.seniority_rank, b.id",
    )?;
    let rows = stmt.query_map(params![unit_wide, owner_id], |r| {
        Ok((r.get::<_, i64>(0)?, r.get::<_, String>(1)?, r.get::<_, String>(2)?))
    })?;

    let mut events = Vec::new();
    for row in rows {
        let (bid_id, dates_json, name) = row?;
        let dates: Vec<String> = serde_json::from_str(&dates_json).unwrap_or_default();
        let days: Vec<NaiveDate> = dates.iter().filter_map(|d| d.parse().ok()).collect();
        for (start, end) in runs(days) {
            events.push(Event {
                uid: format!("bid{bid_id}-{}@vacay-auction", start.format("%Y%m%d")),
                summary: if unit_wide { format!("{name} off") } else { "Vacation".to_string() },
                start,
                end_exclusive: end + Duration::days(1),
            });
        }
    }

    let cal_name = if unit_wide { "Unit vacation".to_string() } else { format!("{owner_name} vacation") };
    Ok(Some(build_ics(&cal_name, &events)))
}

/// Path of the feed for a staff member, e.g. `/feeds/<token>.ics`.
pub fn path_for(conn: &Connection, staff: &Staff) -> Result<String> {
    Ok(format!("/feeds/{}.ics", token_for(conn, staff.id)?))
}

struct Event {
    uid: String,
    summary: String,
    start: NaiveDate,
    end_exclusive: NaiveDate,
}

/// Collapse days into inclusive runs of consecutive dates.
pub(crate) fn runs(mut days: Vec<NaiveDate>) -> Vec<(NaiveDate, NaiveDate)> {
    days.sort();
    days.dedup();
    let mut out: Vec<(NaiveDate, NaiveDate)> = Vec::new();
    for d in days {
        match out.last_mut() {
            Some((_, end)) if *end + Duration::days(1) == d => *end = d,
            _ => out.push((d, d)),
        }
    }
    out
}

fn escape(text: &str) -> String {
    text.replace('\\', "\\\\").replace(';', "\\;").replace(',', "\\,").replace('\n', "\\n")
}

fn build_ics(cal_name: &str, events: &[Event]) -> String {
    let stamp = Utc::now().format("%Y%m%dT%H%M%SZ").to_string();
    let mut lines = vec![
        "BEGIN:VCALENDAR".to_string(),
        "VERSION:2.0".to_string(),
        "PRODID:-//Vacay Auction//Vacation Bidding//EN".to_string(),
        "CALSCALE:GREGORIAN".to_string(),
        "METHOD:PUBLISH".to_string(),
        format!("X-WR-CALNAME:{}", escape(cal_name)),
    ];
    for e in events {
        lines.extend([
            "BEGIN:VEVENT".to_string(),
            format!("UID:{}", e.uid),
            format!("DTSTAMP:{stamp}"),
            format!("DTSTART;VALUE=DATE:{}", e.start.format("%Y%m%d")),
            format!("DTEND;VALUE=DATE:{}", e.end_exclusive.format("%Y%m%d")),
            format!("SUMMARY:{}", escape(&e.summary)),
            "TRANSP:TRANSPARENT".to_string(),
            "END:VEVENT".to_string(),
        ]);
    }
    lines.push("END:VCALENDAR".to_string());
    lines.join("\r\n") + "\r\n"
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{bidding, db};

    fn d(s: &str) -> NaiveDate {
        s.parse().unwrap()
    }

    #[test]
    fn consecutive_days_collapse_into_runs() {
        let got = runs(vec![d("2027-07-06"), d("2027-07-05"), d("2027-07-09"), d("2027-07-07")]);
        assert_eq!(got, vec![(d("2027-07-05"), d("2027-07-07")), (d("2027-07-09"), d("2027-07-09"))]);
    }

    #[test]
    fn feeds_show_approved_days_only_and_respect_scope() {
        let conn = db::open_in_memory().unwrap();
        let staff = bidding::list_staff(&conn).unwrap();
        let manager = staff.iter().find(|s| s.is_manager()).unwrap();
        let people: Vec<_> = staff.iter().filter(|s| !s.is_manager()).collect();
        let round = bidding::list_rounds(&conn).unwrap()[0].id;
        bidding::open_round(&conn, round).unwrap();

        let dates = |v: &[&str]| v.iter().map(|s| s.to_string()).collect::<Vec<_>>();
        let first = bidding::submit_bid(&conn, round, people[0], dates(&["2027-07-05", "2027-07-06"])).unwrap();

        // Pending bids are not on any feed yet.
        let mgr_token = token_for(&conn, manager.id).unwrap();
        assert!(!calendar_for_token(&conn, &mgr_token).unwrap().unwrap().contains("BEGIN:VEVENT"));

        bidding::approve_bid(&conn, first.id).unwrap();
        let second = bidding::submit_bid(&conn, round, people[1], dates(&["2027-08-02"])).unwrap();
        bidding::approve_bid(&conn, second.id).unwrap();

        // Manager sees everyone, as one event per run, with an exclusive end date.
        let unit = calendar_for_token(&conn, &mgr_token).unwrap().unwrap();
        assert_eq!(unit.matches("BEGIN:VEVENT").count(), 2);
        assert!(unit.contains(&format!("SUMMARY:{} off", people[0].name)));
        assert!(unit.contains("DTSTART;VALUE=DATE:20270705\r\nDTEND;VALUE=DATE:20270707"));

        // A staff member sees only their own days.
        let own_token = token_for(&conn, people[1].id).unwrap();
        let own = calendar_for_token(&conn, &own_token).unwrap().unwrap();
        assert_eq!(own.matches("BEGIN:VEVENT").count(), 1);
        assert!(own.contains("DTSTART;VALUE=DATE:20270802"));
        assert!(!own.contains(&people[0].name));

        // Tokens are stable and unknown tokens resolve to nothing.
        assert_eq!(own_token, token_for(&conn, people[1].id).unwrap());
        assert_ne!(own_token, mgr_token);
        assert!(calendar_for_token(&conn, "nope").unwrap().is_none());
    }
}
