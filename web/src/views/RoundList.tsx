// Home: rounds, plus Staff and New round for managers.

import { useCallback, useEffect, useState } from "react";
import { api, errorMessage } from "../api";
import { CalendarFeed } from "../components/CalendarFeed";
import { Field } from "../components/Field";
import { Icon } from "../components/Icon";
import { Sheet } from "../components/Sheet";
import { IconButton, Toolbar } from "../components/Toolbar";
import { useFlash } from "../flash";
import { navigate } from "../nav";
import type { Round, Staff } from "../types";

const AUTO_NAV_KEY = "vacay.autoNav";

export function RoundList({ me, onSwitchUser }: { me: Staff; onSwitchUser: () => void }) {
  const isManager = me.role === "manager";
  const [rounds, setRounds] = useState<Round[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [creating, setCreating] = useState(false);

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
      <Toolbar
        left={<button type="button" className="glass" onClick={onSwitchUser}>Switch user</button>}
        right={
          <>
            <IconButton icon="refresh" label="Refresh" onClick={() => void load()} />
            {isManager && <IconButton icon="plus" label="New round" onClick={() => setCreating(true)} />}
          </>
        }
      />
      <h1 className="large-title">Hi, {me.name}</h1>

      <h2 className="section-head">Rounds</h2>
      <div className="list">
        {error ? (
          <p className="list-padded error-text">{error}</p>
        ) : rounds == null ? (
          <p className="list-padded muted">Loading rounds…</p>
        ) : rounds.length === 0 ? (
          <p className="list-padded muted">{isManager ? "No rounds yet. Create one to get started." : "No rounds yet."}</p>
        ) : (
          rounds.map((r) => (
            <a key={r.id} href={`#/rounds/${r.id}`} className="list-item">
              <span className="item-main">
                <strong>{r.name}</strong>
                <span className="muted small">{r.year} · max {r.max_off_per_day} off per day</span>
              </span>
              <span className={`status status-${r.status}`}>{r.status_label}</span>
              <Icon name="chevron" className="chevron" size={16} />
            </a>
          ))
        )}
      </div>

      {isManager && (
        <>
          <h2 className="section-head">Manage</h2>
          <div className="list">
            <a href="#/staff" className="list-item">
              <Icon name="people" className="item-icon" size={22} />
              <span className="item-main">Staff</span>
              <Icon name="chevron" className="chevron" size={16} />
            </a>
          </div>
        </>
      )}

      <CalendarFeed me={me} />

      {isManager && <CreateRoundSheet open={creating} onClose={() => setCreating(false)} />}
    </>
  );
}

function CreateRoundSheet({ open, onClose }: { open: boolean; onClose: () => void }) {
  const { showMessage, showError } = useFlash();
  const nextYear = new Date().getFullYear() + 1;
  const [name, setName] = useState("");
  const [year, setYear] = useState(String(nextYear));
  const [maxOff, setMaxOff] = useState("2");
  const [busy, setBusy] = useState(false);

  const create = async () => {
    setBusy(true);
    try {
      const round = await api.createRound({
        name: name.trim() || `${year} vacation bid`,
        year: parseInt(year, 10),
        max_off_per_day: parseInt(maxOff, 10),
      });
      showMessage(`Created "${round.name}".`, "success");
      onClose();
      navigate(`#/rounds/${round.id}`);
    } catch (err) {
      showError(err);
    } finally {
      setBusy(false);
    }
  };

  return (
    <Sheet title="New round" open={open} onClose={onClose} confirmLabel="Create" onConfirm={create} confirmDisabled={busy}>
      <div className="list form-list">
        <Field label="Name">
          <input autoComplete="off" placeholder={`${year} vacation bid`} value={name} onChange={(e) => setName(e.target.value)} />
        </Field>
        <Field label="Year">
          <input type="number" required min={2000} max={2100} inputMode="numeric" value={year} onChange={(e) => setYear(e.target.value)} />
        </Field>
        <Field label="Max off per day">
          <input type="number" required min={1} inputMode="numeric" value={maxOff} onChange={(e) => setMaxOff(e.target.value)} />
        </Field>
      </div>
    </Sheet>
  );
}

function sessionFlag(key: string): boolean {
  try { return sessionStorage.getItem(key) === "1"; } catch { return false; }
}
function setSessionFlag(key: string): void {
  try { sessionStorage.setItem(key, "1"); } catch { /* ignore */ }
}
