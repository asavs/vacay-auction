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
  status_label: string;
  summary: string; // e.g. "Up to 2 people off each day"
  max_off_per_day: number;
  current_staff_id: number | null;
}

export type BidStatus = "pending" | "approved" | "returned" | "skipped";

export interface Bid {
  id: number;
  round_id: number;
  staff_id: number;
  dates: IsoDate[]; // empty for other people's bids unless you are the manager
  date_ranges: string[]; // e.g. "Mon Jul 5 – Wed Jul 7"
  status: BidStatus;
  note: string | null;
  submitted_at: string | null;
  decided_at: string | null;
}

export type QueueState = "waiting" | "current" | "pending_approval" | "returned" | "approved" | "skipped";

export interface QueueEntry {
  staff: Staff;
  state: QueueState;
  state_label: string;
  detail: string; // line under the name, worded by the backend
  is_you: boolean;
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
  viewer: Viewer;
  manager: ManagerPanel | null; // managers only
}

// Everything below is decided by the backend (backend/src/view.rs); clients only draw it.

export type BannerKind = "up" | "pending" | "waiting" | "returned" | "approved" | "skipped" | "draft" | "closed";
export type Tone = "action" | "info" | "success" | "warning";

export interface Banner {
  kind: BannerKind;
  tone: Tone;
  title: string;
  body: string | null;
}

export interface Viewer {
  staff_id: number;
  is_manager: boolean;
  banner: Banner | null;
  can_bid: boolean;
  allotment_days: number;
  prefill_dates: IsoDate[];
  approved_dates: IsoDate[];
  approved_ranges: string[];
  pending_bid_id: number | null; // set while your bid awaits approval; it can still be withdrawn
  pending_ranges: string[];
}

export interface Review {
  bid_id: number;
  staff_name: string;
  title: string;
  dates: IsoDate[];
  date_ranges: string[];
  submitted_at: string | null;
}

export interface ManagerPanel {
  message: string | null;
  can_open: boolean;
  review: Review | null;
  skip_staff_name: string | null;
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
