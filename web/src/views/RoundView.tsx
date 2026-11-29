// Round detail: one screen for both roles.
//   - Anyone in the queue: status banner, bid calendar on their turn, approved days afterwards.
//   - Managers: edit a draft's settings, open / approve / return (with note) / skip.
//   - Everyone: the queue in seniority order and the round's rules.
// The backend decides the wording and what each person may do (see `viewer` and `manager`
// on RoundDetail); this file draws it and keeps only the in-progress day selection.
// Polls GET /api/rounds/{id} every few seconds; state only changes when the data does.

import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { api, errorMessage } from "../api";
import { Calendar } from "../components/Calendar";
import { useFlash } from "../flash";
import { Confirm, type ConfirmRequest } from "../components/Confirm";
import { Icon } from "../components/Icon";
import { Sheet } from "../components/Sheet";
import { BackButton, IconButton, Toolbar } from "../components/Toolbar";
import { formatLongDate, plural } from "../format";
import { RoundSettingsSheet } from "../components/RoundSettingsSheet";
import type { Banner, CalendarDay, IsoDate, ManagerPanel as ManagerInfo, QueueEntry, Review, Round, RoundDetail, Viewer } from "../types";

const POLL_MS = 5000;

type Act = (fn: () => Promise<unknown>, successMsg?: string) => Promise<void>;

function isRoundDetail(x: unknown): x is RoundDetail {
  return !!x && typeof x === "object" && "round" in x && "queue" in x;
}

export function RoundView({ roundId }: { roundId: number }) {
  const { showMessage, showError } = useFlash();
  const [detail, setDetail] = useState<RoundDetail | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [dayInfo, setDayInfo] = useState<CalendarDay | null>(null);
  const busyRef = useRef(false);
  const lastJson = useRef("");

  const accept = useCallback((d: RoundDetail) => {
    setLoadError(null);
    const json = JSON.stringify(d);
    if (json !== lastJson.current) {
      lastJson.current = json;
      setDetail(d);
    }
  }, []);

  const load = useCallback(async () => {
    try {
      accept(await api.getRound(roundId));
    } catch (err) {
      setLoadError(errorMessage(err));
    }
  }, [roundId, accept]);

  // Initial load + polling (paused while hidden or while an action is in flight).
  useEffect(() => {
    let alive = true;
    const tick = () => {
      if (alive && !document.hidden && !busyRef.current) void load();
    };
    void load();
    const timer = window.setInterval(tick, POLL_MS);
    document.addEventListener("visibilitychange", tick);
    return () => {
      alive = false;
      window.clearInterval(timer);
      document.removeEventListener("visibilitychange", tick);
    };
  }, [load]);

  const act: Act = useCallback(async (fn, successMsg) => {
    if (busyRef.current) return;
    busyRef.current = true;
    setBusy(true);
    try {
      const result = await fn();
      if (successMsg) showMessage(successMsg, "success");
      if (isRoundDetail(result)) accept(result);
      else await load();
    } catch (err) {
      showError(err);
    } finally {
      busyRef.current = false;
      setBusy(false);
    }
  }, [accept, load, showError, showMessage]);

  // This screen sits on a plain background, like the iOS detail view.
  useEffect(() => {
    document.body.classList.add("plain");
    return () => document.body.classList.remove("plain");
  }, []);

  const toolbar = (
    <Toolbar left={<BackButton />} right={<IconButton icon="refresh" label="Refresh" onClick={() => void load()} />} />
  );

  if (!detail) {
    return (
      <>
        {toolbar}
        {loadError ? (
          <div className="group">
            <p className="error-text">{loadError}</p>
            <button type="button" className="btn" onClick={() => void load()}>Try again</button>
          </div>
        ) : (
          <p className="muted">Loading…</p>
        )}
      </>
    );
  }

  const { round, queue, calendar, viewer, manager } = detail;
  // Exactly one calendar on screen: the bid picker, else the manager's review, else a collapsible one.
  const showsOtherCalendar = viewer.can_bid || (manager?.reviews.length ?? 0) > 0;

  return (
    <>
      {toolbar}
      <h1 className="large-title">{round.name}</h1>
      <p className="muted subtitle">
        {loadError ? "Offline, retrying…" : round.summary}
      </p>

      {viewer.banner && <BannerView banner={viewer.banner} />}

      {manager && (
        <ManagerPanel round={round} info={manager} calendar={calendar} busy={busy} act={act}
          onDayInfo={setDayInfo} reload={load} />
      )}

      {viewer.can_bid && <BidPanel round={round} viewer={viewer} calendar={calendar} busy={busy} act={act} />}

      {viewer.pending_bid_id != null && (
        <section className="group">
          <h3>Your requested days</h3>
          <DateList ranges={viewer.pending_ranges} />
          <p className="muted small">You can take this back and change your days until your manager decides.</p>
          <button type="button" className="btn" disabled={busy}
            onClick={() => {
              const id = viewer.pending_bid_id;
              if (id != null) void act(() => api.withdrawBid(id), "Bid withdrawn. Your days are still selected.");
            }}>
            Withdraw bid
          </button>
        </section>
      )}

      {!viewer.can_bid && viewer.approved_ranges.length > 0 && (
        <section className="group">
          <h3>Your approved days</h3>
          <DateList ranges={viewer.approved_ranges} />
        </section>
      )}

      <QueueSection queue={queue} />

      <section className="group">
        <h3>Rules</h3>
        <ul className="rule-list">
          {round.rules.map((r) => <li key={r}>{r}</li>)}
        </ul>
      </section>

      {!showsOtherCalendar && round.status !== "draft" && (
        <details className="group">
          <summary><strong>Unit calendar</strong></summary>
          <NamesHint calendar={calendar} />
          <Calendar
            year={round.year}
            days={calendar}
            highlight={new Set(viewer.approved_dates)}
            highlightLabel="Your days"
            onDayInfo={setDayInfo}
          />
        </details>
      )}

      <DaySheet day={dayInfo} onClose={() => setDayInfo(null)} />
    </>
  );
}

