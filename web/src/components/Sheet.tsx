// Modal sheet with Cancel / title / confirm across the top, like an iOS form sheet.
// Slides up from the bottom on phones and sits centred on wider screens.

import { useEffect, useRef, type FormEvent, type ReactNode } from "react";

interface Props {
  title: string;
  open: boolean;
  onClose: () => void;
  /** Omit for an informational sheet with only a Done button. */
  confirmLabel?: string;
  onConfirm?: () => void | Promise<void>;
  confirmDisabled?: boolean;
  children: ReactNode;
}

export function Sheet({ title, open, onClose, confirmLabel, onConfirm, confirmDisabled, children }: Props) {
  const ref = useRef<HTMLDialogElement>(null);

  useEffect(() => {
    const el = ref.current;
    if (!el) return;
    if (open && !el.open) el.showModal();
    if (!open && el.open) el.close();
  }, [open]);

  const submit = (e: FormEvent) => {
    e.preventDefault();
    void onConfirm?.();
  };

  return (
    <dialog
      ref={ref}
      className="sheet"
      aria-label={title}
      onClose={onClose}
      onClick={(e) => { if (e.target === ref.current) onClose(); }}
    >
      {open && (
        <form onSubmit={submit}>
          <header className="sheet-head">
            {confirmLabel ? <button type="button" className="sheet-btn" onClick={onClose}>Cancel</button> : <span />}
            <h2>{title}</h2>
            {confirmLabel
              ? <button type="submit" className="sheet-btn sheet-confirm" disabled={confirmDisabled}>{confirmLabel}</button>
              : <button type="button" className="sheet-btn sheet-confirm" onClick={onClose}>Done</button>}
          </header>
          <div className="sheet-body">{children}</div>
        </form>
      )}
    </dialog>
  );
}
