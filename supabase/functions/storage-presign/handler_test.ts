// Handler tests: Supabase auth is mocked; URL signing is real (it is local computation, no network).
import assert from "node:assert/strict";

const SB = "https://project.supabase.test";
Deno.env.set("SUPABASE_URL", SB);
Deno.env.set("SUPABASE_SERVICE_ROLE_KEY", "service-key");
Deno.env.set("B2_ACCESS_KEY_ID", "AKIDEXAMPLE");
Deno.env.set("B2_SECRET_ACCESS_KEY", "secret-example-key");
Deno.env.set("B2_BUCKET_NAME", "eduai-test");
Deno.env.set("B2_REGION", "us-west-004");
Deno.env.set("ALLOWED_ORIGINS", "https://app.example.com");

let handler!: (req: Request) => Promise<Response>;
// deno-lint-ignore no-explicit-any
(Deno as any).serve = (h: (req: Request) => Promise<Response>) => {
  handler = h;
  return {};
};

const jsonRes = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json" } });
const realFetch = globalThis.fetch;
globalThis.fetch = (input: Request | URL | string, init?: RequestInit) => {
  const req = new Request(input, init);
  if (req.url.startsWith(`${SB}/auth/v1/user`)) {
    return Promise.resolve(
      req.headers.get("authorization") === "Bearer good-token"
        ? jsonRes({ id: "user-1", aud: "authenticated", app_metadata: {}, user_metadata: {}, created_at: "" })
        : jsonRes({ message: "invalid" }, 401),
    );
  }
  throw new Error(`unexpected network call: ${req.url}`);
};
void realFetch;

await import("./index.ts");

const call = (body: unknown, token: string | null = "good-token") =>
  handler(
    new Request("https://fn.test/storage-presign", {
      method: "POST",
      headers: { "content-type": "application/json", ...(token ? { authorization: `Bearer ${token}` } : {}) },
      body: typeof body === "string" ? body : JSON.stringify(body),
    }),
  );

Deno.test("401 without a valid login", async () => {
  assert.equal((await call({ action: "download", key: "catalog/a.pdf" }, null)).status, 401);
  assert.equal((await call({ action: "download", key: "catalog/a.pdf" }, "bad")).status, 401);
});

Deno.test("upload: signed PUT URL is scoped to the user, bucket, type and exact size", async () => {
  const res = await call({ action: "upload", kind: "avatar", filename: "me.png", contentType: "image/png", size: 1234 });
  assert.equal(res.status, 200);
  const body = await res.json();
  assert.match(body.key, /^users\/user-1\/avatar\/\d+-me\.png$/);
  assert.equal(body.method, "PUT");
  assert.deepEqual(body.headers, { "Content-Type": "image/png", "Content-Length": "1234" });
  const url = new URL(body.url);
  assert.equal(url.hostname, "eduai-test.s3.us-west-004.backblazeb2.com");
  assert.ok(decodeURIComponent(url.pathname).endsWith(body.key.split("/").slice(-1)[0]));
  assert.equal(url.searchParams.get("X-Amz-Expires"), "600");
  const signed = url.searchParams.get("X-Amz-SignedHeaders") ?? "";
  assert.ok(signed.includes("content-length") && signed.includes("content-type"), `signed headers: ${signed}`);
  assert.ok(!url.searchParams.has("x-amz-checksum-crc32"), "no checksum params (Backblaze rejects them)");
  assert.ok(!body.url.includes("secret-example-key"));
});

Deno.test("upload: rejects wrong types, oversize files and bad kinds before signing anything", async () => {
  assert.equal((await call({ action: "upload", kind: "avatar", filename: "x.html", contentType: "text/html", size: 10 })).status, 400);
  assert.equal((await call({ action: "upload", kind: "avatar", filename: "x.png", contentType: "image/png", size: 50_000_000 })).status, 413);
  assert.equal((await call({ action: "upload", kind: "root", filename: "x", contentType: "image/png", size: 1 })).status, 400);
});

Deno.test("download: own files and catalog allowed; other users' files and legacy keys are 403", async () => {
  const own = await call({ action: "download", key: "users/user-1/document/1-a.pdf" });
  assert.equal(own.status, 200);
  assert.ok(new URL((await own.json()).url).searchParams.get("X-Amz-Signature"));
  assert.equal((await call({ action: "download", key: "catalog/physics.pdf" })).status, 200);
  assert.equal((await call({ action: "download", key: "users/user-2/document/1-a.pdf" })).status, 403);
  assert.equal((await call({ action: "download", key: "uploads/1700-legacy.pdf" })).status, 403);
  assert.equal((await call({ action: "download", key: "users/user-1/../user-2/x.pdf" })).status, 400);
});

Deno.test("CORS: only listed origins; GET rejected", async () => {
  const ok = await handler(new Request("https://fn.test/", { method: "OPTIONS", headers: { Origin: "https://app.example.com" } }));
  assert.equal(ok.headers.get("Access-Control-Allow-Origin"), "https://app.example.com");
  const bad = await handler(new Request("https://fn.test/", { method: "OPTIONS", headers: { Origin: "https://evil.example" } }));
  assert.equal(bad.headers.get("Access-Control-Allow-Origin"), null);
  assert.equal((await handler(new Request("https://fn.test/", { method: "GET" }))).status, 405);
});

Deno.test("missing B2 configuration gives a clean 503", async () => {
  const saved = Deno.env.get("B2_BUCKET_NAME")!;
  Deno.env.delete("B2_BUCKET_NAME");
  const res = await call({ action: "download", key: "catalog/a.pdf" });
  Deno.env.set("B2_BUCKET_NAME", saved);
  assert.equal(res.status, 503);
});
