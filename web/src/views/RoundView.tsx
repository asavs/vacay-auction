// Round detail: one screen for both roles.
//   - Anyone in the queue: status banner, bid calendar on their turn, approved days afterwards.
//   - Managers: open / approve / return (with note) / skip.
//   - Everyone: the queue in seniority order.
// Polls GET /api/rounds/{id} every few seconds; state only changes when the data does.

import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { api, errorMessage } from "../api";
import { Calendar } from "../components/Calendar";
import { useFlash } from "../flash";
import { formatDateRanges, formatTimestamp, plural } from "../format";
import type { CalendarDay, IsoDate, QueueEntry, QueueState, Round, RoundDetail, Staff } from "../types";
import { STATUS_LABEL } from "./RoundList";

const POLL_MS = 5000;

const STATE_LABEL: Record<QueueState, string> = {
  waiting: "Waiting",
  current: "Up now",
  pending_approval: "Awaiting approval",
  returned: "Returned",
  approved: "Approved",
  skipped: "Skipped",
};

// States that still need a turn (for "n people ahead of you").
const UNFINISHED: ReadonlySet<QueueState> = new Set<QueueState>(["waiting", "current", "pending_approval", "returned"]);

type Act = (fn: () => Promise<unknown>, successMsg?: string) => Promise<void>;

function isRoundDetail(x: unknown): x is RoundDetail {
  return !!x && typeof x === "object" && "round" in x && "queue" in x;
}

