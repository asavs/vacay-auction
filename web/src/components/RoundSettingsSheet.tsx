// Round settings form: the "Add vacation year" sheet, and "Edit settings" on a draft round.
// Creates with POST /api/rounds, saves a draft with PUT /api/rounds/{id}. The backend checks
// everything (overlapping dates, years, limits) and its message is shown as it comes.

import { useState } from "react";
import { api } from "../api";
import { useFlash } from "../flash";
import { formatSpan } from "../format";
import type { Approval, DayLimit, Round } from "../types";
import { Field } from "./Field";
import { Icon } from "./Icon";
import { Sheet } from "./Sheet";

const DEFAULT_HOURS = 48;
const MAX_PEOPLE_OFF = 20;

const APPROVAL_CHOICES: { value: Approval; label: string }[] = [
  { value: "manager", label: "Manager reviews each bid" },
  { value: "auto", label: "Approve automatically" },
];

interface Form {
  name: string;
  year: string;
  maxOff: string;
  approval: Approval;
  limitTurns: boolean;
  hours: string;
  showNames: boolean;
  exceptions: DayLimit[];
}

function initialForm(round: Round | undefined, initialYear?: number): Form {
  if (round) {
    return {
      name: round.name,
      year: String(round.year),
      maxOff: String(round.max_off_per_day),
      approval: round.approval,
      limitTurns: round.turn_hours != null,
      hours: String(round.turn_hours ?? DEFAULT_HOURS),
      showNames: round.show_names,
      exceptions: round.exceptions,
    };
  }
  return {
    name: "",
    year: String(initialYear ?? new Date().getFullYear() + 1),
    maxOff: "2",
    approval: "manager",
    limitTurns: true,
    hours: String(DEFAULT_HOURS),
    showNames: false,
    exceptions: [],
  };
}

/** "Nobody off", "1 person off", "Up to 3 people off": the same words the round's rules use. */
function whoOff(n: number): string {
  if (n === 0) return "Nobody off";
  if (n === 1) return "1 person off";
  return `Up to ${n} people off`;
}

export function RoundSettingsSheet({ open, round, initialYear, onClose, onSaved }: {
  open: boolean;
  /** Set to edit this draft; leave out to create a new round. */
  round?: Round;
  initialYear?: number;
  onClose: () => void;
  onSaved: (round: Round) => void;
}) {
  const { showMessage, showError } = useFlash();
  const [form, setForm] = useState<Form>(() => initialForm(round, initialYear));
  const [wasOpen, setWasOpen] = useState(open);
  const [adding, setAdding] = useState(false);
  const [busy, setBusy] = useState(false);

  // Start from the round's current settings (or the defaults) each time the sheet opens.
  if (open !== wasOpen) {
    setWasOpen(open);
    if (open) setForm(initialForm(round, initialYear));
  }

  const set = <K extends keyof Form>(key: K, value: Form[K]) => setForm((f) => ({ ...f, [key]: value }));
  const defaultName = `${form.year} vacation bid`;

  const save = async () => {
    const settings = {
      name: form.name.trim() || defaultName,
      year: parseInt(form.year, 10),
      max_off_per_day: parseInt(form.maxOff, 10),
      approval: form.approval,
      show_names: form.showNames,
      turn_hours: form.limitTurns ? parseInt(form.hours, 10) : null,
      exceptions: form.exceptions,
    };
    setBusy(true);
    try {
      const saved = round ? await api.updateRound(round.id, settings) : await api.createRound(settings);
      showMessage(round ? "Settings saved." : `Created "${saved.name}".`, "success");
      onClose();
      onSaved(saved);
    } catch (err) {
      showError(err);
    } finally {
      setBusy(false);
    }
  };

  return (
    <>
      <Sheet title={round ? "Edit settings" : "Add vacation year"} open={open} onClose={onClose}
        confirmLabel={round ? "Save" : "Create"} onConfirm={save} confirmDisabled={busy}>
        <div className="list form-list">
          <Field label="Name (optional)">
            <input autoComplete="off" placeholder={defaultName} value={form.name} onChange={(e) => set("name", e.target.value)} />
          </Field>
          <Field label="Year">
            <input type="number" required min={1900} max={9999} inputMode="numeric" value={form.year}
              onChange={(e) => set("year", e.target.value)} />
          </Field>
          <Field label="People off per day">
            <input type="number" required min={1} inputMode="numeric" value={form.maxOff}
              onChange={(e) => set("maxOff", e.target.value)} />
          </Field>
        </div>

        <h2 className="section-head" id="approval-head">Approval</h2>
        <div className="list" role="radiogroup" aria-labelledby="approval-head">
          {APPROVAL_CHOICES.map((c) => (
            <button key={c.value} type="button" role="radio" aria-checked={form.approval === c.value}
              className="list-item choice" onClick={() => set("approval", c.value)}>
              <span className="item-main">{c.label}</span>
              {form.approval === c.value && <Icon name="check" className="item-check" size={20} />}
            </button>
          ))}
        </div>

        <h2 className="section-head">Time limit</h2>
        <div className="list form-list">
          <Field label="Limit each turn">
            <input type="checkbox" role="switch" className="switch" checked={form.limitTurns}
              onChange={(e) => set("limitTurns", e.target.checked)} />
          </Field>
          {form.limitTurns && (
            <Field label="Hours per turn">
              <input type="number" required min={1} max={8784} inputMode="numeric" value={form.hours}
                onChange={(e) => set("hours", e.target.value)} />
            </Field>
          )}
        </div>

        <h2 className="section-head">Calendar privacy</h2>
        <div className="list form-list">
          <Field label="Show names to staff">
            <input type="checkbox" role="switch" className="switch" checked={form.showNames}
              onChange={(e) => set("showNames", e.target.checked)} />
          </Field>
        </div>

        <h2 className="section-head">Date-specific limits</h2>
        <div className="list">
          {form.exceptions.map((e, i) => (
            <div key={`${e.start_date}-${i}`} className="list-item">
              <span className="item-main">
                <span>{formatSpan(e.start_date, e.end_date)}</span>
                <span className="muted small">{whoOff(e.max_off)}{e.label ? ` (${e.label})` : ""}</span>
              </span>
              <button type="button" className="btn btn-danger btn-small"
                aria-label={`Remove ${formatSpan(e.start_date, e.end_date)}`}
                onClick={() => set("exceptions", form.exceptions.filter((_, j) => j !== i))}>
                Remove
              </button>
            </div>
          ))}
          <button type="button" className="list-item list-action" onClick={() => setAdding(true)}>
            <Icon name="plus" className="item-icon" size={20} />
            <span className="item-main">Set a date-specific limit</span>
          </button>
        </div>
      </Sheet>

      <AddDatesSheet open={adding} year={parseInt(form.year, 10)} onClose={() => setAdding(false)}
        onAdd={(limit) => {
          set("exceptions", [...form.exceptions, limit].sort((a, b) => a.start_date.localeCompare(b.start_date)));
          setAdding(false);
        }} />
    </>
  );
}

