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

export function BackButton({ href = "#/" }: { href?: string }) {
  return (
    <a className="glass glass-icon" href={href} aria-label="Back">
      <Icon name="back" />
    </a>
  );
}

export function IconButton({ icon, label, onClick, disabled }: {
  icon: "refresh" | "plus"; label: string; onClick: () => void; disabled?: boolean;
}) {
  return (
    <button type="button" className="glass glass-icon" aria-label={label} title={label} onClick={onClick} disabled={disabled}>
      <Icon name={icon} />
    </button>
  );
}
