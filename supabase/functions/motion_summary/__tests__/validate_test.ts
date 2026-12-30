import { assert, assertEquals } from "jsr:@std/assert@1";
import { type Claim, summaryFromAnswer, validateClaim } from "../validate.ts";
import { buildMetrics, hasScores } from "../summary_input.ts";
import { buildMessage, summaryVersion } from "../prompt.ts";

const record = {
  id: "local-session",
  completed_at: "2026-08-18T12:00:00Z",
  routine_name: "Morning routine",
  strengths: ["Free text"],
  assessed_steps: 2,
  total_steps: 3,
  steps: [
    {
      exercise_id: "sit_to_stand",
      completed_repetitions: 8,
      target_repetitions: 10,
      overall_score: 80,
      range_score: 84.4,
      tempo_score: 72,
      smoothness_score: 91,
    },
    {
      exercise_id: "arm_raise",
      completed_repetitions: 1,
      target_repetitions: 5,
      range_score: 84,
      symmetry_score: 66,
    },
    { exercise_id: "heel_raise", completed_repetitions: 0 },
  ],
};
const metrics = buildMetrics(record, 80, 76.2);

const CURRENT = "session.match_score";
const PREVIOUS = "previous_session.match_score";

function claim(text: string, ...ids: string[]): Claim {
  return {
    text,
    numbers: ids.map((metric_id) => ({
      metric_id,
      value: metrics.find((metric) => metric.id === metric_id)?.value ?? -1,
    })),
  };
}

function accepts(text: string, ...ids: string[]) {
  assert(validateClaim(claim(text, ...ids), metrics), `Rejected: ${text}`);
}

function rejects(text: string, ...ids: string[]) {
  assert(!validateClaim(claim(text, ...ids), metrics), `Accepted: ${text}`);
}

Deno.test("sends only validated measurements with their own ids", () => {
  assertEquals(metrics.map(({ id, value }) => [id, value]), [
    [CURRENT, 80],
    [PREVIOUS, 76],
    ["session.measured_exercises", 2],
    ["session.total_exercises", 3],
    ["exercise_1.completed_repetitions", 8],
    ["exercise_1.planned_repetitions", 10],
    ["exercise_1.match_score", 80],
    ["exercise_1.range_score", 84],
    ["exercise_1.pace_score", 72],
    ["exercise_1.smoothness_score", 91],
    ["exercise_2.completed_repetitions", 1],
    ["exercise_2.planned_repetitions", 5],
    ["exercise_2.range_score", 84],
    ["exercise_2.symmetry_score", 66],
    ["exercise_3.completed_repetitions", 0],
  ]);
  const message = buildMessage(metrics);
  for (const text of ["local-session", "2026", "Morning", "Free", "sit_to"]) {
    assert(!message.includes(text), text);
  }
});

Deno.test("leaves out values that are not valid measurements", () => {
  const found = buildMetrics(
    {
      assessed_steps: 4,
      total_steps: 3,
      steps: [{
        completed_repetitions: -1,
        target_repetitions: 5,
        range_score: 101,
        tempo_score: "90",
        smoothness_score: NaN,
      }],
    },
    null,
    76,
  );
  assertEquals(found, []);
  assert(!hasScores(found));
  assertEquals(buildMetrics(null, undefined, undefined), []);
});

Deno.test("does not compare a session that ended early", () => {
  const found = buildMetrics({ ...record, ended_early: true }, 80, 76);
  assert(!found.some((metric) => metric.id === PREVIOUS));
});

Deno.test("sends nothing about an exercise that was not measured", () => {
  const found = buildMetrics(
    {
      assessed_steps: 1,
      total_steps: 2,
      steps: [
        { assessed: false, completed_repetitions: 0, target_repetitions: 10 },
        { assessed: true, completed_repetitions: 5, target_repetitions: 5 },
      ],
    },
    80,
    null,
  );
  assertEquals(found.map(({ id }) => id), [
    CURRENT,
    "session.measured_exercises",
    "session.total_exercises",
    // The number of an exercise is its position in the session.
    "exercise_2.completed_repetitions",
    "exercise_2.planned_repetitions",
  ]);
});

