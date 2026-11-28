import assert from "node:assert/strict";
import { test } from "node:test";
import {
  DEFAULT_SUPABASE_PUBLISHABLE_KEY,
  DEFAULT_SUPABASE_URL,
  PRODUCTION_SUPABASE_PUBLISHABLE_KEY,
  PRODUCTION_SUPABASE_URL,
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
