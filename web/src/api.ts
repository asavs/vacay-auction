// Typed API client. Every backend call goes through here, so the base path and
// the prototype auth headers (X-Staff-Id, X-Staff-Passcode) live in exactly one place.

import type { ActivityEvent, Bid, IsoDate, JoinRequest, NewRound, NewStaff, Round, RoundDetail, RoundUpdate, Staff, StaffUpdate, YearHomeData } from "./types";

// Relative: same origin in production (backend serves dist/ at /),
// proxied to http://localhost:18427 by the Vite dev server.
const BASE = "/api";
const STORAGE_KEY = "vacay.staffId";
const PASSCODE_KEY = "vacay.managerPasscode";

export class ApiError extends Error {
  readonly status: number; // 0 = network failure
  constructor(message: string, status: number) {
    super(message);
    this.name = "ApiError";
    this.status = status;
  }
}

// ---- current user (prototype auth: an id + manager passcode remembered locally) ----

let currentStaffId: number | null = null;
let currentPasscode: string | null = null;

export function getStoredStaffId(): number | null {
  try {
    const raw = localStorage.getItem(STORAGE_KEY);
    const id = raw == null ? NaN : parseInt(raw, 10);
    return Number.isInteger(id) ? id : null;
  } catch {
    return null;
  }
}

export function setStaffId(id: number | null): void {
  currentStaffId = id;
  try {
    if (id == null) localStorage.removeItem(STORAGE_KEY);
    else localStorage.setItem(STORAGE_KEY, String(id));
  } catch {
    /* storage unavailable (private mode etc.): keep it in memory only */
  }
}

export function loadPasscode(): void {
  try { currentPasscode = localStorage.getItem(PASSCODE_KEY); } catch { currentPasscode = null; }
}

/** Remember (or clear, with null) the manager passcode to send with requests. */
export function setPasscode(passcode: string | null): void {
  currentPasscode = passcode;
  try {
    if (passcode == null) localStorage.removeItem(PASSCODE_KEY);
    else localStorage.setItem(PASSCODE_KEY, passcode);
  } catch {
    /* storage unavailable: keep it in memory only */
  }
}

/** True when the server turned us away for want of a manager passcode. */
export function isPasscodeError(err: unknown): boolean {
  return err instanceof ApiError && err.status === 401 && err.message === "manager passcode required";
}

// ---- core request ----

type Method = "GET" | "POST" | "PUT" | "DELETE";

async function request<T>(method: Method, path: string, body?: unknown, auth = true): Promise<T> {
  const headers: Record<string, string> = { Accept: "application/json" };
  if (body !== undefined) headers["Content-Type"] = "application/json";
  if (auth && currentStaffId != null) {
    headers["X-Staff-Id"] = String(currentStaffId);
    if (currentPasscode) headers["X-Staff-Passcode"] = currentPasscode;
  }

  let res: Response;
  try {
    res = await fetch(BASE + path, {
      method,
      headers,
      body: body === undefined ? undefined : JSON.stringify(body),
    });
  } catch {
    throw new ApiError("Can't reach the server. Check your connection and try again.", 0);
  }

  const text = await res.text();
  let data: unknown = null;
  if (text) {
    try {
      data = JSON.parse(text);
    } catch {
      data = null;
    }
  }

  if (!res.ok) {
    const err = data as { error?: unknown } | null;
    const msg = err && typeof err.error === "string" && err.error ? err.error : `Request failed (${res.status})`;
    throw new ApiError(msg, res.status);
  }
  return data as T;
}

// ---- endpoints ----

export const api = {
  listStaff: () => request<Staff[]>("GET", "/staff", undefined, false),
  createStaff: (staff: NewStaff) => request<Staff>("POST", "/staff", staff),
  updateStaff: (id: number, changes: StaffUpdate) => request<Staff>("PUT", `/staff/${id}`, changes),
  removeStaff: (id: number) => request<boolean>("DELETE", `/staff/${id}`),
  events: () => request<ActivityEvent[]>("GET", "/events"),
  join: (request_: { name: string; email: string }) => request<JoinRequest>("POST", "/join", request_, false),
  listJoinRequests: () => request<JoinRequest[]>("GET", "/join-requests"),
  approveJoin: (id: number) => request<Staff>("POST", `/join-requests/${id}/approve`),
  rejectJoin: (id: number) => request<boolean>("POST", `/join-requests/${id}/reject`),
  setMyPasscode: (passcode: string | null) => request<boolean>("PUT", "/me/passcode", { passcode }),
  me: () => request<Staff>("GET", "/me"),
  myFeed: () => request<{ path: string; scope: "personal" | "unit" }>("GET", "/me/feed"),

  yearHome: async (me: Staff): Promise<YearHomeData> => {
    try {
      return await request<YearHomeData>("GET", "/years");
    } catch (err) {
      if (!(err instanceof ApiError) || err.status !== 404) throw err;
      // Older servers expose only the newest-first list of rounds.
      const rounds = await request<Round[]>("GET", "/rounds");
      const preferred = rounds.find(r => r.status === "open") ?? rounds.find(r => r.status === "closed") ?? rounds[0];
      const years = [...new Set(rounds.map(r => r.year))].map(year => {
        const candidates = rounds.filter(r => r.year === year);
        const r = candidates.find(r => r.status === "open") ?? candidates.find(r => r.status === "closed") ?? candidates[0];
        return { id: r.id, year };
      });
      return { years, home_id: preferred?.id ?? null,
        next_year: me.role === "manager" ? (years[0]?.year ?? new Date().getFullYear()) + 1 : null };
    }
  },
  createRound: (round: NewRound) => request<Round>("POST", "/rounds", round),
  updateRound: (id: number, changes: RoundUpdate) => request<Round>("PUT", `/rounds/${id}`, changes),
  markRulesSeen: (id: number) => request<boolean>("PUT", `/rounds/${id}/rules-seen`),
  getRound: (id: number) => request<RoundDetail>("GET", `/rounds/${id}`),
  openRound: (id: number) => request<RoundDetail>("POST", `/rounds/${id}/open`),
  skipCurrent: (roundId: number) => request<RoundDetail>("POST", `/rounds/${roundId}/skip`),

  submitBid: (roundId: number, dates: IsoDate[]) => request<Bid>("POST", `/rounds/${roundId}/bids`, { dates }),
  approveBid: (bidId: number) => request<RoundDetail>("POST", `/bids/${bidId}/approve`),
  withdrawBid: (bidId: number) => request<RoundDetail>("POST", `/bids/${bidId}/withdraw`),
  returnBid: (bidId: number, note: string) => request<RoundDetail>("POST", `/bids/${bidId}/return`, { note }),
};

export function errorMessage(err: unknown): string {
  return err instanceof Error ? err.message : String(err);
}