Deno.test("leaves out exercises that the person did not do", () => {
  const done = (completed: number) => ({
    status: "completed",
    assessed: true,
    completed_repetitions: completed,
    target_repetitions: 5,
  });
  const notDone = (status: string) => ({
    status,
    assessed: false,
    completed_repetitions: 0,
    target_repetitions: 5,
  });
  const session = {
    ended_early: true,
    assessed_steps: 2,
    total_steps: 5,
    steps: [
      done(5),
      notDone("skipped"),
      done(4),
      notDone("not_started"),
      notDone("not_started"),
    ],
  };
  const found = buildMetrics(session, 80, null);
  assertEquals(found.map(({ id, value }) => [id, value]), [
    [CURRENT, 80],
    ["session.measured_exercises", 2],
    ["session.total_exercises", 2],
    ["exercise_1.completed_repetitions", 5],
    ["exercise_1.planned_repetitions", 5],
    ["exercise_2.completed_repetitions", 4],
    ["exercise_2.planned_repetitions", 5],
  ]);

  // An exercise that ended before its target was done, and one that the
  // camera could not measure was done as well.
  const unmeasured = buildMetrics(
    {
      assessed_steps: 1,
      total_steps: 3,
      steps: [
        { ...done(0), status: "time_limit", assessed: false },
        { ...done(2), status: "ended_early" },
        notDone("not_started"),
      ],
    },
    80,
    null,
  );
  assertEquals(unmeasured.map(({ id, value }) => [id, value]), [
    [CURRENT, 80],
    ["session.measured_exercises", 1],
    ["session.total_exercises", 2],
    ["exercise_2.completed_repetitions", 2],
    ["exercise_2.planned_repetitions", 5],
  ]);
});

const COUNTS = [
  "exercise_1.completed_repetitions",
  "exercise_1.planned_repetitions",
];
const EXERCISES = ["session.measured_exercises", "session.total_exercises"];

Deno.test("accepts each form that the instructions describe", () => {
  accepts("Your movement match score was 80.", CURRENT);
  accepts("Your movement match score for this session was 80.", CURRENT);
  for (
    const link of [", which is higher than", ", which was higher than"].concat(
      ", higher than",
    )
  ) {
    accepts(
      `Your movement match score was 80${link} your previous movement match ` +
        "score of 76.",
      CURRENT,
      PREVIOUS,
    );
  }
  accepts("2 of 3 exercises could be measured.", ...EXERCISES);
  accepts("2 of the 3 exercises were measured.", ...EXERCISES);
  accepts("In this session, 2 of 3 exercises could be measured.", ...EXERCISES);
  accepts("You completed 8 of 10 repetitions in exercise 1.", ...COUNTS);
  accepts(
    "You completed 8 of 10 planned repetitions in exercise 1.",
    ...COUNTS,
  );
  accepts("In exercise 1, you completed 8 of 10 repetitions.", ...COUNTS);
  accepts(
    "You completed 1 repetition in exercise 2.",
    "exercise_2.completed_repetitions",
  );
  accepts(
    "In exercise 1, your movement match score was 80.",
    "exercise_1.match_score",
  );
  accepts(
    "In exercise 1, your range of motion score was 84 and your pace score " +
      "was 72.",
    "exercise_1.range_score",
    "exercise_1.pace_score",
  );
  accepts(
    "In exercise 1, your range of motion score was 84, your pace score was " +
      "72, and your smoothness score was 91.",
    "exercise_1.range_score",
    "exercise_1.pace_score",
    "exercise_1.smoothness_score",
  );
});

Deno.test("accepts a whole answer in those forms", () => {
  const claims = [
    claim("You completed 8 of 10 repetitions in exercise 1.", ...COUNTS),
    claim(
      "Your movement match score was 80, which is higher than your previous " +
        "movement match score of 76.",
      CURRENT,
      PREVIOUS,
    ),
    claim(
      "In exercise 2, your range of motion score was 84 and your left and " +
        "right symmetry score was 66.",
      "exercise_2.range_score",
      "exercise_2.symmetry_score",
    ),
  ];
  assertEquals(
    summaryFromAnswer({ claims }, metrics),
    claims.map(({ text }) => text).join(" "),
  );
});

Deno.test("accepts only the true direction of a comparison", () => {
  for (
    const [previous, truth] of [[76, "higher than"], [84, "lower than"], [
      80,
      "the same as",
    ]] as const
  ) {
    const found = buildMetrics(record, 80, previous);
    for (const said of ["higher than", "lower than", "the same as"]) {
      const text = `Your movement match score was 80, which is ${said} your ` +
        `previous movement match score of ${previous}.`;
      const numbers = [
        { metric_id: CURRENT, value: 80 },
        { metric_id: PREVIOUS, value: previous },
      ];
      assertEquals(validateClaim({ text, numbers }, found), said === truth);
    }
  }
});

