// Hash navigation (no router library needed for three routes).
export function navigate(hash: string): void {
  if (location.hash !== hash) location.hash = hash;
}
