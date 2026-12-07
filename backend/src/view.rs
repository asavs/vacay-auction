//! What each person sees: wording, labels and permissions for a round.
//!
//! Every client used to work this out for itself, and they drifted. The
//! backend now decides once and the clients only draw it. Nothing here
//! changes data; `bidding` still enforces the rules.

use chrono::{DateTime, Datelike, NaiveDate, Utc};

use crate::bidding::{may_bid_late, parse_stamp};
use crate::feed::runs;
use crate::models::*;

pub fn plural(n: i64, word: &str) -> String {
    match (n, word) {
        (1, _) => format!("1 {word}"),
        (_, "person") => format!("{n} people"),
        _ => format!("{n} {word}s"),
    }
}

pub fn status_label(status: &str) -> String {
    match status {
        "draft" => "Draft",
        "open" => "Open",
        "closed" => "Closed",
        other => other,
    }
    .to_string()
}

pub fn round_summary(max_off_per_day: i64) -> String {
    match max_off_per_day {
        1 => "1 person off each day".to_string(),
        n => format!("Up to {n} people off each day"),
    }
}

/// A run of days without weekdays, for rules: "Dec 24 – Dec 26" or "Dec 25".
pub fn span_text(start: NaiveDate, end: NaiveDate) -> String {
    let fmt = |d: NaiveDate| d.format("%b %-d").to_string();
    if start == end { fmt(start) } else { format!("{} – {}", fmt(start), fmt(end)) }
}

/// The round's rules as short sentences a client can list as they are.
pub fn round_rules(round: &Round) -> Vec<String> {
    let mut rules = vec![round_summary(round.max_off_per_day)];
    for e in &round.exceptions {
        let (Ok(start), Ok(end)) = (e.start_date.parse(), e.end_date.parse()) else { continue };
        let who = match e.max_off {
            0 => "Nobody off".to_string(),
            1 => "1 person off".to_string(),
            n => format!("Up to {n} people off"),
        };
        let mut rule = format!("{who} {}", span_text(start, end));
        if let Some(label) = &e.label {
            rule.push_str(&format!(" ({label})"));
        }
        rules.push(rule);
    }
    rules.push(
        if round.approval == "auto" { "Bids are approved automatically" } else { "Your manager approves each bid" }.into(),
    );
    if let Some(h) = round.turn_hours {
        rules.push(format!("{} per turn", plural(h, "hour")));
    }
    rules.push(
        if round.show_names { "Everyone can see who is off each day" } else { "Only the manager can see who is off each day" }
            .into(),
    );
    rules.push("If you’re skipped, you can still bid on available dates".into());
    rules
}

pub fn state_label(state: &str) -> String {
    match state {
        "waiting" => "Waiting",
        "current" => "Up now",
        "pending_approval" => "Awaiting approval",
        "returned" => "Returned",
        "approved" => "Approved",
        "skipped" => "Skipped",
        other => other,
    }
    .to_string()
}

/// Readable runs of days: `["Mon Jul 5 – Wed Jul 7", "Fri Dec 24"]`.
pub fn date_ranges(dates: &[String]) -> Vec<String> {
    let days: Vec<NaiveDate> = dates.iter().filter_map(|d| d.parse().ok()).collect();
    let fmt = |d: NaiveDate| d.format("%a %b %-d").to_string();
    runs(days)
        .into_iter()
        .map(|(start, end)| if start == end { fmt(start) } else { format!("{} – {}", fmt(start), fmt(end)) })
        .collect()
}

/// A length of time in words: "1 day 3 hours", "5 hours 20 minutes", "less than a minute".
pub fn duration_words(secs: i64) -> String {
    if secs < 60 {
        return "less than a minute".into();
    }
    let (d, h, m) = (secs / 86_400, secs % 86_400 / 3_600, secs % 3_600 / 60);
    let parts: &[(i64, &str)] = if d > 0 {
        &[(d, "day"), (h, "hour")]
    } else if h > 0 {
        &[(h, "hour"), (m, "minute")]
    } else {
        &[(m, "minute")]
    };
    parts.iter().filter(|(n, _)| *n > 0).map(|(n, w)| plural(*n, w)).collect::<Vec<_>>().join(" ")
}