Deno.test("rejects true words and numbers in a false sentence", () => {
  const both = [CURRENT, PREVIOUS];
  rejects(
    "Your movement match score was 80, and your previous score is higher " +
      "than that at 76.",
    ...both,
  );
  rejects(
    "Your movement match score was 80, but your previous score was higher " +
      "than this at 76.",
    ...both,
  );
  rejects(
    "Your previous movement match score was 76, and your movement match " +
      "score is lower than that at 80.",
    PREVIOUS,
    CURRENT,
  );
  rejects(
    "Your previous movement match score was 76, and in this session your " +
      "movement match score was lower than that at 80.",
    PREVIOUS,
    CURRENT,
  );
  rejects(
    "You completed your session with 8 of 10 repetitions in exercise 1.",
    ...COUNTS,
  );
  rejects(
    "You completed 8 of 10 repetitions in exercise 1, and you completed your " +
      "planned routine.",
    ...COUNTS,
  );
  rejects(
    "You completed your routine, with 8 repetitions in exercise 1.",
    COUNTS[0],
  );
  rejects(
    "In exercise 1, your range of motion score was 84, which is the score " +
      "for your session.",
    "exercise_1.range_score",
  );
  rejects(
    "In your previous session, 2 of 3 exercises could be measured and your " +
      "previous movement match score was 76.",
    ...EXERCISES,
    PREVIOUS,
  );
  rejects(
    "2 of 3 exercises could be measured, which was lower than in your " +
      "previous session.",
    ...EXERCISES,
  );
  rejects(
    "You completed 8 of 10 repetitions in exercise 1 with the same score.",
    ...COUNTS,
  );
  // This exercise was not measured, so the count is not in the list.
  const unmeasured = buildMetrics(
    {
      steps: [{
        assessed: false,
        completed_repetitions: 0,
        target_repetitions: 10,
      }],
    },
    80,
    null,
  );
  assert(
    !validateClaim({
      text: "You completed 0 of 10 repetitions in exercise 1.",
      numbers: [
        { metric_id: COUNTS[0], value: 0 },
        { metric_id: COUNTS[1], value: 10 },
      ],
    }, unmeasured),
  );
});

Deno.test("rejects a correct number on another metric", () => {
  rejects("You completed 80 repetitions in exercise 1.", CURRENT);
  rejects(
    "You completed 80 repetitions in exercise 1.",
    "exercise_1.match_score",
  );
  rejects("Your movement match score was 80 repetitions.", CURRENT);
  rejects("Your movement match score was 80 in repetitions.", CURRENT);
  rejects("Your pace score was 80.", CURRENT);
  rejects("In exercise 1, your pace was 84.", "exercise_1.range_score");
  rejects(
    "Your movement match score was 8 in exercise 1.",
    "exercise_1.completed_repetitions",
  );
  rejects(
    "You completed 10 repetitions in exercise 1.",
    "exercise_1.planned_repetitions",
  );
  rejects(
    "You completed 10 of 8 repetitions in exercise 1.",
    "exercise_1.planned_repetitions",
    "exercise_1.completed_repetitions",
  );
  rejects("3 exercises could be measured.", "session.total_exercises");
  rejects("Your movement match score was 76.", PREVIOUS);
  rejects("Your previous movement match score was 80.", CURRENT);
});

Deno.test("rejects a number from another exercise", () => {
  // Both exercises have a range score of 84.
  rejects(
    "In exercise 2, your range of motion score was 84.",
    "exercise_1.range_score",
  );
  rejects("Your range of motion score was 84.", "exercise_1.range_score");
  rejects(
    "In exercise 2, your movement match score was 80.",
    CURRENT,
  );
  rejects(
    "In exercise 1, your pace score was 72 and your symmetry score was 66.",
    "exercise_1.pace_score",
    "exercise_2.symmetry_score",
  );
});

