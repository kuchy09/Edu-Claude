import assert from "node:assert/strict";
import { HttpError } from "../_shared/http.ts";
import { buildUploadKey, canRead, normalizeKey, parseStorageRequest, safeFilename } from "./validate.ts";

const uid = "11111111-1111-1111-1111-111111111111";
const other = "22222222-2222-2222-2222-222222222222";

Deno.test("normalizeKey rejects anything that could escape or is malformed", () => {
  assert.equal(normalizeKey("users/a/avatar/1-x.png"), "users/a/avatar/1-x.png");
  for (const bad of ["../x", "a/../b", "a/./b", "/abs", "a//b", "a\\b", "a\0b", "", "x".repeat(513), 5, null, undefined]) {
    assert.equal(normalizeKey(bad), null, `should reject ${String(bad)}`);
  }
});

Deno.test("users can read only their own files and the shared catalog", () => {
  assert.ok(canRead(uid, `users/${uid}/document/1-a.pdf`));
  assert.ok(canRead(uid, "catalog/physics-f4.pdf"));
  assert.ok(!canRead(uid, `users/${other}/document/1-a.pdf`));
  assert.ok(!canRead(uid, "uploads/1700-old.pdf"));
  assert.ok(!canRead(uid, `users/${uid}`)); // no trailing slash: not inside the prefix
});

Deno.test("upload keys are namespaced to the user and filenames are sanitized", () => {
  assert.equal(buildUploadKey(uid, "avatar", "my photo (1).png", 1700), `users/${uid}/avatar/1700-my_photo__1_.png`);
  assert.equal(safeFilename("../../etc/passwd"), "_.._etc_passwd");
  assert.equal(safeFilename("...."), "file");
  assert.ok(safeFilename("x".repeat(500)).length <= 100);
});

const ok = { action: "upload", kind: "avatar", filename: "me.png", contentType: "image/png", size: 1000 };

Deno.test("upload requests: valid and invalid", () => {
  assert.deepEqual(parseStorageRequest(ok), ok);
  assert.equal((parseStorageRequest({ ...ok, contentType: "IMAGE/PNG; charset=x" }) as { contentType: string }).contentType, "image/png");
  const status = (p: unknown) => {
    try {
      parseStorageRequest(p);
      return 200;
    } catch (e) {
      return (e as HttpError).status;
    }
  };
  assert.equal(status({ ...ok, kind: "secret" }), 400);
  assert.equal(status({ ...ok, contentType: "text/html" }), 400); // no HTML/JS uploads
  assert.equal(status({ ...ok, contentType: "application/pdf" }), 400); // wrong type for an avatar
  assert.equal(status({ ...ok, size: 0 }), 400);
  assert.equal(status({ ...ok, size: 1.5 }), 400);
  assert.equal(status({ ...ok, size: "10" }), 400);
  assert.equal(status({ ...ok, size: 3 * 1024 * 1024 }), 413);
  assert.equal(status({ ...ok, kind: "document", contentType: "application/pdf", size: 99 * 1024 * 1024 }), 200);
  assert.equal(status({ ...ok, kind: "document", contentType: "application/pdf", size: 101 * 1024 * 1024 }), 413);
  assert.equal(status({ action: "delete" }), 400);
  assert.equal(status(null), 400);
  assert.equal(status({ action: "download", key: "../x" }), 400);
});
