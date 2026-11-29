// App-wide flash message (errors from the API, confirmations).

import { createContext, useCallback, useContext, useEffect, useRef, useState, type ReactNode } from "react";
import { errorMessage } from "./api";

type Kind = "info" | "success" | "error";
/** Optional button on the message, e.g. Undo. */
export interface FlashAction { label: string; run: () => void }
interface Flash { text: string; kind: Kind; action?: FlashAction }
interface FlashApi {
  showMessage: (text: string, kind?: Kind, action?: FlashAction) => void;
  showError: (err: unknown) => void;
  hide: () => void;
}

const FlashContext = createContext<FlashApi | null>(null);

export function useFlash(): FlashApi {
  const ctx = useContext(FlashContext);
  if (!ctx) throw new Error("useFlash outside FlashProvider");
  return ctx;
}

export function FlashProvider({ children }: { children: ReactNode }) {
  const [flash, setFlash] = useState<Flash | null>(null);
  const timer = useRef<number | undefined>(undefined);

  const hide = useCallback(() => setFlash(null), []);
  const showMessage = useCallback((text: string, kind: Kind = "info", action?: FlashAction) => {
    window.clearTimeout(timer.current);
    setFlash({ text, kind, action });
    // A message with a button stays up longer so there is time to press it.
    if (kind !== "error") timer.current = window.setTimeout(() => setFlash(null), action ? 10000 : 4000);
  }, []);
  const showError = useCallback((err: unknown) => showMessage(errorMessage(err), "error"), [showMessage]);

  useEffect(() => () => window.clearTimeout(timer.current), []);

  const value = useRef<FlashApi>({ showMessage, showError, hide }).current;

  return (
    <FlashContext.Provider value={value}>
      {children}
      <FlashBar flash={flash} onClose={hide} />
    </FlashContext.Provider>
  );
}

function FlashBar({ flash, onClose }: { flash: Flash | null; onClose: () => void }) {
  // A manual popover sits in the top layer, so a message (say, a server error) shows above an
  // open sheet or alert too. Showing it again moves it above anything opened since.
  const ref = useRef<HTMLDivElement>(null);
  useEffect(() => {
    const el = ref.current;
    if (!el || typeof el.showPopover !== "function") return;
    try {
      if (el.matches(":popover-open")) el.hidePopover();
      if (flash) el.showPopover();
    } catch { /* popover unsupported: the region still shows, under any open sheet */ }
  }, [flash]);

  // Over an open sheet or alert the message can be read but not pressed (everything outside a
  // modal is inert), so there it goes away on the next tap or after a while.
  useEffect(() => {
    if (!flash || !document.querySelector("dialog[open]")) return;
    const timer = window.setTimeout(onClose, 8000);
    document.addEventListener("pointerdown", onClose, true);
    document.addEventListener("keydown", onClose, true);
    return () => {
      window.clearTimeout(timer);
      document.removeEventListener("pointerdown", onClose, true);
      document.removeEventListener("keydown", onClose, true);
    };
  }, [flash, onClose]);

  return (
    <div ref={ref} popover="manual" className="flash-region" role="status" aria-live="polite">
      {flash && (
        <div className={`flash flash-${flash.kind}`}>
          <span>{flash.text}</span>
          {flash.action && (
            <button type="button" className="flash-action" onClick={() => { onClose(); flash.action?.run(); }}>
              {flash.action.label}
            </button>
          )}
          <button type="button" className="flash-close" aria-label="Dismiss" onClick={onClose}>×</button>
        </div>
      )}
    </div>
  );
}
