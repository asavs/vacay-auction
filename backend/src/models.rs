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
}

impl Staff {
    pub fn is_manager(&self) -> bool {
        self.role == ROLE_MANAGER
    }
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
    pub full: bool,
}

#[derive(Debug, Clone, Serialize, PartialEq)]
pub struct RoundDetail {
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
}

#[derive(Debug, Clone, Serialize, PartialEq)]
pub struct ManagerPanel {
    pub message: Option<String>,
    pub can_open: bool,
    /// The bid waiting for a decision, if any.
    pub review: Option<Review>,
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
