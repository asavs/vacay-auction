// Manager: change a person's details, or remove them from the list.
// Removing is refused by the server while the person has bids or the current turn.

import { useEffect, useRef, useState } from "react";
import { api, errorMessage } from "../api";
import { Confirm, type ConfirmRequest } from "./Confirm";
import { Field } from "./Field";
import { Sheet } from "./Sheet";
import type { Role, Staff } from "../types";

export function EditStaffSheet({ person, onClose, onSaved }: {
  person: Staff | null;
  onClose: () => void;
  onSaved: (updated: Staff | null, removedName?: string) => void;
}) {
  const [name, setName] = useState("");
  const [email, setEmail] = useState("");
  const [rank, setRank] = useState("");
  const [allotment, setAllotment] = useState("");
  const [role, setRole] = useState<Role>("staff");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [confirm, setConfirm] = useState<ConfirmRequest | null>(null);

  const personId = person?.id;
  const wasOpen = useRef<number | null>(null);
  useEffect(() => {
    if (person && wasOpen.current !== person.id) {
      setName(person.name);
      setEmail(person.email);
      setRank(String(person.seniority_rank));
      setAllotment(String(person.allotment_days));
      setRole(person.role);
      setError(null);
      setBusy(false);
    }
    wasOpen.current = person?.id ?? null;
  }, [person]);

  const save = async () => {
    if (!person) return;
    setBusy(true);
    setError(null);
    try {
      const updated = await api.updateStaff(person.id, {
        name: name.trim(),
        email: email.trim(),
        seniority_rank: parseInt(rank, 10),
        allotment_days: parseInt(allotment, 10),
        role,
      });
      onSaved(updated);
    } catch (err) {
      setError(errorMessage(err));
    } finally {
      setBusy(false);
    }
  };

  const askRemove = () => {
    if (!person) return;
    setConfirm({
      title: `Remove ${person.name}?`,
      message: "They come off the list and can’t sign in any more. Their name stays in the activity log.",
      confirmLabel: "Remove",
      destructive: true,
      run: () => {
        if (personId == null) return;
        void (async () => {
          setBusy(true);
          try {
            await api.removeStaff(personId);
            onSaved(null, person.name);
          } catch (err) {
            setError(errorMessage(err));
          } finally {
            setBusy(false);
          }
        })();
      },
    });
  };

  return (
    <>
      <Sheet title="Edit person" open={person != null} onClose={onClose} confirmLabel="Save"
        onConfirm={save} confirmDisabled={busy}>
        <div className="list form-list">
          {error && <p className="list-padded error-text" role="alert">{error}</p>}
          <Field label="Name">
            <input required autoComplete="off" value={name} onChange={(e) => setName(e.target.value)} />
          </Field>
          <Field label="Email">
            <input type="email" autoComplete="off" value={email} onChange={(e) => setEmail(e.target.value)} />
          </Field>
          <Field label="Seniority rank" hint="locks while a round is open">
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
        <div className="list list-padded">
          <button type="button" className="text-button destructive" disabled={busy} onClick={askRemove}>
            Remove from the list
          </button>
        </div>
      </Sheet>
      <Confirm request={confirm} onClose={() => setConfirm(null)} />
    </>
  );
}
