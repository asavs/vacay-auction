// "Add my name" sheet from the profile picker: anyone can ask to join the list,
// but they only appear (and can sign in) once the manager approves the request.

import { useEffect, useRef, useState } from "react";
import { api, errorMessage } from "../api";
import { Field } from "./Field";
import { Sheet } from "./Sheet";

export function JoinSheet({ open, onClose, onSent }: {
  open: boolean;
  onClose: () => void;
  /** Called after the request is accepted, with the person's name. */
  onSent: (name: string) => void;
}) {
  const [name, setName] = useState("");
  const [email, setEmail] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const wasOpen = useRef(false);
  useEffect(() => {
    if (open && !wasOpen.current) {
      setName("");
      setEmail("");
      setError(null);
      setBusy(false);
    }
    wasOpen.current = open;
  }, [open]);

  const send = async () => {
    setBusy(true);
    setError(null);
    try {
      const request = await api.join({ name: name.trim(), email: email.trim() });
      onSent(request.name);
    } catch (err) {
      setError(errorMessage(err));
    } finally {
      setBusy(false);
    }
  };

  return (
    <Sheet title="Add my name" open={open} onClose={onClose} confirmLabel="Send" onConfirm={send} confirmDisabled={busy}>
      <div className="list form-list">
        {error && <p className="list-padded error-text" role="alert">{error}</p>}
        <Field label="Name">
          <input required autoComplete="name" value={name} onChange={(e) => setName(e.target.value)} />
        </Field>
        <Field label="Email" hint="optional">
          <input type="email" autoComplete="email" value={email} onChange={(e) => setEmail(e.target.value)} />
        </Field>
      </div>
    </Sheet>
  );
}
