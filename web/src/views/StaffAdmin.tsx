// Manager: staff list in seniority order + add-staff form.

import { useCallback, useEffect, useState, type FormEvent } from "react";
import { api, errorMessage } from "../api";
import { Field } from "../components/Field";
import { useFlash } from "../flash";
import type { Role, Staff } from "../types";

export function StaffAdmin() {
  const { showMessage, showError } = useFlash();
  const [staff, setStaff] = useState<Staff[] | null>(null);
  const [error, setError] = useState<string | null>(null);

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

  const submit = async (e: FormEvent) => {
    e.preventDefault();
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
      await load();
    } catch (err) {
      showError(err);
    } finally {
      setBusy(false);
    }
  };

  return (
    <>
      <div className="page-head"><h1>Staff</h1></div>
      <div className="card">
        {error ? (
          <p className="error-text">{error}</p>
        ) : staff == null ? (
          <p className="muted">Loading staff…</p>
        ) : staff.length === 0 ? (
          <p className="muted">No staff yet.</p>
        ) : (
          <ol className="plain-list">
            {staff.map((s) => (
              <li key={s.id} className="list-row">
                <span className="rank">{s.seniority_rank}</span>
                <div className="list-main">
                  <strong>
                    {s.name}
                    {s.role === "manager" && <span className="pill pill-role">manager</span>}
                  </strong>
                  <span className="muted small">{s.email}</span>
                </div>
                <span className="list-side">{s.allotment_days} days</span>
              </li>
            ))}
          </ol>
        )}
      </div>

      <form className="card form" onSubmit={submit}>
        <h2>Add staff</h2>
        <Field label="Name">
          <input required autoComplete="off" value={name} onChange={(e) => setName(e.target.value)} />
        </Field>
        <Field label="Email">
          <input type="email" required autoComplete="off" value={email} onChange={(e) => setEmail(e.target.value)} />
        </Field>
        <div className="form-row">
          <Field label="Seniority rank" hint="1 = most senior">
            <input type="number" required min={1} inputMode="numeric" value={rank} onChange={(e) => setRank(e.target.value)} />
          </Field>
          <Field label="Vacation days">
            <input type="number" required min={0} inputMode="numeric" value={allotment} onChange={(e) => setAllotment(e.target.value)} />
          </Field>
        </div>
        <Field label="Role">
          <select value={role} onChange={(e) => setRole(e.target.value as Role)}>
            <option value="staff">Staff</option>
            <option value="manager">Manager</option>
          </select>
        </Field>
        <button type="submit" className="btn btn-primary" disabled={busy}>Add staff member</button>
      </form>
    </>
  );
}
