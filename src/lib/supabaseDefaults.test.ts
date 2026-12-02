import assert from "node:assert/strict";
import { test } from "node:test";
import {
  BLOCKED_SUPABASE_PROJECT_REFS,
  DEFAULT_SUPABASE_PUBLISHABLE_KEY,
  DEFAULT_SUPABASE_URL,
  PRODUCTION_SUPABASE_PUBLISHABLE_KEY,
  PRODUCTION_SUPABASE_URL,
  resolveSupabaseConfig,
} from "./supabaseDefaults";

test("the built-in URL is the Edu-Claude project and nothing else", () => {
  assert.equal(PRODUCTION_SUPABASE_URL, "https://cufdxbqhmqbvdethodyb.supabase.co");
  // the old Edu AI project must never be the default
  assert.ok(!PRODUCTION_SUPABASE_URL.includes("bkvqckohhppylmgmfyod"));
});

test("only a publishable key may ever be built into the site", () => {
  assert.match(PRODUCTION_SUPABASE_PUBLISHABLE_KEY, /^sb_publishable_[A-Za-z0-9_-]+$/);
  assert.ok(!/secret|service_role/i.test(PRODUCTION_SUPABASE_PUBLISHABLE_KEY));
});

test("defaults are empty outside a production build (local dev never hits the live project)", () => {
  assert.equal(DEFAULT_SUPABASE_URL, "");
  assert.equal(DEFAULT_SUPABASE_PUBLISHABLE_KEY, "");
});

const prod = { url: PRODUCTION_SUPABASE_URL, key: PRODUCTION_SUPABASE_PUBLISHABLE_KEY };

test("settings from the environment win over the built-in ones", () => {
  const r = resolveSupabaseConfig({ url: "https://staging.supabase.co", key: "sb_publishable_staging" }, prod);
  assert.deepEqual(r, { url: "https://staging.supabase.co", key: "sb_publishable_staging" });
});

test("with nothing set, the built-in Edu-Claude settings are used", () => {
  assert.deepEqual(resolveSupabaseConfig({}, prod), prod);
  assert.deepEqual(resolveSupabaseConfig({ url: "  ", key: "" }, prod), prod);
});

test("variables copied from the old Edu AI project are ignored, URL and key together", () => {
  const old = { url: "https://bkvqckohhppylmgmfyod.supabase.co", key: "sb_publishable_OLDPROJECTKEY" };
  assert.deepEqual(resolveSupabaseConfig(old, prod), prod);
  assert.ok(BLOCKED_SUPABASE_PROJECT_REFS.includes("bkvqckohhppylmgmfyod"));
});

test("a mismatched pair is never produced: a key alone is kept with the built-in URL only when no URL is set", () => {
  const r = resolveSupabaseConfig({ key: "sb_publishable_custom" }, prod);
  assert.equal(r.url, prod.url);
  assert.equal(r.key, "sb_publishable_custom");
});

test("outside production, with nothing set, there is no connection (demo mode in dev only)", () => {
  assert.deepEqual(resolveSupabaseConfig({}), { url: "", key: "" });
});
