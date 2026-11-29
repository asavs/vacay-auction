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
  return `${DOWS[dow]} ${d} ${MONTHS[m - 1].slice(0, 3)}`;
}

function nextDay(iso: IsoDate): IsoDate {
  const [y, m, d] = parts(iso);
  const t = new Date(Date.UTC(y, m - 1, d + 1));
  return isoDate(t.getUTCFullYear(), t.getUTCMonth(), t.getUTCDate());
}

/** Group dates into readable ranges: ["Mon 3 Jun – Fri 7 Jun", "Tue 2 Jul"]. */
export function formatDateRanges(dates: IsoDate[]): string[] {
  const sorted = [...dates].sort();
  const out: string[] = [];
  let start: IsoDate | null = null;
  let prev: IsoDate | null = null;
  const flush = () => {
    if (start && prev) out.push(start === prev ? formatDate(start) : `${formatDate(start)} – ${formatDate(prev)}`);
  };
  for (const d of sorted) {
    if (prev && nextDay(prev) === d) {
      prev = d;
      continue;
    }
    flush();
    start = prev = d;
  }
  flush();
  return out;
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
