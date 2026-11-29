// Charts draw in two inks: ink (near-black, white in dark mode) for what grows
// in your favour and ember orange for what costs you, with muted grays for
// comparisons. Colors are design tokens, so they follow the theme.
export const CHART_INK = "var(--color-chart-ink)";
export const CHART_ACCENT = "var(--color-chart-accent)";
export const CHART_ACCENT_SOFT = "var(--color-chart-accent-soft)";
export const CHART_MUTED = "var(--color-chart-muted)";

// Compared series, newest first, after the current one in accent.
export const CHART_COMPARISON_COLORS = [
  CHART_INK,
  "var(--color-gray-400)",
  CHART_ACCENT_SOFT,
  "var(--color-gray-500)",
  CHART_MUTED,
];

// The server marks favourable and unfavourable figures with the semantic
// success and destructive colors; charts show them in ink and accent.
// The category palette's near-black (Family::CategoryPalette) draws as ink,
// so it stays visible on a dark page.
const SEMANTIC_TO_CHART = {
  "var(--color-success)": CHART_INK,
  "var(--color-destructive)": CHART_ACCENT,
  "#1f1f23": CHART_INK,
};

export function chartColor(color) {
  return SEMANTIC_TO_CHART[String(color || "").toLowerCase()] || color;
}

// d3 cannot parse var(); this reads the custom property's current value so a
// color can be faded or blended. Anything else is returned unchanged.
export function resolveCssColor(color, element = document.documentElement) {
  const match = /^var\((--[\w-]+)\)$/.exec(String(color || "").trim());
  if (!match) return color;

  const resolved = getComputedStyle(element).getPropertyValue(match[1]).trim();
  return resolved || color;
}
