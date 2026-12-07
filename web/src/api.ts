// Typed API client. Every backend call goes through here, so the base path and
// the prototype auth header (X-Staff-Id) live in exactly one place.

import type { Bid, IsoDate, NewRound, NewStaff, Round, RoundDetail, RoundUpdate, Staff } from "./types";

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

async function request<T>(method: Method, path: string, body?: unknown, auth = true): Promise<T> {
  const headers: Record<string, string> = { Accept: "application/json" };
  if (body !== undefined) headers["Content-Type"] = "application/json";
  if (auth && currentStaffId != null) headers["X-Staff-Id"] = String(currentStaffId);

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
  me: () => request<Staff>("GET", "/me"),
  myFeed: () => request<{ path: string; scope: "personal" | "unit" }>("GET", "/me/feed"),

  listRounds: () => request<Round[]>("GET", "/rounds"),
  createRound: (round: NewRound) => request<Round>("POST", "/rounds", round),
  updateRound: (id: number, changes: RoundUpdate) => request<Round>("PUT", `/rounds/${id}`, changes),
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