/** Shown above a read-only calendar when some of its days can be opened to see who is off. */
function NamesHint({ calendar }: { calendar: CalendarDay[] }) {
  if (!calendar.some((d) => d.names.length > 0)) return null;
  return <p className="muted small">Tap a day to see who's off.</p>;
}

function DaySheet({ day, onClose }: { day: CalendarDay | null; onClose: () => void }) {
  return (
    <Sheet title={day ? formatLongDate(day.date) : ""} open={!!day} onClose={onClose}>
      {day && (
        <>
          <h2 className="section-head">Who's off</h2>
          <ul className="list plain-list">
            {day.names.map((n) => <li key={n} className="list-item">{n}</li>)}
          </ul>
        </>
      )}
    </Sheet>
  );
}

function BannerView({ banner }: { banner: Banner }) {
  return (
    <section className={`banner tone-${banner.tone}`}>
      <Icon name={banner.kind} size={28} />
      <div>
        <h2>{banner.title}</h2>
        {banner.body && <p>{banner.body}</p>}
      </div>
    </section>
  );
}

function DateList({ ranges }: { ranges: string[] }) {
  return (
    <ul className="date-list">
      {ranges.map((r) => <li key={r}>{r}</li>)}
    </ul>
  );
}

// ---------- bidding ----------

