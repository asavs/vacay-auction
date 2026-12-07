// "Who are you?" screen (prototype sign-in from GET /api/staff).
// A manager whose passcode is set is asked for it here; anyone else can join the
// list, which waits for the manager's approval.

import { useCallback, useEffect, useState } from "react";
import { api, errorMessage, isPasscodeError } from "../api";
import { Field } from "../components/Field";
import { Icon } from "../components/Icon";
import { JoinSheet } from "../components/JoinSheet";
import { Sheet } from "../components/Sheet";
import { BackButton, SettingsNav } from "../components/Toolbar";
import { useFlash } from "../flash";
import { navigate } from "../nav";
import type { Staff } from "../types";

export function Picker({ onPick, settings }: {
  settings: boolean;
  onPick: (s: Staff, passcode?: string) => Promise<void>;
}) {
  const { showMessage, showError } = useFlash();
  const [staff, setStaff] = useState<Staff[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [joining, setJoining] = useState(false);
  const [passcodeFor, setPasscodeFor] = useState<Staff | null>(null);
  const [passcode, setPasscodeInput] = useState("");
  const [passcodeError, setPasscodeError] = useState<string | null>(null);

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

  const pick = async (s: Staff, withPasscode?: string) => {
    setBusy(true);
    try {
      await onPick(s, withPasscode);
    } catch (err) {
      if (withPasscode === undefined && isPasscodeError(err)) {
        setPasscodeInput("");
        setPasscodeError(null);
        setPasscodeFor(s);
      } else if (withPasscode !== undefined && isPasscodeError(err)) {
        setPasscodeError("That passcode didn’t match. Try again.");
      } else {
        showError(err);
      }
    } finally {
      setBusy(false);
    }
  };

  const submitPasscode = async () => {
    if (!passcodeFor) return;
    setPasscodeError(null);
    await pick(passcodeFor, passcode);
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
              <button type="button" className="list-item add-person" onClick={() => setJoining(true)}>
                <Icon name="plus" className="item-icon" size={22} />
                <span className="item-main">
                  <strong>Add my name</strong>
                  <span className="muted small">Your manager approves new people</span>
                </span>
              </button>
            </>
          )}
        </div>
      </section>
    </div>

    <JoinSheet open={joining} onClose={() => setJoining(false)}
      onSent={(name) => {
        setJoining(false);
        showMessage(`Sent. ${name} will appear once the manager approves.`, "success");
      }} />

    <Sheet title="Manager passcode" open={passcodeFor != null}
      onClose={() => setPasscodeFor(null)} confirmLabel="Sign in" onConfirm={submitPasscode} confirmDisabled={busy}>
      <div className="list form-list">
        <p className="list-padded muted">Manager access needs the passcode.</p>
        {passcodeError && <p className="list-padded error-text" role="alert">{passcodeError}</p>}
        <Field label="Passcode">
          <input type="password" autoComplete="current-password" autoFocus
            value={passcode} onChange={(e) => setPasscodeInput(e.target.value)} />
        </Field>
      </div>
    </Sheet>
  </>;
}
