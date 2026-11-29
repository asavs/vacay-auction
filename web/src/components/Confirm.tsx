// "Are you sure?" alert, styled like the iOS one. Used before actions that can't be taken back.

import { useEffect, useRef } from "react";

export interface ConfirmRequest {
  title: string;
  message: string;
  confirmLabel: string;
  destructive?: boolean;
  run: () => void;
}

export function Confirm({ request, onClose }: { request: ConfirmRequest | null; onClose: () => void }) {
  const ref = useRef<HTMLDialogElement>(null);

  useEffect(() => {
    const el = ref.current;
    if (!el) return;
    if (request && !el.open) el.showModal();
    if (!request && el.open) el.close();
  }, [request]);

  return (
    <dialog ref={ref} className="alert" onClose={onClose}
      onClick={(e) => { if (e.target === ref.current) onClose(); }}>
      {request && (
        <>
          <h2>{request.title}</h2>
          <p>{request.message}</p>
          <div className="alert-actions">
            <button type="button" className="btn" onClick={onClose}>Cancel</button>
            <button type="button" autoFocus className={`btn ${request.destructive ? "btn-destructive" : "btn-primary"}`}
              onClick={() => { onClose(); request.run(); }}>
              {request.confirmLabel}
            </button>
          </div>
        </>
      )}
    </dialog>
  );
}
