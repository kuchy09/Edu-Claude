// Monthly AI token allowance, shared by every function that calls a paid model.
import type { SupabaseClient } from "npm:@supabase/supabase-js@2.39.3";
import { GENERIC_ERROR, HttpError } from "./http.ts";

/** Throws 429 if the user is over their allowance, 503 if it cannot be checked (fails closed). */
export async function assertWithinQuota(admin: SupabaseClient, userId: string): Promise<void> {
  const { data, error } = await admin.rpc("check_tutor_quota", { p_user_id: userId });
  const q = Array.isArray(data) ? data[0] : null;
  if (error || !q) {
    console.error("check_tutor_quota failed", error);
    throw new HttpError(503, "Could not verify your usage right now. Please try again shortly.");
  }
  if (q.is_over_limit) {
    throw new HttpError(
      429,
      `Monthly token quota exceeded (Free tier: ${Number(q.tokens_limit).toLocaleString("en-US")} tokens).`,
    );
  }
}

export async function recordUsage(
  admin: SupabaseClient,
  row: { userId: string; subject: string; inputTokens: number; outputTokens: number },
): Promise<void> {
  const input = Math.max(0, Math.round(row.inputTokens));
  const output = Math.max(0, Math.round(row.outputTokens));
  if (input + output === 0) return;
  const { error } = await admin.from("ai_tutor_usage").insert({
    user_id: row.userId,
    subject: row.subject,
    input_tokens: input,
    output_tokens: output,
    total_tokens: input + output,
  });
  if (error) console.error("recording usage failed", error);
}

/** Rough token estimate (~4 chars/token), used when the provider reports no usage. */
export function estimateTokens(text: string): number {
  return Math.ceil(text.length / 4);
}

export { GENERIC_ERROR };
