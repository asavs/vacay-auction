//! What each person sees: wording, labels and permissions for a round.
//!
//! Every client used to work this out for itself, and they drifted. The
//! backend now decides once and the clients only draw it. Nothing here
//! changes data; `bidding` still enforces the rules.

use chrono::NaiveDate;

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

fn banner(kind: &str, tone: &str, title: impl Into<String>, body: Option<String>) -> Banner {
    Banner { kind: kind.into(), tone: tone.into(), title: title.into(), body }
}

/// States that still need a turn.
fn unfinished(state: &str) -> bool {
    !matches!(state, "approved" | "skipped")
}

fn banner_for(detail: &RoundDetail, index: usize) -> Banner {
    let entry = &detail.queue[index];
    let days = entry.bid.as_ref().map(|b| b.dates.len() as i64).unwrap_or(0);
    match entry.state.as_str() {
        "approved" => return banner("approved", "success", "Approved", Some(format!("{} locked in.", plural(days, "day")))),
        "skipped" => {
            return banner(
                "skipped",
                "warning",
                "You were skipped",
                Some("Your turn passed. Talk to your manager if you still need to bid.".into()),
            )
        }
        _ => {}
    }
    match detail.round.status.as_str() {
        "draft" => return banner("draft", "info", "Not open yet", Some("Your manager hasn't opened this round.".into())),
        "closed" => return banner("closed", "info", "Round closed", None),
        _ => {}
    }
    match entry.state.as_str() {
        "current" => banner(
            "up",
            "action",
            "You're up",
            Some(format!("Pick up to {}, then submit.", plural(entry.staff.allotment_days, "day"))),
        ),
        "returned" => {
            let note = entry.bid.as_ref().and_then(|b| b.note.clone()).filter(|n| !n.is_empty());
            // The title stays short; a long note reads better underneath it.
            let body = match note {
                Some(n) => format!("\u{201c}{n}\u{201d} Adjust your days and submit again."),
                None => "Adjust your days and submit again.".into(),
            };
            banner("returned", "warning", "Returned by your manager", Some(body))
        }
        "pending_approval" => {
            banner("pending", "info", "Waiting on manager", Some(format!("You asked for {}.", plural(days, "day"))))
        }
        _ => {
            let ahead = detail.queue[..index].iter().filter(|e| unfinished(&e.state)).count() as i64;
            let who = detail.queue.iter().find(|e| Some(e.staff.id) == detail.round.current_staff_id);
            let title = match ahead {
                0 => "You're next".to_string(),
                1 => "1 person ahead of you".to_string(),
                n => format!("{n} people ahead of you"),
            };
            banner("waiting", "info", title, who.map(|w| format!("{} is up now.", w.staff.name)))
        }
    }
}

fn manager_panel(detail: &RoundDetail) -> ManagerPanel {
    let queue = &detail.queue;
    let mut panel = ManagerPanel { message: None, can_open: false, review: None, skip_staff_name: None };
    match detail.round.status.as_str() {
        "draft" => {
            panel.can_open = !queue.is_empty();
            panel.message = Some(format!(
                "{} in the queue. Opening the round puts the most senior person up first.",
                plural(queue.len() as i64, "person")
            ));
            return panel;
        }
        "closed" => {
            panel.message = Some("This round is closed.".into());
            return panel;
        }
        _ => {}
    }

    let pending = queue.iter().find(|e| e.state == "pending_approval").and_then(|e| e.bid.as_ref().map(|b| (e, b)));
    if let Some((entry, bid)) = pending {
        panel.review = Some(Review {
            bid_id: bid.id,
            staff_name: entry.staff.name.clone(),
            title: format!("{} asked for {}", entry.staff.name, plural(bid.dates.len() as i64, "day")),
            dates: bid.dates.clone(),
            date_ranges: bid.date_ranges.clone(),
            submitted_at: bid.submitted_at.clone(),
        });
        return panel;
    }

    let current = queue.iter().find(|e| Some(e.staff.id) == detail.round.current_staff_id);
    match current {
        Some(e) if e.state == "current" || e.state == "returned" => {
            panel.skip_staff_name = Some(e.staff.name.clone());
            panel.message = Some(if e.state == "returned" {
                format!("{} is revising a returned bid.", e.staff.name)
            } else {
                format!("{} is up and hasn't submitted yet.", e.staff.name)
            });
        }
        _ => {
            let left = queue.iter().any(|e| unfinished(&e.state));
            panel.message =
                Some(if left { "Nothing waiting on you right now." } else { "Everyone has had their turn." }.into());
        }
    }
    panel
}

