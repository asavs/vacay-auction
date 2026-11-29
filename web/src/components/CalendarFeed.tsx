// "Add to your calendar" row and sheet. The feed URL carries a private token, so it works
// in calendar apps without signing in; staff get their own days, managers the whole unit.

import { useEffect, useState } from "react";
import { api } from "../api";
import type { Staff } from "../types";
import { Icon } from "./Icon";
import { Sheet } from "./Sheet";

export function CalendarFeed({ me }: { me: Staff }) {
  const [path, setPath] = useState<string | null>(null);
  const [open, setOpen] = useState(false);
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
    <>
      <h2 className="section-head">Calendar</h2>
      <div className="list">
        <button type="button" className="list-item" onClick={() => setOpen(true)}>
          <Icon name="calendar" className="item-icon" size={22} />
          <span className="item-main">Add to your calendar</span>
          <Icon name="chevron" className="chevron" size={16} />
        </button>
      </div>
      <Sheet title="Add to your calendar" open={open} onClose={() => setOpen(false)}>
        <div className="list list-padded">
          <p>
            {me.role === "manager"
              ? "Subscribe once and everyone's approved days show up in your calendar."
              : "Subscribe once and your approved days show up in your calendar."}
          </p>
          <p className="muted small">Works with Apple Calendar, Google Calendar and Outlook. Keep the link private.</p>
          <div className="row">
            <a className="btn btn-primary" href={webcalUrl}>Subscribe</a>
            <button type="button" className="btn" onClick={() => void copy()}>{copied ? "Copied" : "Copy link"}</button>
          </div>
        </div>
      </Sheet>
    </>
  );
}
