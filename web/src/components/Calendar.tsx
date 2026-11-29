// Full-year calendar of month grids. Read-only unless `onToggle` is given.
// When read-only, a day with `names` can be opened with `onDayInfo` to show who is off.

import { memo, useMemo } from "react";
import type { CalendarDay, IsoDate } from "../types";
import { MONTHS, WEEKDAYS_SHORT, formatDate, isoDate } from "../format";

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

  return (
    <div className="calendar">
      <div className="cal-legend">
        {selectable && <span><i className="sw sw-selected" />Your pick</span>}
        {highlight.size > 0 && <span><i className="sw sw-highlight" />{highlightLabel}</span>}
        <span><i className="sw sw-count" />Partly taken (count)</span>
        <span><i className="sw sw-full" />Full</span>
        {anyBlocked && <span><i className="sw sw-blocked" />Not available</span>}
      </div>
      <div className="cal-months">
        {months.map(({ month, lead, dates }) => (
          <section className="cal-month" key={month}>
            <h4 className="cal-title">{MONTHS[month]} {year}</h4>
            <div className="cal-grid">
              {WEEKDAYS_SHORT.map((wd, i) => (
                <div className="cal-wd" aria-hidden="true" key={`wd${i}`}>{wd}</div>
              ))}
              {Array.from({ length: lead }, (_, i) => <div className="cal-pad" key={`pad${i}`} />)}
              {dates.map((iso, i) => {
                const info = byDate.get(iso);
                const isSel = selected.has(iso);
                const isBlocked = !!info?.blocked;
                const isFull = !!info?.full;
                const hasNames = !!info && info.names.length > 0;
                const cls = [
                  "cal-day",
                  isSel && "is-selected",
                  isBlocked ? "is-blocked" : isFull && "is-full",
                  info && !isFull && info.count > 0 && "has-count",
                  highlight.has(iso) && "is-highlight",
                ].filter(Boolean).join(" ");
                const content = (
                  <>
                    <span className="cal-num">{i + 1}</span>
                    <span className="cal-count">{info && !info.full && info.count > 0 ? info.count : ""}</span>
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
            </div>
          </section>
        ))}
      </div>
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
