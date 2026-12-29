// Writes a short plain-language summary of one Motion Coach session.
//
// The measurements remain the source of truth. The model only puts numbers
// from the session into sentences, and validate.ts rejects any sentence that
// its measurement does not support. The app shows its own text when there is
// no summary. handler.ts holds the rules, and this file connects them to the
// database and the model.
//
// Apply supabase/schema.sql first, then deploy with JWT verification on, which
// is the default:
//   supabase functions deploy motion_summary
// Secrets:
//   supabase secrets set ANTHROPIC_API_KEY=...

import { createClient } from "jsr:@supabase/supabase-js@2";
import Anthropic from "npm:@anthropic-ai/sdk";
import { handleSummaryRequest, type SummaryDependencies } from "./handler.ts";
import { ANSWER_SCHEMA, buildMessage, SYSTEM_PROMPT } from "./prompt.ts";

const MODEL = "claude-opus-5";
const MAX_ATTEMPTS_PER_SESSION = 3;

Deno.serve((req) => handleSummaryRequest(req, dependencies()));

function dependencies(): SummaryDependencies {
  const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
  // The caller is resolved with the anon key. The privileged client reads and
  // writes only rows of the account that this returned.
  const auth = createClient(supabaseUrl, Deno.env.get("SUPABASE_ANON_KEY")!);
  const admin = createClient(
    supabaseUrl,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  );
  const apiKey = Deno.env.get("ANTHROPIC_API_KEY");

  return {
    isConfigured: Boolean(apiKey),

    async caller(token) {
      const { data, error } = await auth.auth.getUser(token);
      return error ? null : data.user;
    },

    async session(sessionId, userId) {
      const { data, error } = await admin
        .from("motion_sessions")
        .select(
          "record, overall_score, completed_at, routine_id, engine_version, " +
            "llm_summary, llm_summary_version",
        )
        .eq("id", sessionId)
        .eq("user_id", userId)
        .maybeSingle();
      if (error) throw error;
      // The column list is built from two strings, so its type is not inferred.
      return data as unknown as Awaited<
        ReturnType<SummaryDependencies["session"]>
      >;
    },

    async previousScore(row, userId) {
      const { data, error } = await admin
        .from("motion_sessions")
        .select("overall_score")
        .eq("user_id", userId)
        .eq("routine_id", row.routine_id)
        .eq("engine_version", row.engine_version)
        .is("record->>ended_early", null)
        .not("overall_score", "is", null)
        .lt("completed_at", row.completed_at)
        .order("completed_at", { ascending: false })
        .limit(1)
        .maybeSingle();
      if (error) throw error;
      return data?.overall_score;
    },

    async discard(sessionId, userId) {
      await admin
        .from("motion_sessions")
        .update({
          llm_summary: null,
          llm_summary_model: null,
          llm_summary_version: null,
          llm_summary_generated_at: null,
          llm_summary_attempts: 0,
        })
        .eq("id", sessionId)
        .eq("user_id", userId);
    },

    async claimAttempt(sessionId, userId) {
      const { data, error } = await admin.rpc("claim_motion_summary_attempt", {
        p_session_id: sessionId,
        p_user_id: userId,
        p_max_attempts: MAX_ATTEMPTS_PER_SESSION,
      });
      return !error && data === true;
    },

    async generate(metrics) {
      const anthropic = new Anthropic({
        apiKey,
        maxRetries: 0,
        timeout: 30_000,
      });
      const response = await anthropic.beta.messages.create({
        model: MODEL,
        max_tokens: 4096,
        output_config: {
          effort: "low",
          format: { type: "json_schema", schema: ANSWER_SCHEMA },
        },
        betas: ["server-side-fallback-2026-07-01"],
        fallbacks: "default",
        system: SYSTEM_PROMPT,
        messages: [{ role: "user", content: buildMessage(metrics) }],
      });
      // A refusal or a cut-off answer has another stop reason.
      if (response.stop_reason !== "end_turn") return null;
      const text = response.content.findLast((block) => block.type === "text");
      if (!text) return null;
      // A server-side fallback may have answered, so record the model that
      // actually wrote the text.
      return { answer: JSON.parse(text.text), model: response.model };
    },

    async save(sessionId, userId, summary) {
      await admin
        .from("motion_sessions")
        .update({
          llm_summary: summary.text,
          llm_summary_model: summary.model,
          llm_summary_version: summary.version,
          llm_summary_generated_at: new Date().toISOString(),
        })
        .eq("id", sessionId)
        .eq("user_id", userId);
    },
  };
}
