// "Who are you?" screen (prototype sign-in from GET /api/staff).

import { useCallback, useEffect, useState } from "react";
import { api, errorMessage } from "../api";
import type { Staff } from "../types";

export function Picker({ onPick }: { onPick: (s: Staff) => Promise<void> }) {
  const [staff, setStaff] = useState<Staff[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const load = useCallback(async () => {
    setError(null);
    setStaff(null);
    try {
      const list = await api.listStaff();
      setStaff([...list].sort((a, b) => a.seniority_rank - b.seniority_rank));
    } catch (err) {
      setError(errorMessage(err));
    }
  }, []);

  useEffect(() => { void load(); }, [load]);

  const pick = async (s: Staff) => {
    setBusy(true);
    try { await onPick(s); } finally { setBusy(false); }
  };

  return (
    <>
      <div className="picker-head">
        <h1 className="brand-big">Vacay</h1>
        <p className="muted">Vacation bidding, in seniority order.</p>
      </div>
      <section className="card">
        <h2>Who are you?</h2>
        <p className="muted small">Prototype sign-in: pick your name. You can switch later.</p>
        <div className="picker-list">
          {error ? (
            <>
              <p className="error-text">{error}</p>
              <button type="button" className="btn" onClick={() => void load()}>Try again</button>
            </>
          ) : staff == null ? (
            <p className="muted">Loading staff…</p>
          ) : staff.length === 0 ? (
            <p className="muted">No staff have been added yet.</p>
          ) : (
            staff.map((s) => (
              <button key={s.id} type="button" className="picker-item" disabled={busy} onClick={() => void pick(s)}>
                <span className="picker-name">{s.name}</span>
                <span className="picker-meta">
                  {s.role === "manager" ? <span className="pill pill-role">manager</span> : `#${s.seniority_rank}`}
                </span>
              </button>
            ))
          )}
        </div>
      </section>
    </>
  );
}
