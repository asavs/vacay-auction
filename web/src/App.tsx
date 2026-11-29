// App shell: "who are you?" gate, header, and a tiny hash router.
//
// Routes:  #/  round list   ·   #/rounds/:id  round detail   ·   #/staff  staff admin (manager)

import { useCallback, useEffect, useState } from "react";
import { api, ApiError, errorMessage, getStoredStaffId, setStaffId } from "./api";
import { useFlash } from "./flash";
import { navigate } from "./nav";
import type { Staff } from "./types";
import { Picker } from "./views/Picker";
import { CalendarFeed } from "./components/CalendarFeed";
import { RoundList } from "./views/RoundList";
import { RoundView } from "./views/RoundView";
import { StaffAdmin } from "./views/StaffAdmin";

function useHash(): string {
  const [hash, setHash] = useState(() => location.hash || "#/");
  useEffect(() => {
    const on = () => setHash(location.hash || "#/");
    window.addEventListener("hashchange", on);
    return () => window.removeEventListener("hashchange", on);
  }, []);
  return hash;
}

type Auth =
  | { kind: "loading" }
  | { kind: "picker" }
  | { kind: "error"; message: string }
  | { kind: "signed-in"; me: Staff };

export function App() {
  const hash = useHash();
  const { showError, hide } = useFlash();
  const [auth, setAuth] = useState<Auth>(() => (getStoredStaffId() == null ? { kind: "picker" } : { kind: "loading" }));

  const signIn = useCallback(async (fromPicker: boolean) => {
    try {
      const me = await api.me();
      if (fromPicker) navigate("#/");
      setAuth({ kind: "signed-in", me });
    } catch (err) {
      if (err instanceof ApiError && err.status !== 0) {
        // Unknown or rejected id: forget it and ask again.
        setStaffId(null);
        setAuth({ kind: "picker" });
        if (fromPicker) showError(err);
      } else {
        setAuth({ kind: "error", message: errorMessage(err) });
      }
    }
  }, [showError]);

  useEffect(() => {
    const stored = getStoredStaffId();
    if (stored != null) {
      setStaffId(stored);
      void signIn(false);
    }
  }, [signIn]);

  // Clear stale messages and jump to top on navigation.
  useEffect(() => {
    hide();
    window.scrollTo(0, 0);
  }, [hash, hide]);

  const switchUser = () => {
    setStaffId(null);
    setAuth({ kind: "picker" });
  };

  if (auth.kind === "loading") {
    return <main className="page page-narrow"><p className="muted">Loading…</p></main>;
  }
  if (auth.kind === "picker") {
    return (
      <main className="page page-narrow">
        <Picker onPick={async (s) => { setStaffId(s.id); await signIn(true); }} />
      </main>
    );
  }
  if (auth.kind === "error") {
    return (
      <main className="page page-narrow">
        <div className="card">
          <h2>Couldn't load</h2>
          <p className="muted">{auth.message}</p>
          <div className="row">
            <button type="button" className="btn btn-primary" onClick={() => { setAuth({ kind: "loading" }); void signIn(false); }}>Try again</button>
            <button type="button" className="btn" onClick={switchUser}>Switch user</button>
          </div>
        </div>
      </main>
    );
  }

  const { me } = auth;
  const isManager = me.role === "manager";
  const roundMatch = hash.match(/^#\/rounds\/(\d+)$/);

  let page;
  if (roundMatch) page = <RoundView key={roundMatch[1]} me={me} roundId={Number(roundMatch[1])} />;
  else if (hash === "#/staff" && isManager) page = <StaffAdmin />;
  else page = <RoundList me={me} />;

  const onRounds = hash === "#/" || hash.startsWith("#/rounds");

  return (
    <>
      <header className="topbar">
        <div className="topbar-inner">
          <a href="#/" className="brand">Vacay<span className="brand-sub">bidding</span></a>
          <nav className="nav">
            <a href="#/" className={`nav-link${onRounds ? " is-active" : ""}`} aria-current={onRounds ? "page" : undefined}>Rounds</a>
            {isManager && (
              <a href="#/staff" className={`nav-link${hash === "#/staff" ? " is-active" : ""}`} aria-current={hash === "#/staff" ? "page" : undefined}>Staff</a>
            )}
          </nav>
          <div className="who">
            <span className="who-name">
              {me.name}
              {isManager && <span className="pill pill-role">manager</span>}
            </span>
            <button type="button" className="btn-link" onClick={switchUser}>Switch user</button>
          </div>
        </div>
      </header>
      <main className="page">{page}<CalendarFeed me={me} /></main>
    </>
  );
}