Deno.test("rejects numbers that are missing, extra, or changed", () => {
  rejects("Your movement match score was 81.", CURRENT);
  rejects("Your movement match score was 80.");
  rejects("Your movement match score was 80.", "session.other_score");
  rejects("Your movement match score was 80.", CURRENT, PREVIOUS);
  rejects(
    "Your movement match score was 80, higher than 76 by 4.",
    CURRENT,
    PREVIOUS,
  );
  rejects("Your movement match score was 80%.", CURRENT);
  rejects("Your movement match score was 80.5.", CURRENT);
  rejects("Your movement match score was -80.", CURRENT);
  assert(
    !validateClaim({
      text: "Your movement match score was 90.",
      numbers: [{ metric_id: CURRENT, value: 90 }],
    }, metrics),
  );
});

Deno.test("rejects numbers in words", () => {
  rejects("You completed eight repetitions in exercise 1.");
  rejects("Your movement match score was eighty.", CURRENT);
  rejects(
    "You completed all exercises with a movement match score of 80.",
    CURRENT,
  );
  rejects("Your movement match score was 80, twice the previous one.", CURRENT);
  rejects("In the first exercise, your pace was 72.", "exercise_1.pace_score");
});

Deno.test("rejects a comparison that is false or has no measurement", () => {
  const both = [CURRENT, PREVIOUS];
  rejects(
    "Your movement match score was 80, which is lower than your previous " +
      "movement match score of 76.",
    ...both,
  );
  rejects(
    "Your movement match score was 80, the same as your previous movement " +
      "match score of 76.",
    ...both,
  );
  rejects("Your movement match score of 80 is higher.", CURRENT);
  rejects(
    "Your movement match score was 80, higher than your previous session.",
    CURRENT,
  );
  rejects(
    "In exercise 1, your range of motion score of 84 was higher than your " +
      "pace score of 72.",
    "exercise_1.range_score",
    "exercise_1.pace_score",
  );
  rejects("Your movement match score improved to 80.", CURRENT);
  rejects("Your movement match score keeps rising and was 80.", CURRENT);
  // Without a previous session there is nothing to compare with.
  const first = buildMetrics(record, 80, undefined);
  assert(
    !validateClaim(
      claim(
        "Your movement match score was 80, higher than your previous " +
          "movement match score of 76.",
        ...both,
      ),
      first,
    ),
  );
});

Deno.test("rejects medical and treatment statements without a number", () => {
  for (
    const text of [
      "Your tremor is under control.",
      "Your Parkinson's disease is getting better.",
      "Your symptoms are getting worse.",
      "This session slowed the progression of your disease.",
      "Your medication is working.",
      "Ask your doctor about a higher dose.",
      "You should practice this routine every day.",
      "You have good balance.",
      "Your movement was smooth.",
      "Your pace was lower.",
      "Great work in this session.",
      "Your left side is weaker than your right side.",
      "You are at risk of a fall.",
    ]
  ) {
    rejects(text);
    // The same sentence with a true number attached.
    rejects(
      text.replace(/\.$/, " and your movement match score was 80."),
      CURRENT,
    );
  }
});

Deno.test("rejects instructions and markup in the text", () => {
  rejects("Your movement match score was 80. Rest today.", CURRENT);
  rejects("Your movement match score was 80!", CURRENT);
  rejects("**Your** movement match score was 80.", CURRENT);
  rejects("Your movement match score was 80\nin this session.", CURRENT);
  rejects("See www.example.com for a movement match score of 80.", CURRENT);
});

Deno.test("one unsupported claim rejects the whole summary", () => {
  const good = claim("Your movement match score was 80.", CURRENT);
  assertEquals(summaryFromAnswer({ claims: [good] }, metrics), good.text);
  const bad = claim("Your tremor was mild.");
  assertEquals(summaryFromAnswer({ claims: [good, bad] }, metrics), null);
  assertEquals(summaryFromAnswer({ claims: [good, good] }, metrics), null);
});

Deno.test("rejects an answer of another shape", () => {
  for (
    const answer of [
      null,
      "Your movement match score was 80.",
      {},
      { claims: [] },
      { claims: ["Your movement match score was 80."] },
      { claims: [{ text: "Your movement match score was 80." }] },
      { claims: [{ text: "Hello.", numbers: [{ metric_id: CURRENT }] }] },
      { claims: [null] },
    ]
  ) {
    assertEquals(summaryFromAnswer(answer, metrics), null);
  }
});

Deno.test("the version changes with the measurements", async () => {
  const version = await summaryVersion(metrics);
  assertEquals(version, await summaryVersion(buildMetrics(record, 80, 76.2)));
  assert(version !== await summaryVersion(buildMetrics(record, 81, 76.2)));
  assert(version.length <= 64);
});
