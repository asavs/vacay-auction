// Round list. Managers also get the create-round form.

import { useCallback, useEffect, useState, type FormEvent } from "react";
import { api, errorMessage } from "../api";
import { Field } from "../components/Field";
import { useFlash } from "../flash";
import { navigate } from "../nav";
import type { Round, RoundStatus, Staff } from "../types";

export const STATUS_LABEL: Record<RoundStatus, string> = { draft: "Draft", open: "Open", closed: "Closed" };
const AUTO_NAV_KEY = "vacay.autoNav";

export function RoundList({ me }: { me: Staff }) {
  const isManager = me.role === "manager";
  const [rounds, setRounds] = useState<Round[] | null>(null);
  const [error, setError] = useState<string | null>(null);

  const load = useCallback(async () => {
    try {
      const all = await api.listRounds();
      // Staff don't need to see drafts that haven't been opened.
      const visible = (isManager ? all : all.filter((r) => r.status !== "draft"))
        .sort((a, b) => b.year - a.year || b.id - a.id);
      setError(null);

      // On a phone, staff usually have exactly one live round: take them straight there (once per tab session).
      const open = visible.filter((r) => r.status === "open");
      if (!isManager && open.length === 1 && !sessionFlag(AUTO_NAV_KEY)) {
        setSessionFlag(AUTO_NAV_KEY);
        navigate(`#/rounds/${open[0].id}`);
        return;
      }
      setRounds(visible);
    } catch (err) {
      setError(errorMessage(err));
    }
  }, [isManager]);

  useEffect(() => { void load(); }, [load]);

  return (
    <>
      <div className="page-head">
        <h1>Bidding rounds</h1>
        <button type="button" className="btn btn-small" onClick={() => void load()}>Refresh</button>
      </div>
      <div className="stack">
        {error ? (
          <div className="card"><p className="error-text">{error}</p></div>
        ) : rounds == null ? (
          <p className="muted">Loading rounds…</p>
        ) : rounds.length === 0 ? (
          <div className="card muted">{isManager ? "No rounds yet. Create one below." : "No bidding rounds are open yet."}</div>
        ) : (
          rounds.map((r) => (
            <a key={r.id} href={`#/rounds/${r.id}`} className="card card-link">
              <div className="card-link-main">
                <strong>{r.name}</strong>
                <span className="muted small">{r.year} · up to {r.max_off_per_day} off per day</span>
              </div>
              <span className={`pill pill-${r.status}`}>{STATUS_LABEL[r.status] ?? r.status}</span>
            </a>
          ))
        )}
      </div>
      {isManager && <CreateRoundForm />}
    </>
  );
}

function CreateRoundForm() {
  const { showMessage, showError } = useFlash();
  const nextYear = new Date().getFullYear() + 1;
  const [name, setName] = useState("");
  const [year, setYear] = useState(String(nextYear));
  const [maxOff, setMaxOff] = useState("2");
  const [busy, setBusy] = useState(false);

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    setBusy(true);
    try {
      const round = await api.createRound({
        name: name.trim(),
        year: parseInt(year, 10),
        max_off_per_day: parseInt(maxOff, 10),
      });
      showMessage(`Created "${round.name}".`, "success");
      navigate(`#/rounds/${round.id}`);
    } catch (err) {
      showError(err);
    } finally {
      setBusy(false);
    }
  };

  return (
    <form className="card form" onSubmit={submit}>
      <h2>New round</h2>
      <Field label="Name">
        <input required autoComplete="off" placeholder={`${nextYear} vacation bid`} value={name} onChange={(e) => setName(e.target.value)} />
      </Field>
      <div className="form-row">
        <Field label="Year">
          <input type="number" required min={2000} max={2100} inputMode="numeric" value={year} onChange={(e) => setYear(e.target.value)} />
        </Field>
        <Field label="Max off per day">
          <input type="number" required min={1} inputMode="numeric" value={maxOff} onChange={(e) => setMaxOff(e.target.value)} />
        </Field>
      </div>
      <button type="submit" className="btn btn-primary" disabled={busy}>Create round</button>
    </form>
  );
}

function sessionFlag(key: string): boolean {
  try { return sessionStorage.getItem(key) === "1"; } catch { return false; }
}
function setSessionFlag(key: string): void {
  try { sessionStorage.setItem(key, "1"); } catch { /* ignore */ }
}
