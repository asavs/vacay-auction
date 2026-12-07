// Manager: staff list in seniority order, with an Add staff sheet.

import { useCallback, useEffect, useState } from "react";
import { api, errorMessage } from "../api";
import { AddStaffSheet } from "../components/AddStaffSheet";
import { BackButton, IconButton, Toolbar } from "../components/Toolbar";
import { useFlash } from "../flash";
import { plural } from "../format";
import type { Staff } from "../types";

export function StaffAdmin() {
  const { showMessage } = useFlash();
  const [staff, setStaff] = useState<Staff[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [adding, setAdding] = useState(false);

  const load = useCallback(async () => {
    try {
      const list = [...(await api.listStaff())].sort((a, b) => a.seniority_rank - b.seniority_rank);
      setStaff(list);
      setError(null);
    } catch (err) {
      setError(errorMessage(err));
    }
  }, []);

  useEffect(() => { void load(); }, [load]);

  const nextRank = (staff ?? []).reduce((m, s) => Math.max(m, s.seniority_rank), 0) + 1;

  return (
    <>
      <Toolbar left={<BackButton />} right={<IconButton icon="plus" label="Add staff" onClick={() => setAdding(true)} />} />
      <h1 className="large-title">Staff directory</h1>

      <div className="list">
        {error ? (
          <p className="list-padded error-text">{error}</p>
        ) : staff == null ? (
          <p className="list-padded muted">Loading staff…</p>
        ) : staff.length === 0 ? (
          <p className="list-padded muted">No staff yet.</p>
        ) : (
          staff.map((s) => (
            <div key={s.id} className="list-item">
              <span className="rank">{s.role === "manager" ? "" : `${s.seniority_rank}.`}</span>
              <span className="item-main">
                <span>{s.name}</span>
                <span className="muted small">{s.email}</span>
              </span>
              <span className="item-side">{s.role === "manager" ? "Manager" : plural(s.allotment_days, "day")}</span>
            </div>
          ))
        )}
      </div>

      <AddStaffSheet open={adding} onClose={() => setAdding(false)} suggestedRank={nextRank}
        onAdded={async (created) => {
          showMessage(`Added ${created.name}.`, "success");
          setAdding(false);
          await load();
        }} />
    </>
  );
}
