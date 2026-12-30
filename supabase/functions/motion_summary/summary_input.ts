// The measurements that one summary may use, each with its own identifier.
//
// The model receives this list and nothing else about a session. The
// validator reads the same list, so a statement can be checked against the
// measurement it claims to describe.

/// What a measurement counts or scores.
export type MetricKind =
  | "match_score"
  | "previous_match_score"
  | "range_score"
  | "pace_score"
  | "smoothness_score"
  | "symmetry_score"
  | "completed_repetitions"
  | "planned_repetitions"
  | "measured_exercises"
  | "total_exercises";

export type Metric = {
  id: string;
  kind: MetricKind;
  value: number;
  /// Position from 1 among the exercises that the person did, or null for a
  /// measurement of the whole session.
  exercise: number | null;
};

const MAX_EXERCISES = 10;

/// The statuses of an exercise that the person did not do. A record from an
/// earlier app version has no status.
const NOT_DONE: unknown[] = ["skipped", "not_started"];

const STEP_SCORES: [string, MetricKind][] = [
  ["overall_score", "match_score"],
  ["range_score", "range_score"],
  ["tempo_score", "pace_score"],
  ["smoothness_score", "smoothness_score"],
  ["symmetry_score", "symmetry_score"],
];

function object(value: unknown): Record<string, unknown> {
  return value && typeof value === "object" && !Array.isArray(value)
    ? value as Record<string, unknown>
    : {};
}

/// Scores are whole numbers here because the app shows them that way. A
/// comparison of two scores then agrees with the numbers on the screen.
function score(value: unknown): number | null {
  return typeof value === "number" && value >= 0 && value <= 100
    ? Math.round(value)
    : null;
}

function count(value: unknown): number | null {
  return typeof value === "number" && Number.isInteger(value) && value >= 0 &&
      value <= 100
    ? value
    : null;
}

/// Select the validated measurements of one session. Names, identifiers,
/// dates, and written feedback in the record are left out, and so is every
/// exercise that the person did not do.
///
/// `previousScore` is the score of the session before this one in the same
/// routine, or null when the two cannot be compared.
export function buildMetrics(
  record: unknown,
  overallScore: unknown,
  previousScore: unknown,
): Metric[] {
  const session = object(record);
  const metrics: Metric[] = [];
  const add = (
    id: string,
    kind: MetricKind,
    value: number | null,
    exercise: number | null = null,
  ) => {
    if (value !== null) metrics.push({ id, kind, value, exercise });
  };

  const current = score(overallScore);
  add("session.match_score", "match_score", current);
  if (current !== null && session.ended_early !== true) {
    add(
      "previous_session.match_score",
      "previous_match_score",
      score(previousScore),
    );
  }
  const planned = Array.isArray(session.steps) ? session.steps.map(object) : [];
  const steps = planned.filter((step) => !NOT_DONE.includes(step.status));
  const stored = count(session.total_steps);
  const total = stored === null
    ? null
    : count(stored - (planned.length - steps.length));
  const measured = count(session.assessed_steps);
  if (total !== null && measured !== null && measured <= total) {
    add("session.measured_exercises", "measured_exercises", measured);
    add("session.total_exercises", "total_exercises", total);
  }

  steps.slice(0, MAX_EXERCISES).forEach((step, index) => {
    // The camera could not measure this exercise, so its counts say nothing
    // about what the person did.
    if (step.assessed === false) return;
    const number = index + 1;
    const id = (name: string) => `exercise_${number}.${name}`;
    const completed = count(step.completed_repetitions);
    add(
      id("completed_repetitions"),
      "completed_repetitions",
      completed,
      number,
    );
    if (completed !== null) {
      add(
        id("planned_repetitions"),
        "planned_repetitions",
        count(step.target_repetitions),
        number,
      );
    }
    for (const [key, kind] of STEP_SCORES) {
      add(id(kind), kind, score(step[key]), number);
    }
  });
  return metrics;
}

/// Whether there is enough to describe. Without a score, a summary could only
/// repeat the counts that the results page already shows.
export function hasScores(metrics: Metric[]): boolean {
  return metrics.some((metric) => metric.id === "session.match_score");
}
