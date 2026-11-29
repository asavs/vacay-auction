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
    pub max_off_per_day: i64,
    pub current_staff_id: Option<i64>,
}

#[derive(Debug, Clone, Serialize, PartialEq)]
pub struct Bid {
    pub id: i64,
    pub round_id: i64,
    pub staff_id: i64,
    pub dates: Vec<String>,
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