function BidPanel({ round, viewer, calendar, busy, act }: {
  round: Round; viewer: Viewer; calendar: CalendarDay[]; busy: boolean; act: Act;
}) {
  const { showMessage } = useFlash();
  const allotment = viewer.allotment_days;
  // A new turn (or a newly returned bid) resets the picks; polling does not.
  const turnKey = `${round.id}:${viewer.prefill_dates.join(",")}`;
  const [selection, setSelection] = useState<{ key: string; dates: ReadonlySet<IsoDate> }>(() => ({
    key: turnKey,
    dates: new Set(viewer.prefill_dates),
  }));
  if (selection.key !== turnKey) {
    setSelection({ key: turnKey, dates: new Set(viewer.prefill_dates) });
  }
  const picks = selection.dates;

  const full = useMemo(() => new Set(calendar.filter((d) => d.full).map((d) => d.date)), [calendar]);

  const toggle = useCallback((iso: IsoDate) => {
    setSelection((prev) => {
      const next = new Set(prev.dates);
      if (next.has(iso)) next.delete(iso);
      else {
        if (full.has(iso)) return prev;
        if (next.size >= allotment) {
          showMessage(`You can pick up to ${plural(allotment, "day")}. Remove one first.`, "info");
          return prev;
        }
        next.add(iso);
      }
      return { ...prev, dates: next };
    });
  }, [allotment, full, showMessage]);

  const submit = () => {
    const dates = [...picks].sort();
    if (!dates.length) return;
    // No "are you sure": a submitted bid can be taken back until the manager decides.
    void act(async () => {
      const bid = await api.submitBid(round.id, dates);
      // In a round that approves automatically the bid comes back approved: nothing to take back.
      if (bid.status === "approved") {
        showMessage("Your days are approved.", "success");
        return;
      }
      showMessage(`Sent ${plural(dates.length, "day")} to your manager.`, "success", {
        label: "Undo",
        run: () => void act(() => api.withdrawBid(bid.id), "Bid withdrawn. Your days are still selected."),
      });
    });
  };

  const n = picks.size;
  return (
    <>
      <section className="group">
        <h3>Pick your days</h3>
        {/* Keyed by the turn, so a returned bid opens on the month of its first picked day. */}
        <Calendar
          key={turnKey}
          year={round.year}
          days={calendar}
          selected={picks}
          onToggle={toggle}
        />
      </section>
      {/* Pinned to the bottom while bidding, so Submit is always reachable. */}
      <div className="submit-bar">
        <div className="submit-bar-inner">
          <span className={`counter${n >= allotment ? " is-full" : ""}`}>{n} of {allotment} days</span>
          <button type="button" className="btn" disabled={!n || busy}
            onClick={() => setSelection((prev) => ({ ...prev, dates: new Set() }))}>Clear</button>
          <button type="button" className="btn btn-primary" disabled={busy || n === 0} onClick={submit}>Submit</button>
        </div>
      </div>
    </>
  );
}

// ---------- manager ----------

