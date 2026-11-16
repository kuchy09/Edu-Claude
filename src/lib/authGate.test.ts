import assert from "node:assert/strict";
import { test } from "node:test";
import { DEMO_ALLOWED, resolveAuthGate } from "./authGate";

const base = { loading: false, hasSession: false, supabaseConfigured: true, allowDemo: false };

test("a signed-out visitor only ever gets the sign-in screen", () => {
  assert.equal(resolveAuthGate({ ...base }), "sign-in");
});

test("only a real session opens the app", () => {
  assert.equal(resolveAuthGate({ ...base, hasSession: true }), "app");
});

test("while the session is being checked, nothing but the loading screen shows", () => {
  assert.equal(resolveAuthGate({ ...base, loading: true }), "loading");
  assert.equal(resolveAuthGate({ ...base, loading: true, hasSession: true }), "loading");
});

test("production without Supabase settings is an error screen, never a demo login", () => {
  assert.equal(resolveAuthGate({ ...base, supabaseConfigured: false }), "not-configured");
  // not even a leftover stored demo session gets in
  assert.equal(resolveAuthGate({ ...base, supabaseConfigured: false, hasSession: true }), "not-configured");
});

test("local development without Supabase may use the demo sign-in", () => {
  assert.equal(resolveAuthGate({ ...base, supabaseConfigured: false, allowDemo: true }), "sign-in");
  assert.equal(resolveAuthGate({ ...base, supabaseConfigured: false, allowDemo: true, hasSession: true }), "app");
});

test("demo mode is off outside `vite dev`", () => {
  assert.equal(DEMO_ALLOWED, false);
});