/// Time left on the current person's turn, in words, while their clock is running.
/// Rounded up to the minute so a fresh 72-hour turn reads "3 days", not "2 days 23 hours".
fn time_left(round: &Round, now: DateTime<Utc>) -> Option<String> {
    let due = parse_stamp(round.turn_deadline_at.as_deref()?)?;
    let secs = (due - now).num_seconds().max(0);
    Some(duration_words((secs + 59) / 60 * 60))
}

fn banner(kind: &str, tone: &str, title: impl Into<String>, body: Option<String>) -> Banner {
    Banner { kind: kind.into(), tone: tone.into(), title: title.into(), body }
}

fn is_late(entry: &QueueEntry) -> bool {
    entry.bid.as_ref().is_some_and(|b| b.late)
}

/// People who still need a turn. Someone bidding late already had theirs.
fn unfinished(entry: &QueueEntry) -> bool {
    !matches!(entry.state.as_str(), "approved" | "skipped") && !is_late(entry)
}

fn approved_banner(dates: &[String]) -> Banner {
    let spans = runs(dates.iter().filter_map(|date| date.parse().ok()).collect());
    let labels: Vec<_> = spans.into_iter().map(|(start, end)| {
        if start == end {
            start.format("%A, %B %-d").to_string()
        } else if start.month() == end.month() && start.year() == end.year() {
            format!("{}–{}", start.format("%B %-d"), end.day())
        } else {
            format!("{} – {}", start.format("%B %-d"), end.format("%B %-d"))
        }
    }).collect();
    match labels.as_slice() {
        [when] => banner("approved", "success", format!("You’re off {when}."), None),
        [] => banner("approved", "success", "Your days off", None),
        _ => banner("approved", "success", "Your days off", Some(labels.join("\n"))),
    }
}

fn banner_for(detail: &RoundDetail, index: usize, now: DateTime<Utc>) -> Banner {
    let entry = &detail.queue[index];
    let late = is_late(entry);
    match entry.state.as_str() {
        "approved" => return approved_banner(entry.bid.as_ref().map_or(&[], |bid| bid.dates.as_slice())),
        // Skipped people may always bid late (a skipped person is never in a draft round).
        "skipped" => {
            return banner(
                "skipped",
                "action",
                "You can bid late",
                Some("Choose from the remaining dates.".into()),
            )
        }
        _ => {}
    }
    // A late bid carries on after the round closes.
    if !late {
        match detail.round.status.as_str() {
            "draft" => return banner("draft", "info", "Bidding hasn’t opened", None),
            "closed" => return banner("closed", "info", "Bidding is closed", None),
            _ => {}
        }
    }
    let up = detail.round.current_staff_id == Some(entry.staff.id);
    let my_clock = if up { time_left(&detail.round, now) } else { None };
    let with_clock = |text: String| match &my_clock {
        Some(t) => format!("{text} Submit within {t} to keep your turn."),
        None => text,
    };
    match entry.state.as_str() {
        "current" => {
            let days = plural(entry.staff.allotment_days, "day");
            let guidance = if detail.round.approval == "auto" {
                format!("Choose up to {days}. Your dates are approved as soon as you submit.")
            } else {
                format!("Choose up to {days}. Your manager will review them.")
            };
            banner("up", "action", "It’s your turn", Some(with_clock(guidance)))
        }
        "returned" => {
            let note = entry.bid.as_ref().and_then(|b| b.note.clone()).filter(|n| !n.is_empty());
            // The title stays short; a long note reads better underneath it.
            let body = match note {
                Some(n) => format!("\u{201c}{n}\u{201d} Adjust your days and submit again."),
                None => "Adjust your days and submit again.".into(),
            };
            banner("returned", "warning", "Returned by your manager", Some(with_clock(body)))
        }
        "pending_approval" => {
            banner("pending", "info", "Awaiting manager approval", Some("Withdraw your bid to change your dates.".into()))
        }
        _ => {
            let ahead = detail.queue[..index].iter().filter(|e| unfinished(e)).count() as i64;
            let who = detail.queue.iter().find(|e| Some(e.staff.id) == detail.round.current_staff_id);
            let title = match ahead {
                0 => "You’re next".to_string(),
                1 => "1 person ahead of you".to_string(),
                n => format!("{n} people ahead of you"),
            };
            let body = who.map(|w| {
                if w.state == "pending_approval" {
                    return format!("{} is waiting for approval.", w.staff.name);
                }
                match time_left(&detail.round, now) {
                    Some(t) => format!("{} is up now, with {t} left.", w.staff.name),
                    None => format!("{} is up now.", w.staff.name),
                }
            });
            banner("waiting", "info", title, body)
        }
    }
}

