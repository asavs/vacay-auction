// App-wide flash message (errors from the API, confirmations).

import { createContext, useCallback, useContext, useEffect, useRef, useState, type ReactNode } from "react";
import { errorMessage } from "./api";

type Kind = "info" | "success" | "error";
interface Flash { text: string; kind: Kind }
interface FlashApi {
  showMessage: (text: string, kind?: Kind) => void;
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
  const showMessage = useCallback((text: string, kind: Kind = "info") => {
    window.clearTimeout(timer.current);
    setFlash({ text, kind });
    if (kind !== "error") timer.current = window.setTimeout(() => setFlash(null), 4000);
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
  return (
    <div className="flash-region" role="status" aria-live="polite">
      {flash && (
        <div className={`flash flash-${flash.kind}`}>
          <span>{flash.text}</span>
          <button type="button" className="flash-close" aria-label="Dismiss" onClick={onClose}>×</button>
        </div>
      )}
    </div>
  );
}
