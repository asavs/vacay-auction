// Manager: staff list in seniority order, with an Add staff sheet.

import { useCallback, useEffect, useState } from "react";
import { api, errorMessage } from "../api";
import { Field } from "../components/Field";
import { Sheet } from "../components/Sheet";
import { BackButton, IconButton, Toolbar } from "../components/Toolbar";
import { useFlash } from "../flash";
import type { Role, Staff } from "../types";

export function StaffAdmin() {
  const { showMessage, showError } = useFlash();
  const [staff, setStaff] = useState<Staff[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [adding, setAdding] = useState(false);

  const [name, setName] = useState("");
  const [email, setEmail] = useState("");
  const [rank, setRank] = useState("");
  const [allotment, setAllotment] = useState("10");
  const [role, setRole] = useState<Role>("staff");
  const [busy, setBusy] = useState(false);

  const load = useCallback(async () => {
    try {
      const list = [...(await api.listStaff())].sort((a, b) => a.seniority_rank - b.seniority_rank);
      setStaff(list);
      setError(null);
      // Suggest the next rank after the most junior person.
      setRank((r) => r || String(list.reduce((m, s) => Math.max(m, s.seniority_rank), 0) + 1));
    } catch (err) {
      setError(errorMessage(err));
    }
  }, []);

  useEffect(() => { void load(); }, [load]);

  const add = async () => {
    setBusy(true);
    try {
      const created = await api.createStaff({
        name: name.trim(),
        email: email.trim(),
        seniority_rank: parseInt(rank, 10),
        allotment_days: parseInt(allotment, 10),
        role,
      });
      showMessage(`Added ${created.name}.`, "success");
      setName("");
      setEmail("");
      setRole("staff");
      setRank("");
      setAdding(false);
      await load();
    } catch (err) {
      showError(err);
    } finally {
      setBusy(false);
    }
  };

  return (
    <>
      <Toolbar left={<BackButton />} right={<IconButton icon="plus" label="Add staff" onClick={() => setAdding(true)} />} />
      <h1 className="large-title">Staff</h1>

      <h2 className="section-head">By seniority</h2>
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
              <span className="item-side">{s.role === "manager" ? "Manager" : `${s.allotment_days} days`}</span>
            </div>
          ))
        )}
      </div>

      <Sheet title="Add staff" open={adding} onClose={() => setAdding(false)} confirmLabel="Add" onConfirm={add} confirmDisabled={busy}>
        <div className="list form-list">
          <Field label="Name">
            <input required autoComplete="off" value={name} onChange={(e) => setName(e.target.value)} />
          </Field>
          <Field label="Email">
            <input type="email" required autoComplete="off" value={email} onChange={(e) => setEmail(e.target.value)} />
          </Field>
          <Field label="Seniority rank" hint="1 = most senior">
            <input type="number" required min={1} inputMode="numeric" value={rank} onChange={(e) => setRank(e.target.value)} />
          </Field>
          <Field label="Vacation days">
            <input type="number" required min={0} inputMode="numeric" value={allotment} onChange={(e) => setAllotment(e.target.value)} />
          </Field>
          <Field label="Role">
            <select value={role} onChange={(e) => setRole(e.target.value as Role)}>
              <option value="staff">Staff</option>
              <option value="manager">Manager</option>
            </select>
          </Field>
        </div>
      </Sheet>
    </>
  );
}
