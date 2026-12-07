// Manager: join requests waiting on a decision, then the staff list in seniority
// order, with an Add staff sheet.

import { useCallback, useEffect, useState } from "react";
import { api, errorMessage } from "../api";
import { AddStaffSheet } from "../components/AddStaffSheet";
import { EditStaffSheet } from "../components/EditStaffSheet";
import { BackButton, IconButton, Toolbar } from "../components/Toolbar";
import { useFlash } from "../flash";
import { plural } from "../format";
import type { JoinRequest, Staff } from "../types";

export function StaffAdmin() {
  const { showMessage, showError } = useFlash();
  const [staff, setStaff] = useState<Staff[] | null>(null);
  const [requests, setRequests] = useState<JoinRequest[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [adding, setAdding] = useState(false);
  const [editing, setEditing] = useState<Staff | null>(null);
  const [deciding, setDeciding] = useState(false);

  const load = useCallback(async () => {
    try {
      const [people, waiting] = await Promise.all([api.listStaff(), api.listJoinRequests()]);
      setStaff([...people].sort((a, b) => a.seniority_rank - b.seniority_rank));
      setRequests(waiting);
      setError(null);
    } catch (err) {
      setError(errorMessage(err));
    }
  }, []);

  useEffect(() => { void load(); }, [load]);

  const decide = async (request: JoinRequest, approve: boolean) => {
    setDeciding(true);
    try {
      if (approve) {
        await api.approveJoin(request.id);
        showMessage(`${request.name} is on the list now.`, "success");
      } else {
        await api.rejectJoin(request.id);
        showMessage(`Declined ${request.name}.`, "info");
      }
      await load();
    } catch (err) {
      showError(err);
    } finally {
      setDeciding(false);
    }
  };

  const nextRank = (staff ?? []).reduce((m, s) => Math.max(m, s.seniority_rank), 0) + 1;

  return (
    <>
      <Toolbar left={<BackButton />} right={<IconButton icon="plus" label="Add staff" onClick={() => setAdding(true)} />} />
      <h1 className="large-title">Staff directory</h1>

      {requests && requests.length > 0 && <>
        <h2 className="section-head">Waiting for you</h2>
        <div className="list">
          {requests.map((r) => (
            <div key={r.id} className="list-item">
              <span className="item-main">
                <strong>{r.name}</strong>
                <span className="muted small">{r.email || "Asked to join"}</span>
              </span>
              <span className="row">
                <button type="button" className="btn btn-primary" disabled={deciding}
                  onClick={() => void decide(r, true)}>Approve</button>
                <button type="button" className="btn" disabled={deciding}
                  onClick={() => void decide(r, false)}>Decline</button>
              </span>
            </div>
          ))}
        </div>
      </>}

      <h2 className="section-head">Everyone</h2>
      <div className="list">
        {error ? (
          <p className="list-padded error-text">{error}</p>
        ) : staff == null ? (
          <p className="list-padded muted">Loading staff…</p>
        ) : staff.length === 0 ? (
          <p className="list-padded muted">No staff yet.</p>
        ) : (
          staff.map((s) => (
            <button key={s.id} type="button" className="list-item" onClick={() => setEditing(s)}>
              <span className="rank">{s.role === "manager" ? "" : `${s.seniority_rank}.`}</span>
              <span className="item-main">
                <span>{s.name}</span>
                <span className="muted small">{s.email}</span>
              </span>
              <span className="item-side">{s.role === "manager" ? "Manager" : plural(s.allotment_days, "day")}</span>
            </button>
          ))
        )}
      </div>

      <AddStaffSheet open={adding} onClose={() => setAdding(false)} suggestedRank={nextRank}
        onAdded={async (created) => {
          showMessage(`Added ${created.name}.`, "success");
          setAdding(false);
          await load();
        }} />

      <EditStaffSheet person={editing} onClose={() => setEditing(null)}
        onSaved={async (updated, removedName) => {
          setEditing(null);
          showMessage(removedName ? `Removed ${removedName}.` : `Saved ${updated?.name ?? "changes"}.`, "success");
          await load();
        }} />
    </>
  );
}
