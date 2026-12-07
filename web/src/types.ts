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

export interface YearHomeData {
  years: { id: number; year: number }[];
  home_id: number | null;
  next_year: number | null;
}

export interface Round {
  id: number;
  name: string;
  year: number;
  status: RoundStatus;
  status_label: string;
  summary: string; // e.g. "Up to 2 people off each day"
  max_off_per_day: number;
  current_staff_id: number | null;
  approval: Approval;
  show_names: boolean; // staff see who is off each day, not just how many
  turn_hours: number | null; // null = no time limit
  exceptions: DayLimit[]; // days with a different limit, by start date; never overlap
  turn_deadline_at: string | null; // UTC; null while no clock runs
  rules: string[]; // short sentences, listed as they are
}

export type Approval = "manager" | "auto";

/** A different daily limit for a run of days. max_off 0 means nobody may be off. */
export interface DayLimit {
  start_date: IsoDate; // inclusive
  end_date: IsoDate; // inclusive
  max_off: number;
  label?: string | null;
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
  late: boolean; // sent after being skipped; never moves the queue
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
  full: boolean; // no more people can be off: count reached the limit, or the day is blocked
  limit: number; // how many people may be off this day
  blocked: boolean; // nobody may be off (limit 0)
  names: string[]; // who is off, by seniority; empty unless this viewer may see names
}

export interface RoundDetail {
  turn_label?: string | null;
  round: Round;
  queue: QueueEntry[]; // ordered by seniority
  calendar: CalendarDay[]; // dates with count > 0, plus days whose limit differs from the default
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
  show_rules_on_entry?: boolean;
  submit_label: string;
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
  late_bid: boolean; // can_bid because you were skipped: the bid is late and won't move the queue
}

export interface Review {
  bid_id: number;
  staff_name: string;
  title: string;
  dates: IsoDate[];
  date_ranges: string[];
  submitted_at: string | null;
  late: boolean; // deciding it does not move the queue
}

export interface ManagerPanel {
  heading: string;
  message: string | null;
  can_open: boolean;
  review: Review | null; // same as reviews[0]
  reviews: Review[]; // every bid waiting: the on-turn one first, then late bids oldest first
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

/** Someone waiting for the manager to approve their request to join. */
export interface JoinRequest {
  id: number;
  name: string;
  email: string;
}

/** Changes to a person. Omitted fields stay as they are. */
export interface StaffUpdate {
  name?: string;
  email?: string;
  seniority_rank?: number;
  allotment_days?: number;
  role?: Role;
}

/** One line in the manager's activity log. */
export interface ActivityEvent {
  id: number;
  at: string; // RFC 3339, UTC
  actor_id: number | null;
  actor_name: string;
  action: string; // e.g. "bid.approved"
  summary: string;
  round_id: number | null;
}

export interface NewRound {
  name: string;
  year: number;
  max_off_per_day: number;
  approval?: Approval; // defaults to "manager"
  show_names?: boolean;
  turn_hours?: number | null; // omitted or null: no time limit
  exceptions?: DayLimit[];
}

/** Changes to a draft round. Omitted fields stay; `exceptions` replaces the list; `turn_hours: null` removes the limit. */
export type RoundUpdate = Partial<NewRound>;
