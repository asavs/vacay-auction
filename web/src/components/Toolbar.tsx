// Top row of floating round buttons, like the iOS navigation bar.

import type { ReactNode } from "react";
import { Icon } from "./Icon";

export function Toolbar({ left, right }: { left?: ReactNode; right?: ReactNode }) {
  return (
    <div className="toolbar">
      <div className="toolbar-side">{left}</div>
      <div className="toolbar-side">{right}</div>
    </div>
  );
}

export function SettingsNav({ children }: { children?: ReactNode }) {
  return (
    <nav className="settings-nav" aria-label="Navigation">
      <a className="glass glass-icon" href="#/settings" aria-label="Settings" title="Settings">
        <Icon name="settings" size={20} />
      </a>
      {children}
    </nav>
  );
}

export function BackButton({ href = "#/", label = "Bidding" }: { href?: string; label?: string }) {
  return (
    <a className="glass back-link" href={href} aria-label={`Back to ${label.toLowerCase()}`}>
      <Icon name="back" size={15} /> {label}
    </a>
  );
}

export function IconButton({ icon, label, onClick, disabled }: {
  icon: "refresh" | "plus"; label: string; onClick: () => void; disabled?: boolean;
}) {
  return (
    <button type="button" className={icon === "plus" ? "btn btn-primary" : "glass glass-icon"} aria-label={label} title={label} onClick={onClick} disabled={disabled}>
      <Icon name={icon} size={18} />{icon === "plus" && label}
    </button>
  );
}