fn review(entry: &QueueEntry, bid: &Bid) -> Review {
    let asked = format!("{} asked for {}", entry.staff.name, plural(bid.dates.len() as i64, "day"));
    Review {
        bid_id: bid.id,
        staff_name: entry.staff.name.clone(),
        title: if bid.late { format!("{asked} after being skipped") } else { asked },
        dates: bid.dates.clone(),
        date_ranges: bid.date_ranges.clone(),
        submitted_at: bid.submitted_at.clone(),
        late: bid.late,
    }
}

fn manager_panel(detail: &RoundDetail, now: DateTime<Utc>) -> ManagerPanel {
    let queue = &detail.queue;
    let mut panel = ManagerPanel {
        heading: "Bidding status".into(),
        message: None,
        can_open: false,
        review: None,
        reviews: Vec::new(),
        skip_staff_name: None,
    };
    if detail.round.status == "draft" {
        panel.heading = "Bidding setup".into();
        panel.can_open = !queue.is_empty();
        panel.message = Some(match queue.first() {
            Some(first) => format!("{} picks first.", first.staff.name),
            None => "Add a staff member to the directory before opening bidding.".into(),
        });
        return panel;
    }

    // The bid on turn first (it holds up the queue), then late bids oldest first.
    let mut waiting: Vec<(&QueueEntry, &Bid)> = queue
        .iter()
        .filter(|e| e.state == "pending_approval")
        .filter_map(|e| e.bid.as_ref().map(|b| (e, b)))
        .collect();
    waiting.sort_by_key(|(_, b)| (b.late, b.submitted_at.clone()));
    panel.reviews = waiting.iter().map(|(e, b)| review(e, b)).collect();
    panel.review = panel.reviews.first().cloned();
    if panel.review.is_some() {
        panel.heading = "Bids to review".into();
    }

    if detail.round.status == "closed" {
        if panel.reviews.is_empty() {
            panel.heading = "Bidding is closed".into();
        }
        return panel;
    }

    let current = queue.iter().find(|e| Some(e.staff.id) == detail.round.current_staff_id);
    match current {
        Some(e) if e.state == "current" || e.state == "returned" => {
            panel.skip_staff_name = Some(e.staff.name.clone());
            let mut message = if e.state == "returned" {
                format!("{} is revising a returned bid.", e.staff.name)
            } else {
                format!("It’s {}’s turn.", e.staff.name)
            };
            if let Some(t) = time_left(&detail.round, now) {
                message.push_str(&format!(" {t} left before they're skipped."));
            }
            panel.message = Some(message);
        }
        _ if !panel.reviews.is_empty() => {}
        _ => {
            if !queue.iter().any(unfinished) {
                panel.message = Some("Everyone has had their turn.".into());
            }
        }
    }
    panel
}

/// Fill in everything that depends on who is looking, and hide what they
/// should not see: staff get other people's day counts, not their dates or
/// return notes, unless the round shows names, when they also get dates and
/// who is off each day. Return notes stay private either way. A manager sees
/// everything.
pub fn decorate(detail: RoundDetail, viewer: &Staff) -> RoundDetail {
    decorate_at(detail, viewer, Utc::now())
}

