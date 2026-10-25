import {
  authenticate,
  corsHeadersFor,
  createAdminClient,
  GENERIC_ERROR,
  HttpError,
  jsonResponder,
  parseAllowedOrigins,
  readJson,
} from "../_shared/http.ts";
import { assertWithinQuota, estimateTokens, recordUsage } from "../_shared/quota.ts";
import { buildPrompt, parsePathRequest, parseSteps, STATUSES } from "./validate.ts";

// Secrets (supabase secrets set ...): GEMINI_API_KEY / ANTHROPIC_API_KEY, DEFAULT_PROVIDER
// ('gemini' default | 'anthropic'), GEMINI_MODEL, ANTHROPIC_MODEL, ALLOWED_ORIGINS.
const ALLOWED_ORIGINS = parseAllowedOrigins(Deno.env.get("ALLOWED_ORIGINS"));
const MAX_OUTPUT_TOKENS = 600;

interface ModelResult {
  text: string;
  inputTokens: number;
  outputTokens: number;
}

async function callGemini(prompt: string): Promise<ModelResult> {
  const apiKey = Deno.env.get("GEMINI_API_KEY");
  if (!apiKey) throw new Error("GEMINI_API_KEY is not set");
  const model = Deno.env.get("GEMINI_MODEL") ?? "gemini-3.1-flash-lite";
  const res = await fetch(
    `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent`,
    {
      method: "POST",
      headers: { "content-type": "application/json", "x-goog-api-key": apiKey },
      body: JSON.stringify({
        contents: [{ role: "user", parts: [{ text: prompt }] }],
        generationConfig: {
          maxOutputTokens: MAX_OUTPUT_TOKENS,
          responseMimeType: "application/json",
          responseSchema: {
            type: "OBJECT",
            properties: {
              steps: {
                type: "ARRAY",
                items: {
                  type: "OBJECT",
                  properties: {
                    title: { type: "STRING" },
                    status: { type: "STRING", enum: [...STATUSES] },
                    duration: { type: "STRING" },
                  },
                  required: ["title", "status", "duration"],
                },
              },
            },
            required: ["steps"],
          },
        },
      }),
    },
  );
  if (!res.ok) throw new Error(`gemini ${res.status}: ${(await res.text()).slice(0, 300)}`);
  const body = await res.json();
  const parts: { text?: string }[] = body.candidates?.[0]?.content?.parts ?? [];
  return {
    text: parts.map((p) => p.text ?? "").join(""),
    inputTokens: body.usageMetadata?.promptTokenCount ?? 0,
    outputTokens: body.usageMetadata?.candidatesTokenCount ?? 0,
  };
}

async function callAnthropic(prompt: string): Promise<ModelResult> {
  const apiKey = Deno.env.get("ANTHROPIC_API_KEY");
  if (!apiKey) throw new Error("ANTHROPIC_API_KEY is not set");
  const res = await fetch("https://api.anthropic.com/v1/messages", {
    method: "POST",
    headers: { "content-type": "application/json", "x-api-key": apiKey, "anthropic-version": "2023-06-01" },
    body: JSON.stringify({
      model: Deno.env.get("ANTHROPIC_MODEL") ?? "claude-haiku-5-5",
      max_tokens: MAX_OUTPUT_TOKENS,
      system: "Reply with a single JSON object and nothing else.",
      messages: [{ role: "user", content: prompt }],
    }),
  });
  if (!res.ok) throw new Error(`anthropic ${res.status}: ${(await res.text()).slice(0, 300)}`);
  const body = await res.json();
  const blocks: { type?: string; text?: string }[] = body.content ?? [];
  return {
    text: blocks.filter((b) => b.type === "text").map((b) => b.text ?? "").join(""),
    inputTokens: body.usage?.input_tokens ?? 0,
    outputTokens: body.usage?.output_tokens ?? 0,
  };
}

Deno.serve(async (req) => {
  const cors = corsHeadersFor(req.headers.get("Origin"), ALLOWED_ORIGINS);
  const json = jsonResponder(cors);
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
  if (req.method !== "POST") return json(405, { error: "Method not allowed" });

  try {
    const admin = createAdminClient();
    const user = await authenticate(req, admin);
    const request = parsePathRequest(await readJson(req, 8 * 1024));
    await assertWithinQuota(admin, user.id);

    const prompt = buildPrompt(request);
    const provider = Deno.env.get("DEFAULT_PROVIDER") === "anthropic" ? "anthropic" : "gemini";

    let result: ModelResult;
    try {
      result = provider === "anthropic" ? await callAnthropic(prompt) : await callGemini(prompt);
    } catch (err) {
      console.error("learning-path model call failed", err);
      throw new HttpError(503, "The AI model is busy right now. Please try again in a few moments.");
    }

    // Count the tokens even if the answer turns out to be unusable.
    await recordUsage(admin, {
      userId: user.id,
      subject: "learning-path",
      inputTokens: result.inputTokens || estimateTokens(prompt),
      outputTokens: result.outputTokens || estimateTokens(result.text),
    });

    const steps = parseSteps(result.text);
    if (!steps) {
      console.error("learning-path: unusable model output", result.text.slice(0, 300));
      throw new HttpError(503, "Couldn't build a learning path this time. Please try again.");
    }
    return json(200, { steps });
  } catch (error) {
    if (error instanceof HttpError) return json(error.status, { error: error.message });
    console.error("learning-path failed", error);
    return json(500, { error: GENERIC_ERROR });
  }
});