/// Fill in everything that depends on who is looking, and hide what they
/// should not see: staff get other people's day counts, not their dates or
/// return notes. A manager sees everything.
pub fn decorate(mut detail: RoundDetail, viewer: &Staff) -> RoundDetail {
    let is_manager = viewer.is_manager();
    let my_index = detail.queue.iter().position(|e| e.staff.id == viewer.id);

    let mut me = Viewer {
        staff_id: viewer.id,
        is_manager,
        banner: my_index.map(|i| banner_for(&detail, i)),
        can_bid: false,
        allotment_days: viewer.allotment_days,
        prefill_dates: Vec::new(),
        approved_dates: Vec::new(),
        approved_ranges: Vec::new(),
        pending_bid_id: None,
        pending_ranges: Vec::new(),
    };

    if let Some(entry) = my_index.map(|i| &detail.queue[i]) {
        me.can_bid = detail.round.status == "open"
            && detail.round.current_staff_id == Some(viewer.id)
            && matches!(entry.state.as_str(), "current" | "returned");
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

    let manager = is_manager.then(|| manager_panel(&detail));

    for entry in &mut detail.queue {
        let you = entry.staff.id == viewer.id;
        let may_see = is_manager || you;
        entry.is_you = you;
        entry.detail = match &entry.bid {
            // Only the manager gets dates and notes in the queue. Your own are already
            // shown once above it (banner and "your days" box), so your row stays short.
            Some(bid) if matches!(entry.state.as_str(), "approved" | "pending_approval") => {
                if is_manager { bid.date_ranges.join(", ") } else { plural(bid.dates.len() as i64, "day") }
            }
            Some(Bid { note: Some(note), .. }) if entry.state == "returned" && is_manager => format!("Note: {note}"),
            _ => format!("{} allotted", plural(entry.staff.allotment_days, "day")),
        };
        if !may_see {
            if let Some(bid) = &mut entry.bid {
                bid.dates.clear();
                bid.date_ranges.clear();
                bid.note = None;
            }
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
        assert_eq!(v.banner.unwrap().title, "You're up");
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
    fn each_person_gets_their_own_view() {
        let conn = db::open_in_memory().unwrap();
        let staff = bidding::list_staff(&conn).unwrap();
        let manager = staff.iter().find(|s| s.is_manager()).unwrap();
        let people: Vec<_> = staff.iter().filter(|s| !s.is_manager()).collect();
        let round = bidding::list_rounds(&conn).unwrap()[0].id;
        let view = |who: &Staff| decorate(bidding::round_detail(&conn, round).unwrap(), who);

        assert_eq!(bidding::list_rounds(&conn).unwrap()[0].summary, "Up to 2 people off each day");

        // Draft: staff wait, the manager can open.
        assert_eq!(view(people[0]).viewer.unwrap().banner.unwrap().kind, "draft");
        assert!(view(manager).manager.unwrap().can_open);
        assert!(view(people[0]).manager.is_none());

        bidding::open_round(&conn, round).unwrap();
        let first = view(people[0]).viewer.unwrap();
        assert!(first.can_bid);
        assert_eq!(first.banner.unwrap().title, "You're up");
        let third = view(people[2]).viewer.unwrap();
        assert!(!third.can_bid);
        assert_eq!(third.banner.unwrap().title, "2 people ahead of you");
        assert_eq!(view(manager).manager.unwrap().skip_staff_name.as_deref(), Some(people[0].name.as_str()));

        // Pending: the manager reviews; a peer sees a day count but no dates.
        let bid = bidding::submit_bid(&conn, round, people[0], dates(&["2027-07-05", "2027-07-06"])).unwrap();
        let m = view(manager).manager.unwrap();
        assert_eq!(m.review.as_ref().unwrap().bid_id, bid.id);
        assert_eq!(m.review.unwrap().date_ranges, vec!["Mon Jul 5 – Tue Jul 6"]);
        assert!(m.skip_staff_name.is_none());
        let peer = view(people[1]);
        assert_eq!(peer.queue[0].detail, "2 days");
        assert!(peer.queue[0].bid.as_ref().unwrap().dates.is_empty());
        // Your own row is short too; the dates are in `viewer` for the box above the queue.
        let own = view(people[0]);
        assert_eq!(own.queue[0].detail, "2 days");
        assert_eq!(own.viewer.unwrap().pending_ranges, vec!["Mon Jul 5 – Tue Jul 6"]);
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
        assert_eq!(view(people[1]).viewer.unwrap().banner.unwrap().title, "You're up");
        assert_eq!(view(people[2]).viewer.unwrap().banner.unwrap().title, "1 person ahead of you");
    }
}
