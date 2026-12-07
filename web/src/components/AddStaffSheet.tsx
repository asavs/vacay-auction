// Shared "Add staff" sheet: the manager's staff directory and the profile picker
// both use it. Creation is a manager action; the picker has no signed-in identity,
// so it passes the manager's id explicitly (prototype auth, see api.ts).

import { useEffect, useRef, useState } from "react";
import { api, errorMessage } from "../api";
import { Field } from "./Field";
import { Sheet } from "./Sheet";
import type { Role, Staff } from "../types";

export function AddStaffSheet({ open, onClose, onAdded, suggestedRank, asStaffId }: {
  open: boolean;
  onClose: () => void;
  /** Called after a successful create. The caller decides whether to close. */
  onAdded: (created: Staff) => Promise<void> | void;
  /** Next seniority rank to prefill (the most junior rank + 1). */
  suggestedRank: number;
  /** Send requests as this staff id (used from the picker, where nobody is signed in). */
  asStaffId?: number;
}) {
  const [name, setName] = useState("");
  const [email, setEmail] = useState("");
  const [rank, setRank] = useState("");
  const [allotment, setAllotment] = useState("10");
  const [role, setRole] = useState<Role>("staff");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  // Reset the form each time the sheet opens, using the latest suggestion
  // without letting a changing suggestion wipe what is being typed.
  const suggestion = useRef(suggestedRank);
  suggestion.current = suggestedRank;
  const wasOpen = useRef(false);
  useEffect(() => {
    if (open && !wasOpen.current) {
      setName("");
      setEmail("");
      setRank(String(suggestion.current));
      setAllotment("10");
      setRole("staff");
      setError(null);
      setBusy(false);
    }
    wasOpen.current = open;
  }, [open]);

  const add = async () => {
    setBusy(true);
    setError(null);
    try {
      const created = await api.createStaff({
        name: name.trim(),
        email: email.trim(),
        seniority_rank: parseInt(rank, 10),
        allotment_days: parseInt(allotment, 10),
        role,
      }, asStaffId);
      await onAdded(created);
    } catch (err) {
      setError(errorMessage(err));
    } finally {
      setBusy(false);
    }
  };

  return (
    <Sheet title="Add staff" open={open} onClose={onClose} confirmLabel="Add" onConfirm={add} confirmDisabled={busy}>
      <div className="list form-list">
        {error && <p className="list-padded error-text" role="alert">{error}</p>}
        <Field label="Name">
          <input required autoComplete="off" value={name} onChange={(e) => setName(e.target.value)} />
        </Field>
        <Field label="Email">
          <input type="email" required autoComplete="off" value={email} onChange={(e) => setEmail(e.target.value)} />
        </Field>
        <Field label="Seniority rank">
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
  );
}
