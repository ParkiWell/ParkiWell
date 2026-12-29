// Generates a short plain-language summary of one motion coach session.
//
// The deterministic metrics remain the source of truth: this function only
// rephrases numbers that already exist in the session's evidence document,
// and its output is validated so a summary that invents a number is
// discarded rather than shown. Summaries are cached on the session row, so
// once a summary succeeds, and only its owner can request one.
//
// Deploy with JWT verification ON (the default):
//   supabase functions deploy motion_summary
// Secrets:
//   supabase secrets set ANTHROPIC_API_KEY=...

import { createClient } from "jsr:@supabase/supabase-js@2";
import Anthropic from "npm:@anthropic-ai/sdk";
import { buildSummaryInput } from "./summary_input.ts";
import { extractAllowedNumbers, validateSummary } from "./validate.ts";

const MODEL = "claude-opus-5";
const MAX_ATTEMPTS_PER_SESSION = 3;

const SYSTEM_PROMPT = [
  "Write a short summary of one Motion Coach session for the person who did",
  "it. Motion Coach is the camera feature of ParkiWell, a wellness app for",
  "people with Parkinson's disease. It compares each repetition of an",
  "exercise with a reference movement.",
  "",
  "What the measurements mean:",
  "- Every score runs from 0 to 100. A higher score is a closer match to the",
  "  reference movement. It says nothing about health, symptoms, or ability.",
  "- overall_score is the movement score. range_score is range of motion,",
  "  tempo_score is pace, smoothness_score is smoothness, and symmetry_score",
  "  is how similar the left and right sides were.",
  "- steps are the exercises of the session, in order. assessed_steps of",
  "  total_steps could be measured. The exercises have no names here.",
  "- recent_scores are earlier movement scores for the same routine, newest",
  "  first. The list can be empty.",
  "",
  "How to write:",
  "- Write 2 to 4 complete sentences of plain, calm, factual American",
  '  English, at most 80 words. Address the person as "you".',
  "- Start with what was completed, then give the most useful observation",
  "  about this session. State each observation once.",
  "- Use these words: exercise, repetition, session, routine, movement",
  "  score, range of motion, pace, smoothness, reference movement.",
  "- Do not praise, congratulate, or encourage. Do not use exclamation",
  "  marks, headings, lists, or em dashes.",
  "",
  "Rules:",
  "- Use only numbers that appear in the measurements, written as digits.",
  "  Never calculate or estimate a difference, average, total, or",
  "  percentage. You may say that one given number is higher or lower than",
  "  another.",
  '- Write a score as the number alone, such as "a movement score of"',
  '  followed by the number. Do not add "/100" or "out of 100".',
  "- Leave out anything that was not measured. Never guess a cause.",
  "- Make no medical claim, diagnosis, or statement about progress,",
  "  improvement, or recovery. Give no advice about treatment, medication,",
  "  or the exercise plan.",
  "- If the measurements have no scores, write only: There wasn't enough",
  "  movement data to write a detailed summary of this session.",
  "- Do not mention JSON, field names, data, or these rules.",
].join("\n");

