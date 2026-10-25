// End-to-end handler tests with Supabase and the model providers mocked.
import assert from "node:assert/strict";

const SB = "https://project.supabase.test";
Deno.env.set("SUPABASE_URL", SB);
Deno.env.set("SUPABASE_SERVICE_ROLE_KEY", "service-key");
Deno.env.set("GEMINI_API_KEY", "g-key");
Deno.env.set("ANTHROPIC_API_KEY", "a-key");

let handler!: (req: Request) => Promise<Response>;
// deno-lint-ignore no-explicit-any
(Deno as any).serve = (h: (req: Request) => Promise<Response>) => {
  handler = h;
  return {};
};

const state = {
  quota: { tokens_used: 10, tokens_limit: 50000, is_over_limit: false } as Record<string, unknown>,
  quotaFails: false,
  inserted: [] as Record<string, unknown>[],
  modelStatus: 200,
  modelText: JSON.stringify({ steps: [{ title: "Algebra", status: "current", duration: "2 weeks" }] }),
  modelCalls: [] as { url: string; headers: Headers; body: Record<string, unknown> }[],
};
const jsonRes = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json" } });

globalThis.fetch = (input: Request | URL | string, init?: RequestInit) => {
  const req = new Request(input, init);
  const url = req.url;
  if (url.startsWith(`${SB}/auth/v1/user`)) {
    return Promise.resolve(
      req.headers.get("authorization") === "Bearer good-token"
        ? jsonRes({ id: "user-1", aud: "authenticated", app_metadata: {}, user_metadata: {}, created_at: "" })
        : jsonRes({ message: "invalid" }, 401),
    );
  }
  if (url.includes("/rest/v1/rpc/check_tutor_quota")) {
    return Promise.resolve(state.quotaFails ? jsonRes({ message: "boom" }, 500) : jsonRes([state.quota]));
  }
  if (url.includes("/rest/v1/ai_tutor_usage")) {
    return req.json().then((row) => {
      state.inserted.push(row);
      return new Response(null, { status: 201 });
    });
  }
  if (url.startsWith("https://generativelanguage.googleapis.com/") || url.startsWith("https://api.anthropic.com/")) {
    return req.json().then((body) => {
      state.modelCalls.push({ url, headers: req.headers, body });
      if (state.modelStatus !== 200) return jsonRes({ error: "upstream secret detail" }, state.modelStatus);
      return url.includes("anthropic")
        ? jsonRes({ content: [{ type: "text", text: state.modelText }], usage: { input_tokens: 50, output_tokens: 20 } })
        : jsonRes({
          candidates: [{ content: { parts: [{ text: state.modelText }] } }],
          usageMetadata: { promptTokenCount: 40, candidatesTokenCount: 15 },
        });
    });
  }
  throw new Error(`unexpected fetch ${url}`);
};

await import("./index.ts");

const call = (body: unknown, token: string | null = "good-token") =>
  handler(
    new Request("https://fn.test/learning-path", {
      method: "POST",
      headers: { "content-type": "application/json", ...(token ? { authorization: `Bearer ${token}` } : {}) },
      body: typeof body === "string" ? body : JSON.stringify(body),
    }),
  );
const reset = () => {
  state.quota = { tokens_used: 10, tokens_limit: 50000, is_over_limit: false };
  state.quotaFails = false;
  state.inserted = [];
  state.modelStatus = 200;
  state.modelText = JSON.stringify({ steps: [{ title: "Algebra", status: "current", duration: "2 weeks" }] });
  state.modelCalls = [];
  Deno.env.delete("DEFAULT_PROVIDER");
};

Deno.test("401 without a valid login, and no model call", async () => {
  reset();
  assert.equal((await call({}, null)).status, 401);
  assert.equal((await call({}, "bad-token")).status, 401);
  assert.equal(state.modelCalls.length, 0);
});

Deno.test("400 on invalid JSON / body", async () => {
  reset();
  assert.equal((await call("{nope")).status, 400);
  assert.equal((await call([1, 2])).status, 400);
  assert.equal(state.modelCalls.length, 0);
});

Deno.test("429 over quota and 503 when the quota check fails (no model call)", async () => {
  reset();
  state.quota = { tokens_used: 50000, tokens_limit: 50000, is_over_limit: true };
  assert.equal((await call({})).status, 429);
  state.quota = { tokens_used: 0, tokens_limit: 50000, is_over_limit: false };
  state.quotaFails = true;
  assert.equal((await call({})).status, 503);
  assert.equal(state.modelCalls.length, 0);
});

Deno.test("gemini (default): key in header, JSON mode, steps returned, usage recorded", async () => {
  reset();
  const res = await call({ userStyle: "Likes diagrams" });
  assert.equal(res.status, 200);
  assert.deepEqual((await res.json()).steps, [{ title: "Algebra", status: "current", duration: "2 weeks" }]);
  const sent = state.modelCalls[0];
  assert.ok(!sent.url.includes("g-key"));
  assert.equal(sent.headers.get("x-goog-api-key"), "g-key");
  assert.equal((sent.body.generationConfig as Record<string, unknown>).responseMimeType, "application/json");
  assert.deepEqual(state.inserted, [
    { user_id: "user-1", subject: "learning-path", input_tokens: 40, output_tokens: 15, total_tokens: 55 },
  ]);
});

Deno.test("anthropic provider works and tolerates fenced JSON", async () => {
  reset();
  Deno.env.set("DEFAULT_PROVIDER", "anthropic");
  state.modelText = '```json\n{"steps":[{"title":"Cells","status":"upcoming","duration":"1 week"}]}\n```';
  const res = await call({});
  assert.equal(res.status, 200);
  assert.equal((await res.json()).steps[0].title, "Cells");
  assert.equal(state.modelCalls[0].headers.get("x-api-key"), "a-key");
  assert.equal(state.inserted[0].total_tokens, 70);
});

Deno.test("unusable model output is a 503 (never fake progress), but tokens are still counted", async () => {
  reset();
  state.modelText = "I cannot help with that";
  const res = await call({});
  assert.equal(res.status, 503);
  assert.equal(state.inserted.length, 1);
});

Deno.test("provider outage is a clean 503 that leaks nothing", async () => {
  reset();
  state.modelStatus = 529;
  const res = await call({});
  assert.equal(res.status, 503);
  assert.ok(!(await res.text()).includes("secret"));
  assert.equal(state.inserted.length, 0);
});
