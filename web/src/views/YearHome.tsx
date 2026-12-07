import { useEffect, useState } from "react";
import { api, errorMessage, setPasscode } from "../api";
import { CalendarFeed } from "../components/CalendarFeed";
import { Field } from "../components/Field";
import { RoundSettingsSheet } from "../components/RoundSettingsSheet";
import { BackButton, SettingsNav } from "../components/Toolbar";
import { useFlash } from "../flash";
import { navigate } from "../nav";
import type { Staff, YearHomeData } from "../types";
import { RoundView } from "./RoundView";

export function YearHome({ me, requestedId, settings, onSwitchProfile }: {
  me: Staff; requestedId?: number; settings: boolean; onSwitchProfile: () => void;
}) {
  const { showMessage, showError } = useFlash();
  const [home, setHome] = useState<YearHomeData | null>(null);
  const [error, setError] = useState("");
  const [version, setVersion] = useState(0);
  const [creating, setCreating] = useState(false);
  const [passcodeDraft, setPasscodeDraft] = useState("");

  useEffect(() => {
    let current = true;
    const load = async () => {
      try {
        const data = await api.yearHome(me);
        if (current) { setHome(data); setError(""); }
      } catch (err) {
        if (current) setError(errorMessage(err));
      }
    };
    void load();
    const refresh = () => { if (!document.hidden) void load(); };
    const timer = window.setInterval(refresh, 15000);
    document.addEventListener("visibilitychange", refresh);
    return () => {
      current = false;
      window.clearInterval(timer);
      document.removeEventListener("visibilitychange", refresh);
    };
  }, [me, version]);

  const chosen = home?.years.find(year => year.id === requestedId)?.id ?? home?.home_id;
  const addYear = home?.next_year != null && (
    <button type="button" className="btn btn-primary" onClick={() => setCreating(true)}>Add vacation year</button>
  );

  const savePasscode = async (next: string | null) => {
    try {
      await api.setMyPasscode(next);
      setPasscode(next);
      setPasscodeDraft("");
      showMessage(next ? "Manager passcode saved." : "Manager passcode turned off.", "success");
    } catch (err) {
      showError(err);
    }
  };
  return <>
    {!settings && <SettingsNav>
      {home && home.years.length > 1 && (
        <select className="glass" aria-label="Vacation year" value={chosen ?? ""}
          onChange={event => navigate(`#/rounds/${event.target.value}`)}>
          {home.years.map(year => <option key={year.id} value={year.id}>{year.year}</option>)}
        </select>
      )}
    </SettingsNav>}
    {error && <p role="alert">{error} <button className="btn" onClick={() => setVersion(v => v + 1)}>Try again</button></p>}
    {settings ? <>
      <BackButton />
      <h1 className="large-title">Settings</h1>
      <div className="list list-padded section-actions profile-settings">
        <strong>{me.name}</strong>
        <button type="button" className="text-button" onClick={onSwitchProfile}>Switch profile</button>
      </div>
      {me.role === "manager" && <section className="group">
        <h2>Team</h2>
        <div className="row"><a className="btn" href="#/staff">Staff directory</a><a className="btn" href="#/activity">Activity</a>{addYear}</div>
      </section>}
      {me.role === "manager" && <section className="group">
        <h2>Manager passcode</h2>
        <p className="muted">Asked for whenever someone signs in as the manager. Leave empty to turn it off.</p>
        <div className="list form-list">
          <Field label="Passcode">
            <input type="password" autoComplete="new-password" value={passcodeDraft}
              onChange={(e) => setPasscodeDraft(e.target.value)} />
          </Field>
        </div>
        <div className="row">
          <button type="button" className="btn btn-primary" disabled={!passcodeDraft.trim()}
            onClick={() => void savePasscode(passcodeDraft)}>Save passcode</button>
          <button type="button" className="btn" onClick={() => void savePasscode(null)}>Turn off</button>
        </div>
      </section>}
      <CalendarFeed me={me} />
    </> : !home ? (!error && <p className="muted">Loading vacation year…</p>) : chosen == null ? (
      <section className="group">
        <h1>{me.role === "manager" ? "No vacation years yet" : "Bidding hasn’t opened"}</h1>
        {addYear}
      </section>
    ) : (
      <RoundView key={chosen} roundId={chosen} />
    )}
    {home?.next_year != null && creating && <RoundSettingsSheet open initialYear={home.next_year}
      onClose={() => setCreating(false)}
      onSaved={round => {
        setHome({ ...home, years: [{ id: round.id, year: round.year }, ...home.years], next_year: null });
        setVersion(v => v + 1);
        navigate(`#/rounds/${round.id}`);
      }} />}
  </>;
}
