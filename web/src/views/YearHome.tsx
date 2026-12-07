import { useEffect, useState } from "react";
import { api, errorMessage } from "../api";
import { CalendarFeed } from "../components/CalendarFeed";
import { RoundSettingsSheet } from "../components/RoundSettingsSheet";
import { BackButton, SettingsNav } from "../components/Toolbar";
import { navigate } from "../nav";
import type { Staff, YearHomeData } from "../types";
import { RoundView } from "./RoundView";

export function YearHome({ me, requestedId, settings, onSwitchProfile }: {
  me: Staff; requestedId?: number; settings: boolean; onSwitchProfile: () => void;
}) {
  const [home, setHome] = useState<YearHomeData | null>(null);
  const [error, setError] = useState("");
  const [version, setVersion] = useState(0);
  const [creating, setCreating] = useState(false);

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
        <div className="row"><a className="btn" href="#/staff">Staff directory</a>{addYear}</div>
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
