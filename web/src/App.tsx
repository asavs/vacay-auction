// App shell: "who are you?" gate and a tiny hash router. Each screen draws its own toolbar.
//
// Routes:  #/  bidding home   ·   #/rounds/:id  selected year   ·   #/settings  settings   ·   #/staff  staff admin (manager)

import { useCallback, useEffect, useState } from "react";
import { api, ApiError, errorMessage, getStoredStaffId, setStaffId } from "./api";
import { useFlash } from "./flash";
import { navigate } from "./nav";
import type { Staff } from "./types";
import { Picker } from "./views/Picker";
import { YearHome } from "./views/YearHome";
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
    navigate("#/");
    setAuth({ kind: "picker" });
  };

  if (auth.kind === "loading") {
    return <main className="page page-narrow"><p className="muted">Loading your profile…</p></main>;
  }
  if (auth.kind === "picker") {
    return (
      <main className={hash === "#/settings" ? "page" : "page picker-page"}>
        <Picker settings={hash === "#/settings"} onPick={async (s) => { setStaffId(s.id); await signIn(true); }} />
      </main>
    );
  }
  if (auth.kind === "error") {
    return (
      <main className="page page-narrow">
        <div className="list list-padded">
          <h2>Couldn’t load your profile</h2>
          <p className="muted">{auth.message}</p>
          <div className="row">
            <button type="button" className="btn btn-primary" onClick={() => { setAuth({ kind: "loading" }); void signIn(false); }}>Try again</button>
            <button type="button" className="btn" onClick={switchUser}>Choose another profile</button>
          </div>
        </div>
      </main>
    );
  }

  const { me } = auth;
  const isManager = me.role === "manager";
  const roundMatch = hash.match(/^#\/rounds\/(\d+)$/);

  const inSettings = hash === "#/settings";
  const inStaff = hash === "#/staff" && isManager;
  return <main className={inSettings || inStaff ? "page" : "page page-wide"}>
    {inStaff ? <StaffAdmin /> : <YearHome key={me.id} me={me} settings={inSettings} onSwitchProfile={switchUser}
      requestedId={roundMatch ? Number(roundMatch[1]) : undefined} />}
  </main>;
}
