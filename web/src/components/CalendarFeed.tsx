// "Subscribe in your calendar" card. The feed URL carries a private token, so it works
// in calendar apps without signing in; staff get their own days, managers the whole unit.

import { useEffect, useState } from "react";
import { api } from "../api";
import type { Staff } from "../types";

export function CalendarFeed({ me }: { me: Staff }) {
  const [path, setPath] = useState<string | null>(null);
  const [copied, setCopied] = useState(false);

  useEffect(() => {
    let live = true;
    setPath(null);
    api.myFeed().then((f) => { if (live) setPath(f.path); }).catch(() => { /* feed is optional */ });
    return () => { live = false; };
  }, [me.id]);

  if (!path) return null;
  const httpUrl = `${location.origin}${path}`;
  const webcalUrl = `webcal://${location.host}${path}`;

  const copy = async () => {
    try {
      await navigator.clipboard.writeText(httpUrl);
      setCopied(true);
      setTimeout(() => setCopied(false), 2000);
    } catch {
      window.prompt("Copy this link", httpUrl);
    }
  };

  return (
    <details className="card calendar-feed">
      <summary><strong>Add to your calendar</strong></summary>
      <p className="muted small">
        {me.role === "manager"
          ? "Subscribe once and everyone's approved days show up in your calendar."
          : "Subscribe once and your approved days show up in your calendar."}
        {" "}Works with Apple Calendar, Google Calendar and Outlook. Keep the link private.
      </p>
      <div className="feed-actions">
        <a className="btn btn-primary btn-small" href={webcalUrl}>Subscribe</a>
        <button type="button" className="btn btn-small" onClick={() => void copy()}>
          {copied ? "Copied" : "Copy link"}
        </button>
      </div>
    </details>
  );
}
