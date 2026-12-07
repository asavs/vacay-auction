// The round's year, one month at a time (a page of two or three months when there is room).
// Swipe sideways between months, or use the header: previous / month menu / next.
// Read-only unless `onToggle` is given. When read-only, a day with `names` can be opened
// with `onDayInfo` to show who is off.
//
// The months sit side by side in a scroll-snapping strip, so a swipe pages natively.
// The header and the strip stay in sync both ways; months off the page are inert, so
// only the visible days are in the tab order.

import { memo, useCallback, useLayoutEffect, useMemo, useRef, useState, type CSSProperties } from "react";
import type { CalendarDay, IsoDate } from "../types";
import { MONTHS, WEEKDAYS_SHORT, formatDate, isoDate, plural } from "../format";
import { Icon } from "./Icon";

interface Props {
  year: number;
  days: CalendarDay[];
  selected?: ReadonlySet<IsoDate>;
  onToggle?: (date: IsoDate) => void;
  highlight?: ReadonlySet<IsoDate>;
  highlightLabel?: string;
  /** Read-only calendars only: called when a day that lists names is clicked. */
  onDayInfo?: (day: CalendarDay) => void;
}

const EMPTY: ReadonlySet<IsoDate> = new Set();
/** Keep the bidding grid steady while the user picks dates. */
const CELLS = 42;
/** A programmatic scroll owns the strip for at most this long (it can be interrupted). */
const PROGRAMMATIC_MS = 1200;

/** Months per page for a given strip width: one on a phone, two or three when there is room. */
function monthsPerPage(width: number): number {
  if (width < 560) return 1;
  if (width < 800) return 2;
  return 3;
}

const reducedMotion = () => window.matchMedia?.("(prefers-reduced-motion: reduce)").matches ?? false;

