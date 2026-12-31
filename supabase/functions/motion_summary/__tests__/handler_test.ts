import { assertEquals } from "jsr:@std/assert@1";
import {
  type Caller,
  consentVersion,
  handleSummaryRequest,
  type SummaryDependencies,
} from "../handler.ts";

const consenting: Caller = {
  id: "owner",
  user_metadata: { consent: { ai_summary_consent_version: consentVersion } },
};
const withdrawn: Caller = {
  id: "owner",
  user_metadata: { consent: {} },
};
const goodAnswer = {
  claims: [{
    text: "Your match score was 80.",
    numbers: [{ metric_id: "session.match_score", value: 80 }],
  }],
};

/// A stand-in for the database and the model that counts what was used.
class Fake implements SummaryDependencies {
  isConfigured = true;
  callers: (Caller | null)[] = [consenting];
  answer: unknown = goodAnswer;
  row = {
    record: { steps: [] } as Record<string, unknown>,
    overall_score: 80 as unknown,
    completed_at: "2026-12-29T10:00:00Z",
    routine_id: "routine",
    engine_version: "1",
    llm_summary: null as string | null,
    llm_summary_version: null as string | null,
  };
  allowsAttempt = true;
  generated = 0;
  discarded = 0;

  caller(_token: string) {
    return Promise.resolve(
      this.callers.length > 1 ? this.callers.shift()! : this.callers[0],
    );
  }
  session(sessionId: string, userId: string) {
    return Promise.resolve(
      sessionId === "session" && userId === "owner" ? this.row : null,
    );
  }
  previousScore() {
    return Promise.resolve(undefined);
  }
  discard() {
    this.discarded++;
    this.row.llm_summary = null;
    this.row.llm_summary_version = null;
    return Promise.resolve();
  }
  claimAttempt() {
    return Promise.resolve(this.allowsAttempt);
  }
  generate() {
    this.generated++;
    if (this.answer instanceof Error) return Promise.reject(this.answer);
    return Promise.resolve(
      this.answer === null ? null : { answer: this.answer, model: "fake" },
    );
  }
  save(
    _session: string,
    _user: string,
    summary: { text: string; version: string },
  ) {
    this.row.llm_summary = summary.text;
    this.row.llm_summary_version = summary.version;
    return Promise.resolve();
  }
}

async function ask(fake: Fake, body: unknown = { session_id: "session" }) {
  const response = await handleSummaryRequest(
    new Request("http://localhost", {
      method: "POST",
      headers: { Authorization: "Bearer token" },
      body: JSON.stringify(body),
    }),
    fake,
  );
  return { status: response.status, body: await response.json() };
}

Deno.test("writes, stores, and reuses a summary", async () => {
  const fake = new Fake();
  const first = await ask(fake);
  assertEquals(first.body.summary, "Your match score was 80.");
  assertEquals(first.body.cached, false);
  const second = await ask(fake);
  assertEquals(second.body, { ...first.body, cached: true });
  assertEquals(fake.generated, 1);
});

Deno.test("does not show a stored text of an older version", async () => {
  const fake = new Fake();
  fake.row.llm_summary = "Your tremor is improving.";
  fake.answer = null;
  assertEquals((await ask(fake)).body, { summary: null });
  assertEquals([fake.discarded, fake.row.llm_summary], [1, null]);
});

Deno.test("writes the text again when the measurements changed", async () => {
  const fake = new Fake();
  await ask(fake);
  fake.row.overall_score = 70;
  // The fake answer still says 80, so nothing may be shown.
  assertEquals((await ask(fake)).body, { summary: null });
  assertEquals(fake.row.llm_summary, null);
});

Deno.test("checks consent for every request, also for stored text", async () => {
  const fake = new Fake();
  await ask(fake);
  fake.callers = [withdrawn];
  assertEquals(await ask(fake), {
    status: 403,
    body: { error: "consent_required" },
  });
  assertEquals(fake.generated, 1);
});

Deno.test("asks again when the consent is for an earlier version", async () => {
  const fake = new Fake();
  fake.callers = [{
    ...consenting,
    user_metadata: { consent: { ai_summary_consent_version: "2026-07-18" } },
  }];
  assertEquals((await ask(fake)).status, 403);
  assertEquals(fake.generated, 0);
});

Deno.test("drops the text when consent ends while it is written", async () => {
  const fake = new Fake();
  fake.callers = [consenting, withdrawn];
  assertEquals((await ask(fake)).status, 403);
  assertEquals([fake.generated, fake.row.llm_summary], [1, null]);
});

Deno.test("returns no text when the answer cannot be trusted", async () => {
  for (
    const answer of [
      null,
      new Error("offline"),
      "text",
      {
        claims: [{
          text: "You completed 80 repetitions.",
          numbers: [{ metric_id: "session.match_score", value: 80 }],
        }],
      },
      { claims: [{ text: "Your symptoms are better.", numbers: [] }] },
    ]
  ) {
    const fake = new Fake();
    fake.answer = answer;
    assertEquals((await ask(fake)).body, { summary: null });
    assertEquals(fake.row.llm_summary, null);
  }
});

Deno.test("does not call the model without a score, quota, or key", async () => {
  const noScore = new Fake();
  noScore.row.overall_score = null;
  const noQuota = new Fake();
  noQuota.allowsAttempt = false;
  const noKey = new Fake();
  noKey.isConfigured = false;
  for (const fake of [noScore, noQuota, noKey]) {
    const { status, body } = await ask(fake);
    assertEquals([status, body.summary, fake.generated], [200, null, 0]);
  }
});

Deno.test("rejects other callers and other people's sessions", async () => {
  const unknown = new Fake();
  unknown.callers = [null];
  assertEquals((await ask(unknown)).status, 401);
  const anonymous = new Fake();
  anonymous.callers = [{ ...consenting, is_anonymous: true }];
  assertEquals((await ask(anonymous)).status, 403);
  const other = new Fake();
  other.callers = [{ ...consenting, id: "someone" }];
  assertEquals((await ask(other)).status, 404);
  for (const body of [{}, { session_id: "" }, { session_id: 4 }, null]) {
    assertEquals((await ask(new Fake(), body)).status, 400);
  }
});
