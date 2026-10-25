import assert from "node:assert/strict";
import { test } from "node:test";
import { resolveInside, sanitizeStorageKey } from "./storageKey";

test("accepts normal keys and collapses empty segments", () => {
  assert.equal(sanitizeStorageKey("uploads/1700-book.pdf"), "uploads/1700-book.pdf");
  assert.equal(sanitizeStorageKey("avatars//me.png"), "avatars/me.png");
});

test("rejects traversal, absolute, backslash, null byte and junk", () => {
  for (const bad of [
    "../etc/passwd",
    "uploads/../../etc/passwd",
    "uploads/./x",
    "/etc/passwd",
    "..\\windows",
    "a\0b",
    "",
    "/",
    "x".repeat(513),
    42,
    undefined,
    null,
    { a: 1 },
  ]) {
    assert.equal(sanitizeStorageKey(bad), null, `should reject ${String(bad)}`);
  }
});

test("resolveInside stays within the root", () => {
  assert.equal(resolveInside("/tmp/uploads", "a/b.txt"), "/tmp/uploads/a/b.txt");
  assert.equal(resolveInside("/tmp/uploads", "../x"), null);
  assert.equal(resolveInside("/tmp/uploads", ".."), null);
  assert.equal(resolveInside("/tmp/uploads", "../uploads2/x"), null);
});
