//! JSON types shared by the API. Field names match the API contract (snake_case).

use serde::{Deserialize, Serialize};

pub const ROLE_MANAGER: &str = "manager";
pub const ROLE_STAFF: &str = "staff";

#[derive(Debug, Clone, Serialize, PartialEq)]
pub struct Staff {
    pub id: i64,
    pub name: String,
    pub email: String,
    pub seniority_rank: i64,
    pub allotment_days: i64,
    pub role: String,
    /// "active" | "pending". A pending row is a join request, not a person in the app.
    #[serde(skip)]
    pub status: String,
    /// SHA-256 of the manager's passcode; never sent to clients.
    #[serde(skip)]
    pub passcode_hash: Option<String>,
}

impl Staff {
    pub fn is_manager(&self) -> bool {
        self.role == ROLE_MANAGER
    }
}

/// Someone asking to be added to the list, waiting on the manager.
#[derive(Debug, Clone, Serialize, PartialEq)]
pub struct JoinRequest {
    pub id: i64,
    pub name: String,
    pub email: String,
}

/// One entry in the activity log: who did what, in plain words.
#[derive(Debug, Clone, Serialize, PartialEq)]
pub struct Event {
    pub id: i64,
    /// RFC 3339, UTC.
    pub at: String,
    pub actor_id: Option<i64>,
    pub actor_name: String,
    /// Stable machine key, e.g. "bid.approved".
    pub action: String,
    pub summary: String,
    pub round_id: Option<i64>,
}

/// Changes to a staff member. Omitted fields stay as they are.
#[derive(Debug, Clone, Default, Deserialize)]
pub struct StaffUpdate {
    #[serde(default)]
    pub name: Option<String>,
    #[serde(default)]
    pub email: Option<String>,
    #[serde(default)]
    pub seniority_rank: Option<i64>,
    #[serde(default)]
    pub allotment_days: Option<i64>,
    #[serde(default)]
    pub role: Option<String>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct NewJoin {
    pub name: String,
    #[serde(default)]
    pub email: String,
}

/// Set (or clear, with null/empty) the manager's sign-in passcode.
#[derive(Debug, Clone, Deserialize)]
pub struct PasscodeRequest {
    #[serde(default)]
    pub passcode: Option<String>,
}

#[derive(Debug, Clone, Serialize, PartialEq)]
pub struct VacationYear {
    pub id: i64,
    pub year: i32,
}

#[derive(Debug, Serialize)]
pub struct YearHome {
    pub years: Vec<VacationYear>,
    pub home_id: Option<i64>,
    pub next_year: Option<i32>,
}

#[derive(Debug, Clone, Serialize, PartialEq)]
pub struct Round {
    pub id: i64,
    pub name: String,
    pub year: i32,
    /// "draft" | "open" | "closed"
    pub status: String,
    /// Display text for `status`.
    pub status_label: String,
    /// One plain sentence about the round's rule, e.g. "Up to 2 people off each day".
    pub summary: String,
    pub max_off_per_day: i64,
    pub current_staff_id: Option<i64>,
    /// "manager" (each bid is reviewed) | "auto" (a valid bid is approved on submit).
    pub approval: String,
    /// When true, staff see who is off on which days, not just how many.
    pub show_names: bool,
    /// Hours each person gets for their turn; None means no time limit.
    pub turn_hours: Option<i64>,
    /// Days whose limit differs from `max_off_per_day`, by start date. Ranges never overlap.
    pub exceptions: Vec<DayLimit>,
    /// When the current person's clock runs out (UTC). None while no clock is running,
    /// including while their bid waits on the manager.
    pub turn_deadline_at: Option<String>,
    /// The round's rules as short sentences, ready to list as they are.
    pub rules: Vec<String>,
}

/// A different daily limit for a run of days. `max_off` 0 means nobody may be off.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct DayLimit {
    /// Inclusive, "YYYY-MM-DD".
    pub start_date: String,
    /// Inclusive, "YYYY-MM-DD".
    pub end_date: String,
    pub max_off: i64,
    #[serde(default)]
    pub label: Option<String>,
}

#[derive(Debug, Clone, Serialize, PartialEq)]
pub struct Bid {
    pub id: i64,
    pub round_id: i64,
    pub staff_id: i64,
    pub dates: Vec<String>,
    /// `dates` as readable runs, e.g. "Mon Jul 5 – Wed Jul 7".
    pub date_ranges: Vec<String>,
    /// "pending" | "approved" | "returned" | "skipped"
    pub status: String,
    pub note: Option<String>,
    pub submitted_at: Option<String>,
    pub decided_at: Option<String>,
    /// Sent by someone after they were skipped. Late bids never move the queue.
    pub late: bool,
}

#[derive(Debug, Clone, Serialize, PartialEq)]
pub struct QueueEntry {
    pub staff: Staff,
    /// "waiting" | "current" | "pending_approval" | "returned" | "approved" | "skipped"
    pub state: String,
    /// Display text for `state`.
    pub state_label: String,
    /// One line under the name, already filtered for whoever is asking.
    pub detail: String,
    pub is_you: bool,
    pub bid: Option<Bid>,
}

