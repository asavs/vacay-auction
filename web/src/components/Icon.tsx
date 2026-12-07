// Small filled icon set, drawn to read like the SF Symbols the iOS app uses.

import { useId } from "react";
import type { BannerKind } from "../types";

type Glyph =
  | "back" | "chevron" | "chevron-left" | "chevrons-updown" | "refresh" | "plus" | "people" | "calendar" | "check"
  | "settings" | "profile" | "manager-profile" | BannerKind;

const stroke = { fill: "none", stroke: "currentColor", strokeWidth: 2.2, strokeLinecap: "round", strokeLinejoin: "round" } as const;

/** A filled disc with a shape knocked out of it (arrow.right.circle.fill and friends). */
function Disc({ cut }: { cut: string }) {
  const id = useId();
  return (
    <>
      <mask id={id}>
        <rect width="24" height="24" fill="#fff" />
        <path d={cut} fill="none" stroke="#000" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" />
      </mask>
      <circle cx="12" cy="12" r="10.5" fill="currentColor" mask={`url(#${id})`} />
    </>
  );
}

function shape(name: Glyph) {
  switch (name) {
    case "back": return <path {...stroke} d="M14.5 5 8 12l6.5 7" />;
    case "chevron": return <path {...stroke} strokeWidth={2.6} d="M9.5 6 15 12l-5.5 6" />;
    case "chevron-left": return <path {...stroke} strokeWidth={2.6} d="M14.5 6 9 12l5.5 6" />;
    // chevron.up.chevron.down, the glyph on an iOS menu button.
    case "chevrons-updown": return <path {...stroke} strokeWidth={2.4} d="M8 9.5 12 5.5l4 4M8 14.5l4 4 4-4" />;
    case "settings": return <g {...stroke} strokeWidth={1.7}>
      <path d="m9.5 3 .6-1h3.8l.6 2.3 1.7 1 2.3-.6 1.9 3.2-1.6 1.8v2l1.6 1.8-1.9 3.3-2.3-.6-1.7 1-.6 2.3h-3.8l-.6-2.3-1.7-1-2.3.6-1.9-3.3 1.6-1.8v-2L3.6 8l1.9-3.2 2.3.6 1.7-1Z" transform="translate(0 1)" />
      <circle cx="12" cy="12" r="3.1" />
    </g>;
    case "refresh": return <path {...stroke} d="M19 12a7 7 0 1 1-2.6-5.4M17 3v4h-4" />;
    case "check": return <path {...stroke} strokeWidth={2.6} d="M5.5 12.5l4.5 4.5 8.5-10" />;
    case "plus": return <path {...stroke} d="M12 5v14M5 12h14" />;
    case "profile":
      return <>
        <circle cx="12" cy="12" r="10" {...stroke} />
        <circle cx="12" cy="9" r="3.3" fill="currentColor" />
        <path d="M4.7 18.4C6 15 8.5 13.7 12 13.7s6 1.3 7.3 4.7a9.5 9.5 0 0 1-14.6 0Z" fill="currentColor" />
      </>;
    case "manager-profile":
      return <Disc cut="M7 15.5c0-3 5-3 5 0m-2.5-6.8v.7m4.8 5.4c0-1.7 2.3-1.7 3 0m-1.7-5v.5" />;
    case "people":
      return <path fill="currentColor" d="M9 11a3.5 3.5 0 1 0 0-7 3.5 3.5 0 0 0 0 7Zm-7 8c0-3.3 3.1-6 7-6s7 2.7 7 6v1H2v-1Zm15.5-8.5a3 3 0 1 0-1.6-5.5 5.4 5.4 0 0 1 0 5 3 3 0 0 0 1.6.5ZM18 20v-1a7 7 0 0 0-2-4.9c3.300-.3 6 2 6 4.900v1h-4Z" />;
    case "calendar":
      return <g fill="currentColor">
        <rect x="3" y="5" width="18" height="15" rx="2" fill="none" stroke="currentColor" strokeWidth="1.8" />
        <path d="M3.5 5.5h17V9h-17zM7 3h1.6v3H7zm8.4 0H17v3h-1.6z" />
        <path d="M6.5 11h2v2h-2zm4.5 0h2v2h-2zm4.5 0h2v2h-2zm-9 4h2v2h-2zm4.5 0h2v2h-2z" />
      </g>;
    case "up": return <Disc cut="M7.500 12h9M13 8l4 4-4 4" />;
    case "approved": return <Disc cut="M7.500 12.500l3 3 6-7" />;
    case "returned": return <Disc cut="M10.500 7.500 7.500 10.500l3 3M7.500 10.500h6a3 3 0 0 1 0 6h-2" />;
    case "pending": return <Disc cut="M12 6.500V12l3.500 2" />;
    case "draft":
      return (
        <>
          <path {...stroke} d="M8 11V8a4 4 0 0 1 8 0v3" />
          <rect x="5" y="10.500" width="14" height="10.500" rx="2.500" fill="currentColor" />
        </>
      );
    case "skipped": return <path fill="currentColor" d="M3 6.200c0-.8.900-1.300 1.600-.8l7.400 5.200V6.200c0-.8.900-1.300 1.600-.8l8 5.800c.5.400.5 1.200 0 1.600l-8 5.800c-.7.500-1.600 0-1.600-.8v-4.400l-7.400 5.200c-.7.500-1.600 0-1.600-.8V6.200Z" />;
    case "closed":
      return (
        <>
          <path {...stroke} d="M5 21V4" />
          <path fill="currentColor" d="M5 4h13.200c.8 0 1.300.900.800 1.600L16.500 9l2.500 3.400c.5.700 0 1.600-.8 1.600H5V4Z" />
        </>
      );
    case "waiting":
    default:
      return <path fill="currentColor" d="M12 11.500a3.500 3.500 0 1 0 0-7 3.500 3.500 0 0 0 0 7Zm-6 8c0-3 2.700-5.500 6-5.500s6 2.500 6 5.500v.5H6v-.5ZM5.500 12a2.500 2.500 0 1 0 0-5 2.500 2.500 0 0 0 0 5Zm13 0a2.500 2.500 0 1 0 0-5 2.500 2.500 0 0 0 0 5ZM1.500 18c0-2.200 1.800-4 4-4 .5 0 1 .1 1.400.3A7.400 7.400 0 0 0 4.500 19v1h-3v-2Zm21 0v2h-3v-1c0-1.800-.9-3.500-2.400-4.700.4-.2.900-.3 1.400-.3 2.200 0 4 1.800 4 4Z" />;
  }
}

export function Icon({ name, size = 24, className }: { name: Glyph; size?: number; className?: string }) {
  return (
    <svg className={className} viewBox="0 0 24 24" width={size} height={size} aria-hidden="true">
      {shape(name)}
    </svg>
  );
}