function ManagerPanel({ round, info, calendar, busy, act, onDayInfo, reload }: {
  round: Round; info: ManagerInfo; calendar: CalendarDay[]; busy: boolean; act: Act;
  onDayInfo: (day: CalendarDay) => void; reload: () => Promise<void>;
}) {
  const [returning, setReturning] = useState<Review | null>(null);
  const [confirming, setConfirming] = useState<ConfirmRequest | null>(null);
  const [editing, setEditing] = useState(false);
  const { reviews, skip_staff_name: skipName } = info;
  const isDraft = round.status === "draft";
  const requested = useMemo(() => new Set(reviews.flatMap((r) => r.dates)), [reviews]);

  return (
    <>
    <section className="group">
      <h3>Manager</h3>
      {info.message && <p className="muted">{info.message}</p>}

      {(info.can_open || isDraft) && (
        <div className="row">
          {info.can_open && (
            <button type="button" className="btn btn-primary" disabled={busy}
              onClick={() => setConfirming({
                title: "Open this round for bidding?",
                message: "The most senior person will be up first. An open round can't be moved back to draft.",
                confirmLabel: "Open round",
                run: () => void act(() => api.openRound(round.id), "Round opened."),
              })}>
              Open round
            </button>
          )}
          {isDraft && (
            <button type="button" className="btn" disabled={busy} onClick={() => setEditing(true)}>Edit settings</button>
          )}
        </div>
      )}

      {/* Every bid waiting on the manager: the one holding up the queue first, then late ones. */}
      {reviews.map((review) => (
        <div key={review.bid_id} className="review">
          <p className="review-title">{review.title}</p>
          <DateList ranges={review.date_ranges} />
          <div className="row">
            <button type="button" className="btn btn-success" disabled={busy}
              onClick={() => void act(() => api.approveBid(review.bid_id), `Approved ${review.staff_name}'s days.`)}>
              Approve
            </button>
            <button type="button" className="btn" disabled={busy} onClick={() => setReturning(review)}>Return…</button>
          </div>
        </div>
      ))}

      {reviews.length > 0 && (
        // Folded away by default so the queue stays in reach.
        // One calendar for all waiting bids: every requested day is outlined.
        <details>
          <summary><strong>Show on the calendar</strong></summary>
          <NamesHint calendar={calendar} />
          <Calendar
            year={round.year}
            days={calendar}
            highlight={requested}
            highlightLabel="Requested"
            onDayInfo={onDayInfo}
          />
        </details>
      )}

      {skipName && (
        <button type="button" className="btn btn-danger" disabled={busy}
          onClick={() => setConfirming({
            title: `Skip ${skipName}?`,
            message: "The next person in seniority order will be up. They can still bid later on the days that are left.",
            confirmLabel: "Skip",
            destructive: true,
            run: () => void act(() => api.skipCurrent(round.id), `Skipped ${skipName}.`),
          })}>
          Skip {skipName}
        </button>
      )}

    </section>
      <Confirm request={confirming} onClose={() => setConfirming(null)} />
      <ReturnSheet review={returning} busy={busy} onClose={() => setReturning(null)}
        onReturn={(r, note) => act(async () => {
          const d = await api.returnBid(r.bid_id, note);
          setReturning(null);
          return d;
        }, `Returned to ${r.staff_name}.`)} />
      {isDraft && (
        <RoundSettingsSheet open={editing} round={round} onClose={() => setEditing(false)} onSaved={() => void reload()} />
      )}
    </>
  );
}

function ReturnSheet({ review, busy, onClose, onReturn }: {
  review: Review | null; busy: boolean; onClose: () => void; onReturn: (r: Review, note: string) => Promise<void>;
}) {
  const [note, setNote] = useState("");
  const text = note.trim();
  return (
    <Sheet title="Return bid" open={!!review} onClose={() => { setNote(""); onClose(); }}
      confirmLabel="Return" confirmDisabled={busy || !text}
      onConfirm={async () => { if (review && text) { await onReturn(review, text); setNote(""); } }}>
      {review && (
        <>
          <h2 className="section-head">Return {review.staff_name}'s bid</h2>
          <div className="list list-padded"><DateList ranges={review.date_ranges} /></div>
          <h2 className="section-head">Note</h2>
          <div className="list">
            <textarea rows={3} autoFocus placeholder="e.g. Christmas week is already full" aria-label="Note"
              value={note} onChange={(e) => setNote(e.target.value)} />
          </div>
        </>
      )}
    </Sheet>
  );
}

// ---------- queue ----------

function QueueSection({ queue }: { queue: QueueEntry[] }) {
  return (
    <section className="queue">
      <h2>Queue</h2>
      {queue.length === 0 ? (
        <p className="muted">No one in the queue.</p>
      ) : (
        <ol className="plain-list">
          {queue.map((e, i) => (
            <li key={e.staff.id} className={`queue-row${e.is_you ? " is-you" : ""}`}>
              <span className="rank">{i + 1}.</span>
              <div className="item-main">
                <span className="queue-name">{e.staff.name}{e.is_you && " (you)"}</span>
                <span className="muted small">{e.detail}</span>
              </div>
              <span className={`pill pill-state-${e.state}`}>{e.state_label}</span>
            </li>
          ))}
        </ol>
      )}
    </section>
  );
}
