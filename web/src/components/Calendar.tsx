// Full-year calendar of month grids. Read-only unless `onToggle` is given.

import { memo, useMemo } from "react";
import type { CalendarDay, IsoDate } from "../types";
import { MONTHS, WEEKDAYS_SHORT, formatDate, isoDate } from "../format";

interface Props {
  year: number;
  days: CalendarDay[];
  maxOffPerDay?: number;
  selected?: ReadonlySet<IsoDate>;
  onToggle?: (date: IsoDate) => void;
  highlight?: ReadonlySet<IsoDate>;
  highlightLabel?: string;
}

const EMPTY: ReadonlySet<IsoDate> = new Set();

export const Calendar = memo(function Calendar({
  year,
  days,
  maxOffPerDay,
  selected = EMPTY,
  onToggle,
  highlight = EMPTY,
  highlightLabel = "Highlighted",
}: Props) {
  const byDate = useMemo(() => new Map(days.map((d) => [d.date, d])), [days]);
  const months = useMemo(() => buildMonths(year), [year]);
  const selectable = !!onToggle;

  const label = (iso: IsoDate, info: CalendarDay | undefined) => {
    const parts = [formatDate(iso)];
    if (info) parts.push(info.full ? "full" : `${info.count}${maxOffPerDay ? ` of ${maxOffPerDay}` : ""} off`);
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
                const isFull = !!info?.full;
                const cls = [
                  "cal-day",
                  isSel && "is-selected",
                  isFull && "is-full",
                  info && !isFull && "has-count",
                  highlight.has(iso) && "is-highlight",
                ].filter(Boolean).join(" ");
                const content = (
                  <>
                    <span className="cal-num">{i + 1}</span>
                    <span className="cal-count">{info && !info.full ? info.count : ""}</span>
                  </>
                );
                return selectable ? (
                  <button
                    key={iso}
                    type="button"
                    className={cls}
                    aria-label={label(iso, info)}
                    aria-pressed={isSel}
                    // A full day stays clickable only when already selected, so it can be removed.
                    disabled={isFull && !isSel}
                    onClick={() => onToggle(iso)}
                  >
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
