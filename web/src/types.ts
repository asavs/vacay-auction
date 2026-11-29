// Types mirroring the backend API contract (snake_case, integer ids, "YYYY-MM-DD" dates).

export type IsoDate = string; // "YYYY-MM-DD"
export type Role = "manager" | "staff";

export interface Staff {
  id: number;
  name: string;
  email: string;
  seniority_rank: number; // 1 = most senior
  allotment_days: number;
  role: Role;
}

export type RoundStatus = "draft" | "open" | "closed";

export interface Round {
  id: number;
  name: string;
  year: number;
  status: RoundStatus;
  max_off_per_day: number;
  current_staff_id: number | null;
}

export type BidStatus = "pending" | "approved" | "returned" | "skipped";

export interface Bid {
  id: number;
  round_id: number;
  staff_id: number;
  dates: IsoDate[];
  status: BidStatus;
  note: string | null;
  submitted_at: string | null;
  decided_at: string | null;
}

export type QueueState = "waiting" | "current" | "pending_approval" | "returned" | "approved" | "skipped";

export interface QueueEntry {
  staff: Staff;
  state: QueueState;
  bid: Bid | null;
}

export interface CalendarDay {
  date: IsoDate;
  count: number;
  full: boolean;
}

export interface RoundDetail {
  round: Round;
  queue: QueueEntry[]; // ordered by seniority
  calendar: CalendarDay[]; // only dates with count > 0
}

// Request bodies
export interface NewStaff {
  name: string;
  email: string;
  seniority_rank: number;
  allotment_days: number;
  role: Role;
}

export interface NewRound {
  name: string;
  year: number;
  max_off_per_day: number;
}