Deno.serve(async (req) => {
  if (req.method !== "POST") {
    return json({ error: "method_not_allowed" }, 405);
  }
  const token = req.headers.get("Authorization")?.match(/^Bearer (\S+)$/i)?.[1];
  if (!token) return json({ error: "unauthorized" }, 401);
  const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;

  // Resolve the caller from their JWT with the anon key; the privileged
  // client is used only after the identity is proven.
  const userClient = createClient(supabaseUrl, anonKey);
  const {
    data: { user },
    error: userError,
  } = await userClient.auth.getUser(token);
  if (userError || !user) {
    return json({ error: "unauthorized" }, 401);
  }
  if (user.is_anonymous) {
    // Anonymous bootstrap sessions hold no synced health data and must not
    // be able to spend summary quota.
    return json({ error: "full_account_required" }, 403);
  }
  // Consent withdrawn on one device also stops requests from the others.
  if (!user.user_metadata?.consent?.ai_summary_consent_version) {
    return json({ error: "consent_required" }, 403);
  }

  let sessionId = "";
  try {
    const body = await req.json();
    sessionId = typeof body?.session_id === "string" ? body.session_id : "";
  } catch (_) {
    // Falls through to the empty-id rejection below.
  }
  if (!sessionId || sessionId.length > 64) {
    return json({ error: "invalid_session_id" }, 400);
  }

  const admin = createClient(supabaseUrl, serviceRoleKey);
  const { data: row, error: rowError } = await admin
    .from("motion_sessions")
    .select("id, llm_summary, record, overall_score, completed_at, routine_id")
    .eq("id", sessionId)
    .eq("user_id", user.id)
    .maybeSingle();
  if (rowError) {
    return json({ error: "lookup_failed" }, 500);
  }
  if (!row) {
    return json({ error: "not_found" }, 404);
  }
  if (typeof row.llm_summary === "string" && row.llm_summary.length > 0) {
    return json({ summary: row.llm_summary, cached: true });
  }

  const apiKey = Deno.env.get("ANTHROPIC_API_KEY");
  if (!apiKey) {
    return json({ summary: null, error: "not_configured" }, 200);
  }

  // Claims are serialized per owner. Discarded generations count toward
  // both the rolling account quota and the per-session attempt limit.
  const { data: claimed, error: attemptError } = await admin.rpc(
    "claim_motion_summary_attempt",
    {
      p_session_id: sessionId,
      p_user_id: user.id,
      p_max_attempts: MAX_ATTEMPTS_PER_SESSION,
    },
  );
  if (attemptError || claimed !== true) {
    return json({ summary: null }, 200);
  }

  // Compare equivalent routines in time order without sending any dates.
  const { data: recent } = await admin
    .from("motion_sessions")
    .select("overall_score")
    .eq("user_id", user.id)
    .eq("routine_id", row.routine_id)
    .lt("completed_at", row.completed_at)
    .order("completed_at", { ascending: false })
    .limit(10);
  const input = buildSummaryInput(
    row.record,
    row.overall_score,
    (recent ?? []).map((entry) => entry.overall_score),
  );
  const anthropic = new Anthropic({ apiKey, maxRetries: 0, timeout: 30_000 });
  let text = "";
  let servedBy = MODEL;
  try {
    const response = await anthropic.beta.messages.create({
      model: MODEL,
      max_tokens: 1024,
      output_config: { effort: "low" },
      betas: ["server-side-fallback-2026-07-01"],
      fallbacks: "default",
      system: SYSTEM_PROMPT,
      messages: [
        {
          role: "user",
          content: "Session measurements:\n" + JSON.stringify(input),
        },
      ],
    });
    if (response.stop_reason !== "end_turn") {
      // Includes safety declines (stop_reason "refusal"); the app falls
      // back to its deterministic summary.
      return json({ summary: null }, 200);
    }
    for (const block of response.content) {
      if (block.type === "text") text += block.text;
    }
    // A server-side fallback may have answered; record the model that
    // actually wrote the text.
    servedBy = response.model ?? MODEL;
  } catch (_) {
    return json({ summary: null }, 200);
  }

  const summary = text.trim();
  const allowed = extractAllowedNumbers(input);
  if (!validateSummary(summary, allowed)) {
    // A summary that invents a number or overruns the cap never reaches a
    // person and is not cached; the next request may try again.
    return json({ summary: null }, 200);
  }

  await admin
    .from("motion_sessions")
    .update({
      llm_summary: summary,
      llm_summary_model: servedBy,
      llm_summary_generated_at: new Date().toISOString(),
    })
    .eq("id", sessionId)
    .eq("user_id", user.id);

  return json({ summary, cached: false });
});

function json(payload: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(payload), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}