#[derive(Debug, Clone, Serialize, PartialEq)]
pub struct CalendarDay {
    pub date: String,
    pub count: i64,
    /// True when no more people can be off: count has reached the limit, or the day is blocked.
    pub full: bool,
    /// How many people may be off this day.
    pub limit: i64,
    /// Nobody may be off this day (limit 0).
    pub blocked: bool,
    /// Who is off (approved or awaiting approval), by seniority. Empty unless the viewer may see names.
    pub names: Vec<String>,
}

#[derive(Debug, Clone, Serialize, PartialEq)]
pub struct RoundDetail {
    #[serde(skip)]
    pub rules_seen_by: Vec<i64>,
    /// Name and position of the active bidder in the seniority queue, when bidding is open.
    pub turn_label: Option<String>,
    pub round: Round,
    pub queue: Vec<QueueEntry>,
    pub calendar: Vec<CalendarDay>,
    /// What the caller sees and may do. Filled in by `view::decorate`.
    pub viewer: Option<Viewer>,
    /// Present for managers only.
    pub manager: Option<ManagerPanel>,
}

/// Status message at the top of a round. `kind` picks the icon, `tone` the colour.
#[derive(Debug, Clone, Serialize, PartialEq)]
pub struct Banner {
    /// "up" | "pending" | "waiting" | "returned" | "approved" | "skipped" | "draft" | "closed"
    pub kind: String,
    /// "action" | "info" | "success" | "warning"
    pub tone: String,
    pub title: String,
    pub body: Option<String>,
}

#[derive(Debug, Clone, Serialize, PartialEq)]
pub struct Viewer {
    pub show_rules_on_entry: bool,
    pub submit_label: String,
    pub staff_id: i64,
    pub is_manager: bool,
    /// None when the caller is not in the queue (a manager).
    pub banner: Option<Banner>,
    pub can_bid: bool,
    pub allotment_days: i64,
    /// Days to preselect when revising a returned bid.
    pub prefill_dates: Vec<String>,
    pub approved_dates: Vec<String>,
    pub approved_ranges: Vec<String>,
    /// Set while the caller's bid awaits approval; it can still be withdrawn.
    pub pending_bid_id: Option<i64>,
    pub pending_ranges: Vec<String>,
    /// True when `can_bid` is because you were skipped: the bid is late and won't move the queue.
    pub late_bid: bool,
}

#[derive(Debug, Clone, Serialize, PartialEq)]
pub struct ManagerPanel {
    pub heading: String,
    pub message: Option<String>,
    pub can_open: bool,
    /// The first bid waiting for a decision, if any (same as `reviews[0]`).
    pub review: Option<Review>,
    /// Every bid waiting for a decision: the on-turn bid first, then late bids oldest first.
    pub reviews: Vec<Review>,
    /// Set when the person who is up can be skipped.
    pub skip_staff_name: Option<String>,
}

#[derive(Debug, Clone, Serialize, PartialEq)]
pub struct Review {
    pub bid_id: i64,
    pub staff_name: String,
    pub title: String,
    pub dates: Vec<String>,
    pub date_ranges: Vec<String>,
    pub submitted_at: Option<String>,
    /// Sent after the person was skipped; deciding it does not move the queue.
    pub late: bool,
}

// ---- request bodies ----

#[derive(Debug, Clone, Deserialize)]
pub struct NewStaff {
    pub name: String,
    pub email: String,
    pub seniority_rank: i64,
    pub allotment_days: i64,
    pub role: String,
}

#[derive(Debug, Clone, Deserialize)]
pub struct NewRound {
    pub name: String,
    pub year: i32,
    pub max_off_per_day: i64,
    /// Defaults to "manager".
    #[serde(default)]
    pub approval: Option<String>,
    #[serde(default)]
    pub show_names: Option<bool>,
    /// Omitted or null: no time limit.
    #[serde(default)]
    pub turn_hours: Option<i64>,
    #[serde(default)]
    pub exceptions: Option<Vec<DayLimit>>,
}

/// Changes to a draft round. Omitted fields stay as they are; `exceptions`
/// replaces the whole list; `turn_hours: null` turns the time limit off.
#[derive(Debug, Clone, Default, Deserialize)]
pub struct RoundUpdate {
    #[serde(default)]
    pub name: Option<String>,
    #[serde(default)]
    pub year: Option<i32>,
    #[serde(default)]
    pub max_off_per_day: Option<i64>,
    #[serde(default)]
    pub approval: Option<String>,
    #[serde(default)]
    pub show_names: Option<bool>,
    #[serde(default, deserialize_with = "present")]
    pub turn_hours: Option<Option<i64>>,
    #[serde(default)]
    pub exceptions: Option<Vec<DayLimit>>,
}

/// Tells "field sent as null" (Some(None)) apart from "field left out" (None).
fn present<'de, D, T>(d: D) -> Result<Option<Option<T>>, D::Error>
where
    D: serde::Deserializer<'de>,
    T: Deserialize<'de>,
{
    Option::<T>::deserialize(d).map(Some)
}

#[derive(Debug, Clone, Deserialize)]
pub struct BidRequest {
    pub dates: Vec<String>,
}

#[derive(Debug, Clone, Default, Deserialize)]
pub struct ReturnRequest {
    #[serde(default)]
    pub note: Option<String>,
}