export const Calendar = memo(function Calendar({
  year,
  days,
  selected = EMPTY,
  onToggle,
  highlight = EMPTY,
  highlightLabel = "Highlighted",
  onDayInfo,
}: Props) {
  const byDate = useMemo(() => new Map(days.map((d) => [d.date, d])), [days]);
  const months = useMemo(() => buildMonths(year), [year]);
  const selectable = !!onToggle;
  const anyBlocked = useMemo(() => days.some((d) => d.blocked), [days]);
  // The picker counts your picks per month; read-only calendars count the marked days.
  const marked = selectable ? selected : highlight;
  const perMonth = useMemo(() => countByMonth(marked, year), [marked, year]);

  // The first month shown: the earliest picked (or marked) day's month, else January.
  const [month, setMonth] = useState(() => {
    const first = [...marked].filter((d) => d.startsWith(`${year}-`)).sort()[0];
    return first ? Number(first.slice(5, 7)) - 1 : 0;
  });
  const [perPage, setPerPage] = useState(1);
  const [width, setWidth] = useState(0);

  const stripRef = useRef<HTMLDivElement>(null);
  const monthRef = useRef(month);
  monthRef.current = month;
  const perPageRef = useRef(perPage);
  perPageRef.current = perPage;
  // While the strip scrolls to where the header sent it, its scroll events don't move the header.
  const programmatic = useRef<{ left: number; until: number } | null>(null);

  const page = Math.floor(month / perPage);
  const lastPage = 12 / perPage - 1;

  const scrollToMonth = useCallback((m: number, smooth: boolean) => {
    const strip = stripRef.current;
    if (!strip) return;
    const n = perPageRef.current;
    const els = strip.children;
    const first = els[0] as HTMLElement | undefined;
    const target = els[Math.floor(m / n) * n] as HTMLElement | undefined;
    if (!first || !target) return;
    const left = target.offsetLeft - first.offsetLeft;
    if (Math.abs(strip.scrollLeft - left) < 1) {
      programmatic.current = null;
      return;
    }
    programmatic.current = { left, until: performance.now() + PROGRAMMATIC_MS };
    strip.scrollTo({ left, behavior: smooth && !reducedMotion() ? "smooth" : "auto" });
  }, []);

  // Measure the strip: how many months fit, and keep the current month in view on resize
  // (and when a folded-away calendar is opened, since it has no width until then).
  useLayoutEffect(() => {
    const strip = stripRef.current;
    if (!strip) return;
    const measure = () => {
      const cs = getComputedStyle(strip);
      const w = strip.clientWidth - parseFloat(cs.paddingLeft) - parseFloat(cs.paddingRight);
      setWidth(w > 0 ? Math.round(w) : 0);
      if (w > 0) setPerPage(monthsPerPage(w));
    };
    measure();
    const ro = new ResizeObserver(measure);
    ro.observe(strip);
    return () => ro.disconnect();
  }, []);

  useLayoutEffect(() => {
    if (width > 0) scrollToMonth(monthRef.current, false);
  }, [width, perPage, scrollToMonth]);

  const onScroll = () => {
    const strip = stripRef.current;
    if (!strip) return;
    const p = programmatic.current;
    if (p) {
      if (Math.abs(strip.scrollLeft - p.left) <= 1 || performance.now() > p.until) programmatic.current = null;
      return;
    }
    const n = perPageRef.current;
    const els = strip.children;
    if (els.length <= n) return;
    const step = (els[n] as HTMLElement).offsetLeft - (els[0] as HTMLElement).offsetLeft;
    if (step <= 0) return;
    const at = Math.min(Math.max(Math.round(strip.scrollLeft / step), 0), 12 / n - 1);
    if (at !== Math.floor(monthRef.current / n)) setMonth(at * n);
  };
  // A swipe, wheel or drag takes over from a header-driven scroll.
  const userScroll = () => { programmatic.current = null; };

  const goTo = (m: number) => {
    setMonth(m);
    scrollToMonth(m, true);
  };
  const stepPage = (delta: number) => {
    const next = page + delta;
    if (next < 0 || next > lastPage) return;
    goTo(next * perPage);
  };

  const label = (iso: IsoDate, info: CalendarDay | undefined) => {
    const parts = [formatDate(iso)];
    if (info?.blocked) parts.push("not available");
    else if (info?.full) parts.push("full");
    else if (info && info.count > 0) parts.push(`${info.count} of ${info.limit} off`);
    if (info && info.names.length > 0) parts.push(info.names.join(", "));
    if (highlight.has(iso)) parts.push(highlightLabel.toLowerCase());
    if (selected.has(iso)) parts.push("selected");
    return parts.join(", ");
  };

  const pageStart = page * perPage;
  const pageEnd = pageStart + perPage - 1;
  const title = perPage === 1
    ? `${MONTHS[pageStart]} ${year}`
    : `${MONTHS[pageStart]} – ${MONTHS[pageEnd]} ${year}`;
  const unit = perPage === 1 ? "month" : "months";
  const note = (m: number) => {
    const n = perMonth[m];
    if (!n) return MONTHS[m];
    return selectable ? `${MONTHS[m]}, ${n} picked` : `${MONTHS[m]}, ${plural(n, "day")}`;
  };

  const legend = (
    <div className="cal-legend">
      {selectable && <span><i className="sw sw-selected" />Selected</span>}
      {highlight.size > 0 && <span><i className="sw sw-highlight" />{highlightLabel}</span>}
      <span><i className="sw sw-count" />Partly booked</span>
      <span><i className="sw sw-full" />Full</span>
      {anyBlocked && <span><i className="sw sw-blocked" />Not available</span>}
    </div>
  );

  return (
    <div className={selectable ? "calendar" : "calendar calendar-readonly"} data-per-page={perPage} style={{ "--per-page": perPage } as CSSProperties}>
      {selectable && legend}

      <div className="cal-nav">
        {/* aria-disabled rather than disabled, so keyboard focus is not dropped at January or December. */}
        <button type="button" className="cal-step" aria-label={`Previous ${unit}`}
          aria-disabled={page === 0} onClick={() => stepPage(-1)}>
          <Icon name="chevron-left" size={20} />
        </button>
        {/* Chrome rings a <select> even when it was tapped; keep the ring for keyboard focus only. */}
        <label className="cal-menu" onPointerDown={(e) => { e.currentTarget.dataset.pointer = ""; }}>
          <span className="cal-menu-text" aria-hidden="true">{title}</span>
          <Icon name="chevrons-updown" size={15} />
          <select aria-label="Month" value={month} onChange={(e) => goTo(Number(e.target.value))}
            onBlur={(e) => { delete e.currentTarget.parentElement?.dataset.pointer; }}>
            {MONTHS.map((_, m) => <option key={m} value={m}>{note(m)}</option>)}
          </select>
        </label>
        <button type="button" className="cal-step" aria-label={`Next ${unit}`}
          aria-disabled={page === lastPage} onClick={() => stepPage(1)}>
          <Icon name="chevron" size={20} />
        </button>
      </div>

      <div className="cal-strip" ref={stripRef} onScroll={onScroll}
        onPointerDown={userScroll} onWheel={userScroll} onTouchStart={userScroll}>
        {months.map(({ month: m, lead, dates }) => {
          const onPage = m >= pageStart && m <= pageEnd;
          return (
            <section className={`cal-month${m % perPage === 0 ? " is-page-start" : ""}`} key={m}
              aria-label={`${MONTHS[m]} ${year}`} inert={!onPage}>
              {perPage > 1 && <h4 className="cal-title" aria-hidden="true">{MONTHS[m]}</h4>}
              <div className="cal-grid">
                {WEEKDAYS_SHORT.map((wd, i) => (
                  <div className="cal-wd" aria-hidden="true" key={`wd${i}`}>{wd}</div>
                ))}
                {Array.from({ length: lead }, (_, i) => <div className="cal-pad" key={`pad${i}`} />)}
                {dates.map((iso, i) => {
                  const info = byDate.get(iso);
                  const isSel = selected.has(iso);
                  const isHighlighted = highlight.has(iso);
                  const showCount = info && !info.full && info.count > 0 && !isSel && !isHighlighted;
                  const isBlocked = !!info?.blocked;
                  const isFull = !!info?.full;
                  const hasNames = !!info && info.names.length > 0;
                  const cls = [
                    "cal-day",
                    isSel && "is-selected",
                    isBlocked ? "is-blocked" : isFull && "is-full",
                    showCount && "has-count",
                    isHighlighted && "is-highlight",
                  ].filter(Boolean).join(" ");
                  const content = (
                    <>
                      <span className="cal-num">{i + 1}</span>
                      {showCount && <span className="cal-count">{info.count}</span>}
                    </>
                  );
                  return selectable ? (
                    <button
                      key={iso}
                      type="button"
                      className={cls}
                      aria-label={label(iso, info)}
                      aria-pressed={isSel}
                      // A full or blocked day stays clickable only when already selected, so it can be removed.
                      disabled={isFull && !isSel}
                      onClick={() => onToggle(iso)}
                    >
                      {content}
                    </button>
                  ) : onDayInfo && hasNames && info ? (
                    <button key={iso} type="button" className={`${cls} has-names`} aria-label={label(iso, info)}
                      aria-haspopup="dialog" onClick={() => onDayInfo(info)}>
                      {content}
                    </button>
                  ) : (
                    <div key={iso} className={cls} title={label(iso, info)} aria-label={label(iso, info)}>
                      {content}
                    </div>
                  );
                })}
                {selectable && Array.from({ length: CELLS - lead - dates.length }, (_, i) => (
                  <div className="cal-pad" key={`end${i}`} />
                ))}
              </div>
            </section>
          );
        })}
      </div>
      {!selectable && legend}
    </div>
  );
});

function buildMonths(year: number) {
  return Array.from({ length: 12 }, (_, month) => {
    const lead = new Date(Date.UTC(year, month, 1)).getUTCDay();
    const count = new Date(Date.UTC(year, month + 1, 0)).getUTCDate();
    const dates = Array.from({ length: count }, (_, i) => isoDate(year, month, i + 1));
    return { month, lead, dates };
  });
}

function countByMonth(dates: ReadonlySet<IsoDate>, year: number): number[] {
  const counts = new Array<number>(12).fill(0);
  for (const d of dates) {
    if (d.startsWith(`${year}-`)) counts[Number(d.slice(5, 7)) - 1] += 1;
  }
  return counts;
}
