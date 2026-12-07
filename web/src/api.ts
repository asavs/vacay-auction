// Typed API client. Every backend call goes through here, so the base path and
// the prototype auth header (X-Staff-Id) live in exactly one place.

import type { Bid, IsoDate, NewRound, NewStaff, Round, RoundDetail, RoundUpdate, Staff, YearHomeData } from "./types";

// Relative: same origin in production (backend serves dist/ at /),
// proxied to http://localhost:18427 by the Vite dev server.
const BASE = "/api";
const STORAGE_KEY = "vacay.staffId";

export class ApiError extends Error {
  readonly status: number; // 0 = network failure
  constructor(message: string, status: number) {
    super(message);
    this.name = "ApiError";
    this.status = status;
  }
}

// ---- current user (prototype auth: an id remembered in localStorage) ----

let currentStaffId: number | null = null;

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

// ---- core request ----

type Method = "GET" | "POST" | "PUT";

async function request<T>(method: Method, path: string, body?: unknown, auth = true, asStaffId?: number): Promise<T> {
  const headers: Record<string, string> = { Accept: "application/json" };
  if (body !== undefined) headers["Content-Type"] = "application/json";
  // `asStaffId` lets a screen with no signed-in identity (the picker) act as a staff
  // member explicitly; everything else uses the remembered id.
  const staffId = asStaffId ?? currentStaffId;
  if (auth && staffId != null) headers["X-Staff-Id"] = String(staffId);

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
  createStaff: (staff: NewStaff, asStaffId?: number) => request<Staff>("POST", "/staff", staff, true, asStaffId),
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