/// `decorate` with the time fixed, so wording about time left can be tested.
pub fn decorate_at(mut detail: RoundDetail, viewer: &Staff, now: DateTime<Utc>) -> RoundDetail {
    let is_manager = viewer.is_manager();
    let show_names = detail.round.show_names;
    detail.turn_label = detail.round.current_staff_id.and_then(|id| {
        let (index, entry) = detail.queue.iter().enumerate().find(|(_, entry)| entry.staff.id == id)?;
        Some(format!("{}’s turn · {} of {}", entry.staff.name, index + 1, detail.queue.len()))
    });
    let my_index = detail.queue.iter().position(|e| e.staff.id == viewer.id);

    let mut me = Viewer {
        show_rules_on_entry: false,
        submit_label: "Submit bid".into(),
        staff_id: viewer.id,
        is_manager,
        banner: my_index.map(|i| banner_for(&detail, i, now)),
        can_bid: false,
        allotment_days: viewer.allotment_days,
        prefill_dates: Vec::new(),
        approved_dates: Vec::new(),
        approved_ranges: Vec::new(),
        pending_bid_id: None,
        pending_ranges: Vec::new(),
        late_bid: false,
    };

    if let Some(entry) = my_index.map(|i| &detail.queue[i]) {
        let on_turn = detail.round.status == "open"
            && detail.round.current_staff_id == Some(viewer.id)
            && matches!(entry.state.as_str(), "current" | "returned");
        let late = detail.round.status != "draft" && entry.bid.as_ref().is_some_and(may_bid_late);
        me.can_bid = on_turn || late;
        me.show_rules_on_entry = me.can_bid && !detail.rules_seen_by.contains(&viewer.id);
        me.late_bid = late && !on_turn;
        if me.late_bid {
            me.submit_label = "Send late bid".into();
        }
        if let Some(bid) = &entry.bid {
            if bid.status == "approved" {
                me.approved_dates = bid.dates.clone();
                me.approved_ranges = bid.date_ranges.clone();
            }
            if bid.status == "pending" {
                me.pending_bid_id = Some(bid.id);
                me.pending_ranges = bid.date_ranges.clone();
            }
            if me.can_bid && bid.status == "returned" {
                // Start a returned or withdrawn bid from the earlier picks, minus days that have since filled.
                let full = |d: &String| detail.calendar.iter().any(|c| c.full && &c.date == d);
                me.prefill_dates =
                    bid.dates.iter().filter(|d| !full(d)).take(viewer.allotment_days.max(0) as usize).cloned().collect();
            }
        }
    }

    let manager = is_manager.then(|| manager_panel(&detail, now));

    for entry in &mut detail.queue {
        let you = entry.staff.id == viewer.id;
        let may_see = is_manager || you;
        // Approved and pending bids are days off; returned and withdrawn picks are not.
        let days_off = matches!(entry.state.as_str(), "approved" | "pending_approval");
        let late = is_late(entry);
        entry.is_you = you;
        entry.detail = match &entry.bid {
            // Your own dates are already shown once above the queue (banner and
            // "your days" box), so your row stays short.
            Some(bid) if days_off => {
                let text = if is_manager || (show_names && !you) {
                    bid.date_ranges.join(", ")
                } else {
                    plural(bid.dates.len() as i64, "day")
                };
                if late { format!("{text} (late bid)") } else { text }
            }
            Some(Bid { note: Some(note), .. }) if entry.state == "returned" && is_manager => format!("Note: {note}"),
            _ => format!("{} allotted", plural(entry.staff.allotment_days, "day")),
        };
        if !may_see {
            if let Some(bid) = &mut entry.bid {
                if !(show_names && days_off) {
                    bid.dates.clear();
                    bid.date_ranges.clear();
                }
                bid.note = None;
            }
        }
    }

    if !(is_manager || show_names) {
        for day in &mut detail.calendar {
            day.names.clear();
        }
    }

    detail.viewer = Some(me);
    detail.manager = manager;
    detail
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{bidding, db};

    fn dates(v: &[&str]) -> Vec<String> {
        v.iter().map(|s| s.to_string()).collect()
    }

    #[test]
    fn approved_copy_names_the_time_off() {
        let copy = |days: &[&str]| approved_banner(&dates(days));
        let one = copy(&["2027-01-01"]);
        assert_eq!(one.title, "You’re off Friday, January 1.");
        assert!(one.body.is_none());
        assert_eq!(copy(&["2027-03-02", "2027-03-01"]).title, "You’re off March 1–2.");
        let separate = copy(&["2027-04-03", "2027-03-31", "2027-04-01"]);
        assert_eq!(separate.title, "Your days off");
        assert_eq!(separate.body.as_deref(), Some("March 31 – April 1\nSaturday, April 3"));
    }

    #[test]
    fn ranges_read_naturally() {
        let got = date_ranges(&dates(&["2027-07-06", "2027-07-05", "2027-12-24", "2027-07-07"]));
        assert_eq!(got, vec!["Mon Jul 5 – Wed Jul 7", "Fri Dec 24"]);
    }

    #[test]
    fn a_pending_bid_can_be_withdrawn_by_its_owner() {
        let conn = db::open_in_memory().unwrap();
        let staff = bidding::list_staff(&conn).unwrap();
        let people: Vec<_> = staff.iter().filter(|s| !s.is_manager()).collect();
        let round = bidding::list_rounds(&conn).unwrap()[0].id;
        bidding::open_round(&conn, round).unwrap();
        let picks = dates(&["2027-07-05", "2027-07-06"]);
        let bid = bidding::submit_bid(&conn, round, people[0], picks.clone()).unwrap();

        let waiting = decorate(bidding::round_detail(&conn, round).unwrap(), people[0]).viewer.unwrap();
        assert_eq!(waiting.pending_bid_id, Some(bid.id));
        assert_eq!(waiting.pending_ranges, vec!["Mon Jul 5 – Tue Jul 6"]);

        // Nobody else can withdraw it.
        assert!(matches!(bidding::withdraw_bid(&conn, bid.id, people[1]), Err(bidding::Error::Forbidden(_))));

        // The owner is up again with the same picks, and the days are free on the calendar.
        let detail = decorate(bidding::withdraw_bid(&conn, bid.id, people[0]).unwrap(), people[0]);
        assert!(detail.calendar.is_empty());
        assert_eq!(detail.queue[0].state, "current");
        let v = detail.viewer.unwrap();
        assert!(v.can_bid);
        assert_eq!(v.banner.unwrap().title, "It’s your turn");
        assert_eq!(v.prefill_dates, picks);
        assert_eq!(v.pending_bid_id, None);

        // It cannot be withdrawn twice or approved afterwards, but it can be sent again.
        assert!(matches!(bidding::withdraw_bid(&conn, bid.id, people[0]), Err(bidding::Error::Conflict(_))));
        assert!(matches!(bidding::approve_bid(&conn, bid.id), Err(bidding::Error::Conflict(_))));
        let again = bidding::submit_bid(&conn, round, people[0], dates(&["2027-07-06"])).unwrap();
        assert!(matches!(
            bidding::approve_bid(&conn, again.id).and_then(|_| bidding::withdraw_bid(&conn, again.id, people[0])),
            Err(bidding::Error::Conflict(_))
        ));
    }

    #[test]
    fn rules_prompt_follows_each_bidders_first_turn() {
        let conn = db::open_in_memory().unwrap();
        let round = bidding::list_rounds(&conn).unwrap()[0].id;
        let staff = bidding::list_staff(&conn).unwrap();
        let people: Vec<_> = staff.iter().filter(|s| !s.is_manager()).collect();
        let prompt = |who: &Staff| decorate(bidding::round_detail(&conn, round).unwrap(), who)
            .viewer.unwrap().show_rules_on_entry;
        assert!(!prompt(people[0]));
        bidding::open_round(&conn, round).unwrap();
        assert!(prompt(people[0]));
        assert!(!prompt(people[1]));
        for _ in 0..2 { bidding::mark_rules_seen(&conn, round, people[0].id).unwrap(); }
        assert!(!prompt(people[0]));
        bidding::skip_current(&conn, round).unwrap();
        assert!(!prompt(people[0]));
        assert!(prompt(people[1]));
    }

    #[test]
    fn each_person_gets_their_own_view() {
        let conn = db::open_in_memory().unwrap();
        let staff = bidding::list_staff(&conn).unwrap();
        let manager = staff.iter().find(|s| s.is_manager()).unwrap();
        let people: Vec<_> = staff.iter().filter(|s| !s.is_manager()).collect();
        let round = bidding::list_rounds(&conn).unwrap()[0].id;
        let view = |who: &Staff| decorate(bidding::round_detail(&conn, round).unwrap(), who);

        assert_eq!(bidding::list_rounds(&conn).unwrap()[0].summary, "Up to 2 people off each day");

        // Draft: staff wait, the manager can open.
        assert!(view(manager).turn_label.is_none());
        assert_eq!(view(people[0]).viewer.unwrap().banner.unwrap().kind, "draft");
        assert!(view(manager).manager.unwrap().can_open);
        assert!(view(people[0]).manager.is_none());

        bidding::open_round(&conn, round).unwrap();
        assert_eq!(view(manager).turn_label.as_deref(), Some("Avery Chen’s turn · 1 of 6"));
        let first = view(people[0]).viewer.unwrap();
        assert!(first.can_bid);
        assert_eq!(first.submit_label, "Submit bid");
        assert_eq!(first.banner.unwrap().title, "It’s your turn");
        let third = view(people[2]).viewer.unwrap();
        assert!(!third.can_bid);
        assert_eq!(third.banner.unwrap().title, "2 people ahead of you");
        assert_eq!(view(manager).manager.unwrap().skip_staff_name.as_deref(), Some(people[0].name.as_str()));

        // Pending: the manager reviews; a peer sees a day count but no dates.
        let bid = bidding::submit_bid(&conn, round, people[0], dates(&["2027-07-05", "2027-07-06"])).unwrap();
        let m = view(manager).manager.unwrap();
        assert_eq!(m.heading, "Bids to review");
        assert_eq!(m.review.as_ref().unwrap().bid_id, bid.id);
        assert_eq!(m.review.unwrap().date_ranges, vec!["Mon Jul 5 – Tue Jul 6"]);
        assert!(m.skip_staff_name.is_none());
        let peer = view(people[1]);
        assert_eq!(peer.queue[0].detail, "2 days");
        assert!(peer.queue[0].bid.as_ref().unwrap().dates.is_empty());
        // Your own row is short too; the dates are in `viewer` for the box above the queue.
        let own = view(people[0]);
        assert_eq!(own.queue[0].detail, "2 days");
        let own_view = own.viewer.unwrap();
        assert_eq!(own_view.pending_ranges, vec!["Mon Jul 5 – Tue Jul 6"]);
        let pending = own_view.banner.unwrap();
        assert_eq!(pending.title, "Awaiting manager approval");
        assert_eq!(pending.body.as_deref(), Some("Withdraw your bid to change your dates."));
        assert_eq!(view(manager).queue[0].detail, "Mon Jul 5 – Tue Jul 6");

        // Returned: the note reaches its owner only, and the old picks come back.
        bidding::return_bid(&conn, bid.id, Some("July 5 is taken".into())).unwrap();
        let own = view(people[0]);
        let v = own.viewer.unwrap();
        let b = v.banner.unwrap();
        assert_eq!(b.title, "Returned by your manager");
        assert_eq!(b.body.unwrap(), "\u{201c}July 5 is taken\u{201d} Adjust your days and submit again.");
        assert_eq!(v.prefill_dates, dates(&["2027-07-05", "2027-07-06"]));
        assert!(view(people[1]).queue[0].bid.as_ref().unwrap().note.is_none());

        // Approved: next person is up.
        let bid = bidding::submit_bid(&conn, round, people[0], dates(&["2027-07-06"])).unwrap();
        bidding::approve_bid(&conn, bid.id).unwrap();
        let v = view(people[0]).viewer.unwrap();
        assert_eq!(v.approved_ranges, vec!["Tue Jul 6"]);
        assert_eq!(v.banner.unwrap().kind, "approved");
        assert_eq!(view(people[0]).turn_label.as_deref(), Some("Jordan Patel’s turn · 2 of 6"));
        assert_eq!(view(people[1]).viewer.unwrap().banner.unwrap().title, "It’s your turn");
        assert_eq!(view(people[2]).viewer.unwrap().banner.unwrap().title, "1 person ahead of you");
    }

    fn new_round(conn: &rusqlite::Connection, extra: serde_json::Value) -> i64 {
        conn.execute("UPDATE rounds SET year = 2026 WHERE id = 1", []).unwrap();
        let mut body = serde_json::json!({ "name": "Test", "year": 2027, "max_off_per_day": 2 });
        body.as_object_mut().unwrap().extend(extra.as_object().unwrap().clone());
        bidding::create_round(conn, serde_json::from_value(body).unwrap()).unwrap().id
    }

    #[test]
    fn names_are_shown_only_when_the_round_says_so() {
        for show_names in [false, true] {
            let conn = db::open_in_memory().unwrap();
            let staff = bidding::list_staff(&conn).unwrap();
            let manager = staff.iter().find(|s| s.is_manager()).unwrap();
            let people: Vec<_> = staff.iter().filter(|s| !s.is_manager()).collect();
            let round = new_round(&conn, serde_json::json!({ "show_names": show_names }));
            bidding::open_round(&conn, round).unwrap();
            let bid = bidding::submit_bid(&conn, round, people[0], dates(&["2027-07-05", "2027-07-06"])).unwrap();
            bidding::return_bid(&conn, bid.id, Some("Too long".into())).unwrap();
            let bid = bidding::submit_bid(&conn, round, people[0], dates(&["2027-07-05", "2027-07-06"])).unwrap();
            let view = |who: &Staff| decorate(bidding::round_detail(&conn, round).unwrap(), who);

            let peer = view(people[1]);
            let row = &peer.queue[0];
            let day = peer.calendar.iter().find(|c| c.date == "2027-07-05").unwrap();
            if show_names {
                assert_eq!(row.detail, "Mon Jul 5 – Tue Jul 6");
                assert_eq!(row.bid.as_ref().unwrap().dates, dates(&["2027-07-05", "2027-07-06"]));
                assert_eq!(day.names, vec![people[0].name.clone()]);
            } else {
                assert_eq!(row.detail, "2 days");
                assert!(row.bid.as_ref().unwrap().dates.is_empty());
                assert!(day.names.is_empty());
            }
            assert_eq!(day.count, 1);
            // Your own row stays short either way; the manager always gets names.
            assert_eq!(view(people[0]).queue[0].detail, "2 days");
            assert_eq!(view(manager).calendar[0].names, vec![people[0].name.clone()]);

            // Return notes stay with the owner and the manager in both modes.
            bidding::return_bid(&conn, bid.id, Some("Pick August".into())).unwrap();
            let peer = view(people[1]);
            let b = peer.queue[0].bid.as_ref().unwrap();
            assert!(b.note.is_none());
            assert!(b.dates.is_empty(), "returned picks are not days off, so they stay private");
            assert_eq!(view(people[0]).queue[0].bid.as_ref().unwrap().note.as_deref(), Some("Pick August"));
        }
    }

    #[test]
    fn skipped_people_are_told_they_can_still_bid() {
        let conn = db::open_in_memory().unwrap();
        let staff = bidding::list_staff(&conn).unwrap();
        let manager = staff.iter().find(|s| s.is_manager()).unwrap();
        let people: Vec<_> = staff.iter().filter(|s| !s.is_manager()).collect();
        let round = bidding::list_rounds(&conn).unwrap()[0].id;
        let view = |who: &Staff| decorate(bidding::round_detail(&conn, round).unwrap(), who);
        bidding::open_round(&conn, round).unwrap();
        bidding::skip_current(&conn, round).unwrap();

        let v = view(people[0]).viewer.unwrap();
        assert!(v.can_bid && v.late_bid);
        assert_eq!(v.submit_label, "Send late bid");
        let b = v.banner.unwrap();
        assert_eq!((b.kind.as_str(), b.tone.as_str(), b.title.as_str()), ("skipped", "action", "You can bid late"));
        assert_eq!(b.body.unwrap(), "Choose from the remaining dates.");
        let up = view(people[1]).viewer.unwrap();
        assert!(up.can_bid && !up.late_bid);

        // A late bid and an on-turn bid both wait; the on-turn one comes first.
        let late = bidding::submit_bid(&conn, round, people[0], dates(&["2027-07-05"])).unwrap();
        let on_turn = bidding::submit_bid(&conn, round, people[1], dates(&["2027-08-02"])).unwrap();
        let m = view(manager).manager.unwrap();
        assert_eq!(m.reviews.iter().map(|r| (r.bid_id, r.late)).collect::<Vec<_>>(), vec![(on_turn.id, false), (late.id, true)]);
        assert_eq!(m.review.unwrap().bid_id, on_turn.id);
        assert_eq!(m.reviews[1].title, format!("{} asked for 1 day after being skipped", people[0].name));
        assert_eq!(view(people[2]).queue[0].detail, "1 day (late bid)");
        // Someone bidding late isn't "ahead" of anyone: only the person on turn is.
        assert_eq!(view(people[2]).viewer.unwrap().banner.unwrap().title, "1 person ahead of you");

        // Withdrawn: skipped again, picks kept to start from.
        let v = decorate(bidding::withdraw_bid(&conn, late.id, people[0]).unwrap(), people[0]).viewer.unwrap();
        assert!(v.can_bid && v.late_bid);
        assert_eq!(v.prefill_dates, dates(&["2027-07-05"]));
        assert_eq!(v.banner.unwrap().kind, "skipped");

        // In a closed round too.
        bidding::approve_bid(&conn, on_turn.id).unwrap();
        let mut d = bidding::round_detail(&conn, round).unwrap();
        while d.round.status == "open" {
            d = bidding::skip_current(&conn, round).unwrap();
        }
        assert!(view(people[0]).viewer.unwrap().can_bid);
        assert_eq!(view(people[1]).viewer.unwrap().banner.unwrap().kind, "approved");
        let late = bidding::submit_bid(&conn, round, people[0], dates(&["2027-07-05"])).unwrap();
        assert_eq!(view(people[0]).viewer.unwrap().banner.unwrap().title, "Awaiting manager approval");
        let m = view(manager).manager.unwrap();
        assert_eq!(m.heading, "Bids to review");
        assert!(m.message.is_none());
        assert_eq!(m.review.unwrap().bid_id, late.id);
    }

    #[test]
    fn time_left_is_in_words() {
        assert_eq!(duration_words(30), "less than a minute");
        assert_eq!(duration_words(60 * 45), "45 minutes");
        assert_eq!(duration_words(3600 * 5 + 60 * 20), "5 hours 20 minutes");
        assert_eq!(duration_words(3600 * 2), "2 hours");
        assert_eq!(duration_words(86_400 + 3600 * 3 + 59), "1 day 3 hours");
        assert_eq!(duration_words(86_400 * 2), "2 days");

        let conn = db::open_in_memory().unwrap();
        let staff = bidding::list_staff(&conn).unwrap();
        let manager = staff.iter().find(|s| s.is_manager()).unwrap();
        let people: Vec<_> = staff.iter().filter(|s| !s.is_manager()).collect();
        let round = new_round(&conn, serde_json::json!({ "turn_hours": 48 }));
        bidding::open_round(&conn, round).unwrap();
        let detail = bidding::round_detail(&conn, round).unwrap();
        let due = bidding::parse_stamp(detail.round.turn_deadline_at.as_deref().unwrap()).unwrap();
        let at = due - chrono::Duration::hours(27);

        let fresh = decorate_at(detail.clone(), people[0], due - chrono::Duration::seconds(47 * 3600 + 59 * 60 + 50));
        assert!(fresh.viewer.unwrap().banner.unwrap().body.unwrap().ends_with(" Submit within 2 days to keep your turn."));
        let up = decorate_at(detail.clone(), people[0], at).viewer.unwrap().banner.unwrap();
        assert_eq!(up.body.unwrap(), "Choose up to 20 days. Your manager will review them. Submit within 1 day 3 hours to keep your turn.");
        let next = decorate_at(detail.clone(), people[1], at).viewer.unwrap().banner.unwrap();
        assert_eq!(next.body.unwrap(), format!("{} is up now, with 1 day 3 hours left.", people[0].name));
        let m = decorate_at(detail, manager, at).manager.unwrap();
        assert_eq!(
            m.message.unwrap(),
            format!("It’s {}’s turn. 1 day 3 hours left before they're skipped.", people[0].name)
        );
    }

    #[test]
    fn rules_read_plainly() {
        let conn = db::open_in_memory().unwrap();
        let plain = bidding::list_rounds(&conn).unwrap()[0].clone();
        assert_eq!(
            plain.rules,
            vec![
                "Up to 2 people off each day",
                "Your manager approves each bid",
                "Only the manager can see who is off each day",
                "If you’re skipped, you can still bid on available dates",
            ]
        );
        let id = new_round(
            &conn,
            serde_json::json!({
                "approval": "auto", "show_names": true, "turn_hours": 48,
                "exceptions": [
                    { "start_date": "2027-12-24", "end_date": "2027-12-26", "max_off": 0, "label": "Holiday" },
                    { "start_date": "2027-07-04", "end_date": "2027-07-04", "max_off": 1 },
                ]
            }),
        );
        assert_eq!(
            bidding::get_round(&conn, id).unwrap().rules,
            vec![
                "Up to 2 people off each day",
                "1 person off Jul 4",
                "Nobody off Dec 24 – Dec 26 (Holiday)",
                "Bids are approved automatically",
                "48 hours per turn",
                "Everyone can see who is off each day",
                "If you’re skipped, you can still bid on available dates",
            ]
        );
    }
}
