// Date + text formatting. Dates stay as "YYYY-MM-DD" strings; we never parse them
// with the local-time Date constructor, so there are no timezone shifts.

import type { IsoDate } from "./types";

const pad = (n: number) => String(n).padStart(2, "0");

export function isoDate(year: number, month0: number, day: number): IsoDate {
  return `${year}-${pad(month0 + 1)}-${pad(day)}`;
}

export const MONTHS = [
  "January", "February", "March", "April", "May", "June",
  "July", "August", "September", "October", "November", "December",
];
export const WEEKDAYS_SHORT = ["S", "M", "T", "W", "T", "F", "S"];
const DOWS = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];

function parts(iso: IsoDate): [number, number, number] {
  const [y, m, d] = iso.slice(0, 10).split("-").map(Number);
  return [y, m, d];
}

export function formatDate(iso: IsoDate): string {
  const [y, m, d] = parts(iso);
  const dow = new Date(Date.UTC(y, m - 1, d)).getUTCDay();
  return `${DOWS[dow]} ${MONTHS[m - 1].slice(0, 3)} ${d}`; // same shape as the backend's date ranges
}

export function formatTimestamp(ts: string | null | undefined): string {
  if (!ts) return "";
  const t = new Date(ts);
  if (Number.isNaN(t.getTime())) return ts;
  return t.toLocaleString(undefined, { month: "short", day: "numeric", hour: "numeric", minute: "2-digit" });
}

export function plural(n: number, word: string, pluralWord = word + "s"): string {
  return `${n} ${n === 1 ? word : pluralWord}`;
}

/** A run of days without weekdays: "Dec 24 – Dec 26" or "Dec 25" (same shape as the backend's rules). */
export function formatSpan(start: IsoDate, end: IsoDate): string {
  const short = (iso: IsoDate) => {
    const [, m, d] = parts(iso);
    return `${MONTHS[m - 1].slice(0, 3)} ${d}`;
  };
  return start === end ? short(start) : `${short(start)} – ${short(end)}`;
}

/** "Monday, July 5", for titles. */
export function formatLongDate(iso: IsoDate): string {
  const [y, m, d] = parts(iso);
  const dow = new Date(Date.UTC(y, m - 1, d)).getUTCDay();
  return `${DOWS_LONG[dow]}, ${MONTHS[m - 1]} ${d}`;
}
const DOWS_LONG = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];
