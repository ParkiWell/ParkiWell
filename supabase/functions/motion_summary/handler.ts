// Decides who may have a summary and whether a stored or new one can be shown.
//
// The database and the model are passed in, so the rules here can be tested
// without either.

import { summaryVersion } from "./prompt.ts";
import { buildMetrics, hasScores, type Metric } from "./summary_input.ts";
import { summaryFromAnswer } from "./validate.ts";

export type Caller = {
  id: string;
  is_anonymous?: boolean;
  user_metadata?: { consent?: { ai_summary_consent_version?: unknown } };
};

export type SessionRow = {
  record: unknown;
  overall_score: unknown;
  completed_at: string;
  routine_id: string;
  engine_version: string;
  llm_summary: string | null;
  llm_summary_version: string | null;
};

export type SummaryDependencies = {
  /// The account behind a token, read from the auth server and not from the
  /// token, so that a withdrawn consent counts at once.
  caller(token: string): Promise<Caller | null>;
  /// Null when the session does not exist or belongs to someone else. Throws
  /// when the lookup fails.
  session(sessionId: string, userId: string): Promise<SessionRow | null>;
  /// The score of the last complete session of the same routine before this
  /// one that the same engine version scored.
  previousScore(row: SessionRow, userId: string): Promise<unknown>;
  /// Removes a stored summary that may no longer be shown.
  discard(sessionId: string, userId: string): Promise<void>;
  /// Whether the limits allow another attempt.
  claimAttempt(sessionId: string, userId: string): Promise<boolean>;
  /// The model's answer as parsed JSON, with the model that wrote it. Null
  /// when it declined or stopped early.
  generate(
    metrics: Metric[],
  ): Promise<{ answer: unknown; model: string } | null>;
  save(
    sessionId: string,
    userId: string,
    summary: { text: string; model: string; version: string },
  ): Promise<void>;
  /// False when no API key is set.
  isConfigured: boolean;
};

/// The oldest version of the consent that still covers what is sent to the
/// model. It is the date in `LegalAcceptance.version` of the app, and an app that
/// was not updated can only give an earlier one.
export const consentVersion = "2026-12-31";

function hasConsent(caller: Caller): boolean {
  const given = caller.user_metadata?.consent?.ai_summary_consent_version;
  return typeof given === "string" && given >= consentVersion;
}

export async function handleSummaryRequest(
  req: Request,
  deps: SummaryDependencies,
): Promise<Response> {
  if (req.method !== "POST") {
    return json({ error: "method_not_allowed" }, 405);
  }
  const token = req.headers.get("Authorization")?.match(/^Bearer (\S+)$/i)?.[1];
  if (!token) return json({ error: "unauthorized" }, 401);
  const caller = await deps.caller(token);
  if (!caller) return json({ error: "unauthorized" }, 401);
  if (caller.is_anonymous) {
    // Anonymous bootstrap sessions hold no synced health data and must not
    // be able to spend summary quota.
    return json({ error: "full_account_required" }, 403);
  }
  // Consent withdrawn on one device also stops requests from the others.
  if (!hasConsent(caller)) return json({ error: "consent_required" }, 403);

  let sessionId: unknown;
  try {
    sessionId = (await req.json())?.session_id;
  } catch (_) {
    // The check below rejects a body that is not JSON.
  }
  if (
    typeof sessionId !== "string" || sessionId.length === 0 ||
    sessionId.length > 64
  ) {
    return json({ error: "invalid_session_id" }, 400);
  }

  let row: SessionRow | null;
  let metrics: Metric[];
  try {
    row = await deps.session(sessionId, caller.id);
    if (!row) return json({ error: "not_found" }, 404);
    metrics = buildMetrics(
      row.record,
      row.overall_score,
      await deps.previousScore(row, caller.id),
    );
  } catch (_) {
    return json({ error: "lookup_failed" }, 500);
  }

  const version = await summaryVersion(metrics);
  if (row.llm_summary) {
    if (row.llm_summary_version === version) {
      return json({ summary: row.llm_summary, version, cached: true });
    }
    await deps.discard(sessionId, caller.id);
  }
  if (!hasScores(metrics)) return json({ summary: null });
  if (!deps.isConfigured) {
    return json({ summary: null, error: "not_configured" });
  }

  // Claims are serialized per owner. Discarded generations count toward both
  // the rolling account quota and the per-session attempt limit.
  if (!await deps.claimAttempt(sessionId, caller.id)) {
    return json({ summary: null });
  }

  let generated: Awaited<ReturnType<SummaryDependencies["generate"]>>;
  try {
    generated = await deps.generate(metrics);
  } catch (_) {
    return json({ summary: null });
  }
  const text = generated && summaryFromAnswer(generated.answer, metrics);
  if (!generated || !text) return json({ summary: null });

  // The model can take half a minute. A consent withdrawn in that time means
  // that the text is neither stored nor returned.
  const current = await deps.caller(token);
  if (!current || !hasConsent(current)) {
    return json({ error: "consent_required" }, 403);
  }

  await deps.save(sessionId, caller.id, {
    text,
    model: generated.model,
    version,
  });
  return json({ summary: text, version, cached: false });
}

function json(payload: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(payload), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}