function AddDatesSheet({ open, year, onClose, onAdd }: {
  open: boolean; year: number; onClose: () => void; onAdd: (limit: DayLimit) => void;
}) {
  const [from, setFrom] = useState("");
  const [to, setTo] = useState("");
  const [peopleOff, setPeopleOff] = useState("0");
  const [label, setLabel] = useState("");
  const [wasOpen, setWasOpen] = useState(open);

  if (open !== wasOpen) {
    setWasOpen(open);
    if (open) { setFrom(""); setTo(""); setPeopleOff("0"); setLabel(""); }
  }

  const validYear = Number.isInteger(year) ? year : undefined;
  const min = validYear ? `${validYear}-01-01` : undefined;
  const max = validYear ? `${validYear}-12-31` : undefined;

  return (
    <Sheet title="Add dates" open={open} onClose={onClose} confirmLabel="Add" confirmDisabled={!from || !to}
      onConfirm={() => {
        if (!from || !to) return;
        onAdd({ start_date: from, end_date: to, max_off: parseInt(peopleOff, 10), label: label.trim() || null });
      }}>
      <div className="list form-list">
        <Field label="From">
          <input type="date" required min={min} max={max} value={from}
            onChange={(e) => {
              const v = e.target.value;
              setFrom(v);
              // Keep the range the right way round: a one-day range is the common case.
              if (v && (!to || to < v)) setTo(v);
            }} />
        </Field>
        <Field label="To">
          <input type="date" required min={from || min} max={max} value={to} onChange={(e) => setTo(e.target.value)} />
        </Field>
        <Field label="People off">
          <select value={peopleOff} onChange={(e) => setPeopleOff(e.target.value)}>
            {Array.from({ length: MAX_PEOPLE_OFF + 1 }, (_, n) => (
              <option key={n} value={n}>{n === 0 ? "Nobody" : n}</option>
            ))}
          </select>
        </Field>
        <Field label="Label">
          <input autoComplete="off" placeholder="Optional" value={label} onChange={(e) => setLabel(e.target.value)} />
        </Field>
      </div>
    </Sheet>
  );
}
