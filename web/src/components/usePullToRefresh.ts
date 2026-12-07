import { useEffect, useState } from "react";

/** Refresh the data in place so a pull never discards the current date selection. */
export function usePullToRefresh(refresh: () => Promise<void>) {
  const [hint, setHint] = useState("");
  useEffect(() => {
    let start: Touch | undefined;
    let ready = false;
    let refreshing = false;
    let live = true;
    const begin = (event: TouchEvent) => {
      start = !refreshing && window.scrollY <= 0 && event.touches.length === 1 &&
        !document.querySelector("dialog[open]") ? event.touches[0] : undefined;
      ready = false;
    };
    const move = (event: TouchEvent) => {
      if (!start) return;
      const touch = event.touches[0];
      const dy = touch.clientY - start.clientY;
      if (event.touches.length !== 1 || dy < 0 || Math.abs(touch.clientX - start.clientX) > dy) {
        start = undefined;
        ready = false;
        setHint("");
        return;
      }
      if (dy < 8) return;
      if (event.cancelable) event.preventDefault();
      ready = dy >= 64;
      setHint(ready ? "Release to refresh" : "Pull to refresh");
    };
    const cancel = () => { start = undefined; ready = false; if (!refreshing) setHint(""); };
    const end = () => {
      if (!ready) { cancel(); return; }
      refreshing = true;
      cancel();
      setHint("Refreshing…");
      void refresh().finally(() => { refreshing = false; if (live) setHint(""); });
    };
    document.documentElement.classList.add("bidding-scroll");
    document.addEventListener("touchstart", begin, { passive: true });
    document.addEventListener("touchmove", move, { passive: false });
    document.addEventListener("touchend", end);
    document.addEventListener("touchcancel", cancel);
    return () => {
      live = false;
      document.documentElement.classList.remove("bidding-scroll");
      document.removeEventListener("touchstart", begin);
      document.removeEventListener("touchmove", move);
      document.removeEventListener("touchend", end);
      document.removeEventListener("touchcancel", cancel);
    };
  }, [refresh]);
  return hint;
}
