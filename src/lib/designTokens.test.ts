/**
 * Guards the accessibility of the colour palette in src/index.css: if someone changes a
 * brand or neutral colour, the pairs the app relies on most must still be readable (WCAG AA).
 */
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";

const css = readFileSync(new URL("../index.css", import.meta.url), "utf8");

function block(startMarker: string): string {
  const start = css.indexOf(startMarker);
  assert.ok(start >= 0, `${startMarker} not found in index.css`);
  const open = css.indexOf("{", start);
  let depth = 0;
  for (let i = open; i < css.length; i++) {
    if (css[i] === "{") depth++;
    if (css[i] === "}" && --depth === 0) return css.slice(open + 1, i);
  }
  throw new Error(`unterminated ${startMarker}`);
}

function tokens(source: string): Record<string, string> {
  const out: Record<string, string> = {};
  for (const m of source.matchAll(/--color-([a-z]+-\d+):\s*(#[0-9a-fA-F]{6})/g)) out[m[1]] = m[2].toLowerCase();
  return out;
}

const light = tokens(block("@theme {"));
const dark = { ...light, ...tokens(block("html.dark {")) };

function luminance(hex: string): number {
  const [r, g, b] = [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16) / 255).map((c) =>
    c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4
  );
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}
function contrast(a: string, b: string): number {
  const [hi, lo] = [luminance(a), luminance(b)].sort((x, y) => y - x);
  return (hi + 0.05) / (lo + 0.05);
}

const WHITE = "#ffffff";
const DARK_CANVAS = "#0f1714";
const DARK_CARD = "#17211d";

test("the palette is defined: brand and the old indigo/violet/purple all share one blue", () => {
  for (const step of [50, 100, 200, 300, 400, 500, 600, 700, 800, 900, 950]) {
    assert.ok(light[`brand-${step}`], `brand-${step} missing`);
    for (const alias of ["indigo", "violet", "purple"]) {
      assert.equal(light[`${alias}-${step}`], light[`brand-${step}`], `${alias}-${step} should equal brand-${step}`);
    }
  }
});

test("light mode: primary buttons and links are readable", () => {
  assert.ok(contrast(WHITE, light["brand-600"]) >= 4.5, "white on brand-600 (buttons)");
  assert.ok(contrast(WHITE, light["brand-500"]) >= 4.5, "white on brand-500");
  assert.ok(contrast(light["brand-600"], WHITE) >= 4.5, "brand-600 text on white");
  assert.ok(contrast(light["brand-600"], light["slate-50"]) >= 4.5, "brand-600 text on the page");
  assert.ok(contrast(light["brand-700"], light["brand-100"]) >= 4.5, "brand-700 on brand-100 chips");
  assert.ok(contrast(light["brand-600"], light["brand-50"]) >= 4.5, "brand-600 on brand-50 chips");
});

test("light mode: ink on paper is comfortable to read", () => {
  assert.ok(contrast(light["slate-900"], light["slate-50"]) >= 12, "body text on paper");
  assert.ok(contrast(light["slate-900"], light["slate-100"]) >= 12, "body text on a subtle panel");
  assert.ok(contrast(light["slate-600"], light["slate-50"]) >= 4.5, "secondary text on paper");
  assert.ok(contrast(light["slate-500"], WHITE) >= 4.5, "tertiary text on a white card");
  assert.ok(contrast(light["slate-500"], light["slate-50"]) >= 4.5, "tertiary text on paper");
});

test("dark mode: brand accents are readable on the dark surfaces", () => {
  assert.ok(contrast(dark["brand-400"], DARK_CANVAS) >= 4.5, "brand-400 on the dark canvas");
  assert.ok(contrast(dark["brand-300"], DARK_CANVAS) >= 4.5, "brand-300 on the dark canvas");
  assert.ok(contrast(dark["brand-500"], DARK_CANVAS) >= 4.5, "brand-500 text on the dark canvas");
  assert.ok(contrast(dark["brand-500"], DARK_CARD) >= 4.5, "brand-500 text on a dark card");
  assert.ok(contrast(WHITE, dark["brand-600"]) >= 4.5, "white on brand-600 buttons in dark mode");
  assert.ok(contrast(dark["brand-300"], dark["brand-950"]) >= 4.5, "brand-300 on brand-950");
});

test("dark mode (chalkboard): chalk text is readable on the board and on cards", () => {
  assert.ok(contrast(dark["slate-50"], DARK_CANVAS) >= 12, "chalk white on the board");
  assert.ok(contrast(dark["slate-50"], DARK_CARD) >= 12, "chalk white on a card");
  assert.ok(contrast(dark["slate-300"], DARK_CANVAS) >= 4.5, "secondary chalk on the board");
  assert.ok(contrast(dark["slate-300"], DARK_CARD) >= 4.5, "secondary chalk on a card");
  assert.ok(contrast(dark["slate-400"], DARK_CANVAS) >= 4.5, "dim chalk captions on the board");
});