export function RoundView({ me, roundId }: { me: Staff; roundId: number }) {
  const { showMessage, showError } = useFlash();
  const [detail, setDetail] = useState<RoundDetail | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [updatedAt, setUpdatedAt] = useState<Date | null>(null);
  const [busy, setBusy] = useState(false);
  const busyRef = useRef(false);
  const lastJson = useRef("");

  const accept = useCallback((d: RoundDetail) => {
    setUpdatedAt(new Date());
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

  const header = (round?: Round) => (
    <>
      <a href="#/" className="back-link">← All rounds</a>
      {round && (
        <div className="page-head">
          <div>
            <h1>{round.name}</h1>
            <p className="muted small">
              <span className={`pill pill-${round.status}`}>{STATUS_LABEL[round.status] ?? round.status}</span>
              {` ${round.year} · up to ${round.max_off_per_day} off per day`}
            </p>
          </div>
          <div className="refresh">
            <button type="button" className="btn btn-small" onClick={() => void load()}>Refresh</button>
            <span className="muted small stamp">
              {loadError
                ? "Offline, retrying…"
                : updatedAt && `Updated ${updatedAt.toLocaleTimeString([], { hour: "numeric", minute: "2-digit", second: "2-digit" })}`}
            </span>
          </div>
        </div>
      )}
    </>
  );

  if (!detail) {
    return (
      <>
        {header()}
        {loadError ? (
          <div className="card">
            <p className="error-text">{loadError}</p>
            <button type="button" className="btn" onClick={() => void load()}>Try again</button>
          </div>
        ) : (
          <p className="muted">Loading…</p>
        )}
      </>
    );
  }

  const { round, queue, calendar } = detail;
  const isManager = me.role === "manager";
  const myIndex = queue.findIndex((e) => e.staff.id === me.id);
  const mine = myIndex >= 0 ? queue[myIndex] : null;
  const myTurn = !!mine && canBid(round, mine, me.id);
  const pending = queue.find((e) => e.state === "pending_approval" && e.bid) ?? null;
  // Exactly one calendar on screen: the bid picker, else the manager's pending-bid view, else a collapsible one.
  const managerShowsCalendar = isManager && round.status === "open" && !!pending;
  const myApproved = mine?.bid?.status === "approved" ? mine.bid.dates : [];

  return (
    <>
      {header(round)}

      {mine && <MyBanner round={round} queue={queue} myIndex={myIndex} />}

      {mine && myTurn && <BidPanel round={round} entry={mine} calendar={calendar} busy={busy} act={act} />}

      {mine && !myTurn && myApproved.length > 0 && (
        <section className="card">
          <h2>Your approved days</h2>
          <DateList dates={myApproved} />
        </section>
      )}

      {isManager && <ManagerPanel round={round} queue={queue} calendar={calendar} pending={pending} busy={busy} act={act} />}

      <QueueCard queue={queue} me={me} />

      {!myTurn && !managerShowsCalendar && round.status !== "draft" && (
        <details className="card">
          <summary><strong>Unit calendar</strong><span className="muted small"> – who's off when</span></summary>
          <Calendar
            year={round.year}
            days={calendar}
            maxOffPerDay={round.max_off_per_day}
            highlight={new Set(myApproved)}
            highlightLabel="Your days"
          />
        </details>
      )}
    </>
  );
}

function canBid(round: Round, entry: QueueEntry, meId: number): boolean {
  return (
    round.status === "open" &&
    (entry.state === "current" || entry.state === "returned") &&
    (round.current_staff_id == null || round.current_staff_id === meId)
  );
}

function DateList({ dates }: { dates: IsoDate[] }) {
  return (
    <ul className="date-list">
      {formatDateRanges(dates).map((r) => <li key={r}>{r}</li>)}
    </ul>
  );
}

// ---------- staff pieces ----------

function MyBanner({ round, queue, myIndex }: { round: Round; queue: QueueEntry[]; myIndex: number }) {
  const entry = queue[myIndex];
  const banner = (kind: string, title: string, body?: string | null) => (
    <section className={`banner banner-${kind}`}>
      <h2>{title}</h2>
      {body && <p>{body}</p>}
    </section>
  );

  if (round.status === "draft") return banner("neutral", "Not open yet", "Your manager hasn't opened this round.");

  const bid = entry.bid;
  switch (entry.state) {
    case "current":
      return banner("up", "You're up", `Pick up to ${plural(entry.staff.allotment_days, "day")} below, then submit.`);
    case "returned":
      return banner("returned", `Returned${bid?.note ? `: ${bid.note}` : ""}`,
        "Your manager sent your bid back. Adjust your days and submit again.");
    case "pending_approval":
      return banner("pending", "Waiting on manager",
        bid ? `You asked for ${plural(bid.dates.length, "day")}${bid.submitted_at ? `, submitted ${formatTimestamp(bid.submitted_at)}` : ""}.` : null);
    case "approved":
      return banner("approved", "Approved", bid ? `${plural(bid.dates.length, "day")} locked in.` : null);
    case "skipped":
      return banner("skipped", "You were skipped", "Your turn passed. Talk to your manager if you still need to bid.");
    case "waiting": {
      if (round.status === "closed") return banner("neutral", "Round closed");
      const ahead = queue.slice(0, myIndex).filter((e) => UNFINISHED.has(e.state)).length;
      const who = queue.find((e) => e.staff.id === round.current_staff_id);
      return banner("waiting",
        ahead === 1 ? "1 person ahead of you" : `${ahead} people ahead of you`,
        who ? `${who.staff.name} is up now.` : "You'll be up soon.");
    }
  }
}

function BidPanel({ round, entry, calendar, busy, act }: {
  round: Round; entry: QueueEntry; calendar: CalendarDay[]; busy: boolean; act: Act;
}) {
  const { showMessage } = useFlash();
  const allotment = entry.staff.allotment_days;
  // A new turn (or a newly returned bid) resets the picks; polling does not.
  const turnKey = `${round.id}:${entry.state}:${entry.bid?.id ?? "none"}`;
  const [selection, setSelection] = useState<{ key: string; dates: ReadonlySet<IsoDate> }>(() => ({
    key: turnKey,
    dates: initialPicks(entry, calendar, allotment),
  }));
  if (selection.key !== turnKey) {
    setSelection({ key: turnKey, dates: initialPicks(entry, calendar, allotment) });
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
    if (!window.confirm(`Submit ${plural(dates.length, "day")} for approval?`)) return;
    void act(() => api.submitBid(round.id, dates), "Bid submitted. Your manager has been asked to approve it.");
  };

  const n = picks.size;
  return (
    <section className="card bid-panel">
      <div className="sticky-bar">
        <div className="sticky-main">
          <span className={`counter${n >= allotment ? " is-full" : ""}`}>{n} of {allotment} days used</span>
          <p className="muted small picked">
            {n ? formatDateRanges([...picks]).join(", ") : "Tap days on the calendar to pick them."}
          </p>
        </div>
        <div className="row">
          <button type="button" className="btn btn-small" disabled={!n}
            onClick={() => setSelection((prev) => ({ ...prev, dates: new Set() }))}>Clear</button>
          <button type="button" className="btn btn-primary" disabled={busy || n === 0} onClick={submit}>Submit bid</button>
        </div>
      </div>
      <Calendar
        year={round.year}
        days={calendar}
        maxOffPerDay={round.max_off_per_day}
        selected={picks}
        onToggle={toggle}
      />
    </section>
  );
}

// Returned bid: start from the previous picks, minus days that have since filled up.
function initialPicks(entry: QueueEntry, calendar: CalendarDay[], allotment: number): Set<IsoDate> {
  const picks = new Set<IsoDate>();
  if (entry.state === "returned" && entry.bid) {
    const full = new Set(calendar.filter((d) => d.full).map((d) => d.date));
    for (const d of entry.bid.dates) if (!full.has(d) && picks.size < allotment) picks.add(d);
  }
  return picks;
}

// ---------- manager ----------

function ManagerPanel({ round, queue, calendar, pending, busy, act }: {
  round: Round; queue: QueueEntry[]; calendar: CalendarDay[]; pending: QueueEntry | null; busy: boolean; act: Act;
}) {
  const { showMessage } = useFlash();
  const [note, setNote] = useState("");
  const noteRef = useRef<HTMLTextAreaElement>(null);
  const current = queue.find((e) => e.staff.id === round.current_staff_id);

  let body;
  if (round.status === "draft") {
    body = (
      <>
        <p className="muted">
          {plural(queue.length, "person", "people")} in the queue. Opening the round puts the most senior person up first.
        </p>
        <button type="button" className="btn btn-primary" disabled={busy || queue.length === 0}
          onClick={() => { if (window.confirm("Open this round for bidding?")) void act(() => api.openRound(round.id), "Round opened."); }}>
          Open round
        </button>
      </>
    );
  } else if (round.status === "closed") {
    body = <p className="muted">This round is closed.</p>;
  } else if (pending?.bid) {
    const bid = pending.bid;
    const name = pending.staff.name;
    const doReturn = () => {
      const text = note.trim();
      if (!text) {
        showMessage("Add a note so they know what to change.", "info");
        noteRef.current?.focus();
        return;
      }
      void act(async () => {
        const r = await api.returnBid(bid.id, text);
        setNote("");
        return r;
      }, `Returned to ${name}.`);
    };
    body = (
      <>
        <div className="pending-head">
          <h3>{name} asked for {plural(bid.dates.length, "day")}</h3>
          {bid.submitted_at && <span className="muted small">Submitted {formatTimestamp(bid.submitted_at)}</span>}
        </div>
        <DateList dates={bid.dates} />
        <div className="row">
          <button type="button" className="btn btn-primary" disabled={busy}
            onClick={() => void act(() => api.approveBid(bid.id), `Approved ${name}'s days.`)}>
            Approve
          </button>
        </div>
        <div className="return-box">
          <textarea ref={noteRef} rows={2} placeholder="Reason (shown to them)" aria-label="Return note"
            value={note} onChange={(e) => setNote(e.target.value)} />
          <button type="button" className="btn btn-danger" disabled={busy} onClick={doReturn}>Return with note</button>
        </div>
        <Calendar
          year={round.year}
          days={calendar}
          maxOffPerDay={round.max_off_per_day}
          highlight={new Set(bid.dates)}
          highlightLabel="Requested"
        />
      </>
    );
  } else if (current && (current.state === "current" || current.state === "returned")) {
    body = (
      <>
        <p>
          <strong>{current.staff.name}</strong>
          {current.state === "returned" ? " is revising a returned bid." : " is up and hasn't submitted yet."}
        </p>
        <button type="button" className="btn" disabled={busy}
          onClick={() => {
            if (window.confirm(`Skip ${current.staff.name}? The next person will be up.`)) {
              void act(() => api.skipCurrent(round.id), `Skipped ${current.staff.name}.`);
            }
          }}>
          Skip {current.staff.name}
        </button>
      </>
    );
  } else {
    const left = queue.filter((e) => UNFINISHED.has(e.state)).length;
    body = <p className="muted">{left ? "Nothing waiting on you right now." : "Everyone has had their turn."}</p>;
  }

  return (
    <section className="card manager-panel">
      <h2>Manager</h2>
      {body}
    </section>
  );
}

// ---------- queue ----------

function QueueCard({ queue, me }: { queue: QueueEntry[]; me: Staff }) {
  const isManager = me.role === "manager";
  return (
    <section className="card">
      <h2>Queue</h2>
      {queue.length === 0 ? (
        <p className="muted">Nobody in the queue yet.</p>
      ) : (
        <ol className="plain-list queue">
          {queue.map((e) => {
            const you = e.staff.id === me.id;
            let detail: string | null = null;
            if (e.bid && (e.state === "approved" || e.state === "pending_approval")) {
              detail = isManager || you ? formatDateRanges(e.bid.dates).join(", ") : plural(e.bid.dates.length, "day");
            } else if (e.state === "returned" && e.bid?.note && (isManager || you)) {
              detail = `Note: ${e.bid.note}`;
            }
            return (
              <li key={e.staff.id} className={`list-row state-${e.state}${you ? " is-you" : ""}`}>
                <span className="rank">{e.staff.seniority_rank}</span>
                <div className="list-main">
                  <strong>{e.staff.name}{you && <span className="you"> (you)</span>}</strong>
                  <span className="muted small">{detail ?? `${plural(e.staff.allotment_days, "day")} allotted`}</span>
                </div>
                <span className={`pill pill-state-${e.state}`}>{STATE_LABEL[e.state] ?? e.state}</span>
              </li>
            );
          })}
        </ol>
      )}
    </section>
  );
}
