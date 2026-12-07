// "Who are you?" screen (prototype sign-in from GET /api/staff).

import { useCallback, useEffect, useState } from "react";
import { api, errorMessage } from "../api";
import { AddStaffSheet } from "../components/AddStaffSheet";
import { Icon } from "../components/Icon";
import { BackButton, SettingsNav } from "../components/Toolbar";
import { useFlash } from "../flash";
import { navigate } from "../nav";
import type { Staff } from "../types";

export function Picker({ onPick, settings }: { settings: boolean; onPick: (s: Staff) => Promise<void> }) {
  const { showMessage } = useFlash();
  const [staff, setStaff] = useState<Staff[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [adding, setAdding] = useState(false);

  const load = useCallback(async () => {
    setError(null);
    setStaff(null);
    try {
      const list = await api.listStaff();
      setStaff([...list].sort((a, b) => a.seniority_rank - b.seniority_rank));
      return true;
    } catch (err) {
      setError(errorMessage(err));
      return false;
    }
  }, []);

  useEffect(() => { void load(); }, [load]);

  const pick = async (s: Staff) => {
    setBusy(true);
    try { await onPick(s); } finally { setBusy(false); }
  };

  if (settings) {
    return <>
      <BackButton label="Profiles" />
      <h1 className="large-title">Settings</h1>
      <section className="group">
        <h2>Server connection</h2>
        <p>{location.origin}</p>
        {error && <p className="error-text" role="alert">{error}</p>}
        <button type="button" className="btn" disabled={staff === null && !error}
          onClick={async () => { if (await load()) navigate("#/"); }}>Refresh profiles</button>
      </section>
    </>;
  }

  return <>
    <SettingsNav />
    <div className="picker-layout">
      <div className="picker-intro">
        <h1 className="large-title">Vacation Bidding</h1>
        <div className="list">
          <img src="/art/lake.jpg" alt="" className="picker-art" />
        </div>
      </div>
      <section className="profiles">
        <h2 className="section-head">Choose your profile</h2>
        <div className="list">
          {error ? (
            <div className="list-padded">
              <p className="error-text">{error}</p>
              <button type="button" className="btn" onClick={() => void load()}>Try again</button>
            </div>
          ) : staff == null ? (
            <p className="list-padded muted">Loading staff…</p>
          ) : staff.length === 0 ? (
            <p className="list-padded muted">No profiles available.</p>
          ) : (
            <>
              {staff.map((s) => (
                <button key={s.id} type="button" className="list-item" disabled={busy} onClick={() => void pick(s)}>
                  <Icon name={s.role === "manager" ? "manager-profile" : "profile"} className="item-icon" size={24} />
                  <span className="item-main">
                    <strong>{s.name}</strong>
                    {s.role !== "manager" && <span className="muted small">Rank {s.seniority_rank}</span>}
                  </span>
                  {s.role === "manager" && <span className="pill manager-badge">Manager</span>}
                </button>
              ))}
              <button type="button" className="list-item add-person" onClick={() => setAdding(true)}>
                <Icon name="plus" className="item-icon" size={22} />
                <span className="item-main"><strong>Add person</strong></span>
              </button>
            </>
          )}
        </div>
      </section>
    </div>
    <AddStaffSheet open={adding} onClose={() => setAdding(false)}
      suggestedRank={Math.max(0, ...(staff ?? []).map((s) => s.seniority_rank)) + 1}
      asStaffId={staff?.find((s) => s.role === "manager")?.id}
      onAdded={async (created) => {
        showMessage(`Added ${created.name}.`, "success");
        setAdding(false);
        await load();
      }} />
  </>;
}
