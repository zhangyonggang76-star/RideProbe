// Thin native materials reveal the most refraction. Zero disables glass in the caller.
export function materialStyle(level: number): number {
  return Math.min(4, Math.max(0, 5 - Math.round(level)))
}

// Touch coordinates are relative to the original tab, even after crossing its edge.
export function dropTab(start: number, x: number, width: number): number {
  if (!Number.isFinite(x) || !Number.isFinite(width) || width <= 0) return start
  return Math.min(2, Math.max(0, start + Math.floor(x / width)))
}
