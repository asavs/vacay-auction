// "Who are you?" screen (prototype sign-in from GET /api/staff).

import { useCallback, useEffect, useState } from "react";
import { api, errorMessage } from "../api";
import { Icon } from "../components/Icon";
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
      <h1 className="large-title picker-title">Vacay</h1>
      <p className="muted subtitle">Vacation bidding, in seniority order.</p>
      <h2 className="section-head">Who are you?</h2>
      <div className="list">
        {error ? (
          <div className="list-padded">
            <p className="error-text">{error}</p>
            <button type="button" className="btn" onClick={() => void load()}>Try again</button>
          </div>
        ) : staff == null ? (
          <p className="list-padded muted">Loading staff…</p>
        ) : staff.length === 0 ? (
          <p className="list-padded muted">No staff have been added yet.</p>
        ) : (
          staff.map((s) => (
            <button key={s.id} type="button" className="list-item" disabled={busy} onClick={() => void pick(s)}>
              <span className="item-main">{s.name}</span>
              <span className="item-side">{s.role === "manager" ? "Manager" : `#${s.seniority_rank}`}</span>
              <Icon name="chevron" className="chevron" size={16} />
            </button>
          ))
        )}
      </div>
      <p className="section-foot">Prototype sign-in: pick your name. You can switch later.</p>
    </>
  );
}
