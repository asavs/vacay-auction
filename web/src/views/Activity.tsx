// Manager: everything that has happened, newest first.

import { useCallback, useEffect, useState } from "react";
import { api, errorMessage } from "../api";
import { BackButton, Toolbar } from "../components/Toolbar";
import { formatTimestamp } from "../format";
import type { ActivityEvent } from "../types";

export function Activity() {
  const [events, setEvents] = useState<ActivityEvent[] | null>(null);
  const [error, setError] = useState<string | null>(null);

  const load = useCallback(async () => {
    setError(null);
    try {
      setEvents(await api.events());
    } catch (err) {
      setError(errorMessage(err));
    }
  }, []);

  useEffect(() => { void load(); }, [load]);

  return (
    <>
      <Toolbar left={<BackButton href="#/settings" label="Settings" />} />
      <h1 className="large-title">Activity</h1>

      <div className="list">
        {error ? (
          <p className="list-padded error-text">{error}</p>
        ) : events == null ? (
          <p className="list-padded muted">Loading activity…</p>
        ) : events.length === 0 ? (
          <p className="list-padded muted">Nothing has happened yet.</p>
        ) : (
          events.map((e) => (
            <div key={e.id} className="list-item">
              <span className="item-main">
                <span>{e.summary}</span>
                <span className="muted small">{formatTimestamp(e.at)}</span>
              </span>
            </div>
          ))
        )}
      </div>
    </>
  );
}
