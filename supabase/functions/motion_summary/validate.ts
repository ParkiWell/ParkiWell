// Decides whether a generated summary may be shown.
//
// The model returns claims. Each claim is one sentence with a list that ties
// every number in it to one measurement. A claim passes only when it has one
// of the sentence forms below, word for word, and every number in it is the
// value of the measurement that the form puts there. Any other sentence fails,
// also when each of its words and numbers is true. One failed claim rejects
// the whole summary, and the app then shows its own text.

import type { Metric } from "./summary_input.ts";

/// Raise this when a rule changes. Stored summaries of another version are
/// not shown.
export const VALIDATOR_VERSION = 2;

export type NumberReference = { metric_id: string; value: number };
export type Claim = { text: string; numbers: NumberReference[] };

const MAX_CLAIMS = 4;
const MAX_WORDS = 80;

/// The scores of an exercise by their name in a sentence.
const SCORES: Record<string, string> = {
  "movement match": "match_score",
  "range of motion": "range_score",
  "pace": "pace_score",
  "smoothness": "smoothness_score",
  "left and right symmetry": "symmetry_score",
};

const SCORE = `your (${Object.keys(SCORES).join("|")}) score was (\\d+)`;
const EXERCISE = "exercise (\\d+)";

/// What a sentence says: the measurements in the order of their numbers.
type Reading = { id: string; value: number }[];

type Form = {
  pattern: RegExp;
  /// The measurements that the matched text names, or null when the sentence
  /// contradicts itself.
  read: (parts: string[]) => Reading | null;
};

const isPlural = (word: string) => word.endsWith("s");

/// "8 of 10 repetitions" or "8 repetitions" of one exercise.
function repetitions(
  exercise: string,
  completed: string,
  planned: string | undefined,
  word: string,
): Reading | null {
  if (isPlural(word) === (Number(planned ?? completed) === 1)) return null;
  const reading = [{
    id: `exercise_${exercise}.completed_repetitions`,
    value: Number(completed),
  }];
  if (planned !== undefined) {
    reading.push({
      id: `exercise_${exercise}.planned_repetitions`,
      value: Number(planned),
    });
  }
  return reading;
}

const FORMS: Form[] = [
  {
    pattern: /^Your movement match score (?:for this session )?was (\d+)\.$/,
    read: ([score]) => [{ id: "session.match_score", value: Number(score) }],
  },
  {
    // The score of this session always comes first, so the direction of the
    // comparison has one meaning.
    pattern: new RegExp(
      "^Your movement match score (?:for this session )?was (\\d+), " +
        "(?:which (?:is|was) )?(higher than|lower than|the same as) " +
        "your previous movement match score of (\\d+)\\.$",
    ),
    read: ([score, direction, previous]) => {
      const sign = Math.sign(Number(score) - Number(previous));
      const said = { "higher than": 1, "lower than": -1, "the same as": 0 };
      if (said[direction as keyof typeof said] !== sign) return null;
      return [
        { id: "session.match_score", value: Number(score) },
        { id: "previous_session.match_score", value: Number(previous) },
      ];
    },
  },
  {
    pattern: new RegExp(
      "^(?:In this session, )?(\\d+) of (?:the )?(\\d+) (exercises?) " +
        "(?:could be|was|were) measured\\.$",
    ),
    read: ([measured, total, word]) =>
      isPlural(word) === (Number(total) === 1) ? null : [
        { id: "session.measured_exercises", value: Number(measured) },
        { id: "session.total_exercises", value: Number(total) },
      ],
  },
  {
    pattern: new RegExp(
      "^You completed (\\d+)(?: of (?:the )?(\\d+)(?: planned)?)? " +
        `(repetitions?) in ${EXERCISE}\\.$`,
    ),
    read: ([completed, planned, word, exercise]) =>
      repetitions(exercise, completed, planned, word),
  },
  {
    pattern: new RegExp(
      `^In ${EXERCISE}, you completed (\\d+)` +
        "(?: of (?:the )?(\\d+)(?: planned)?)? (repetitions?)\\.$",
    ),
    read: ([exercise, completed, planned, word]) =>
      repetitions(exercise, completed, planned, word),
  },
  {
    // One score of an exercise, or a list of them.
    pattern: new RegExp(
      `^In ${EXERCISE}, (${SCORE}(?:(?:, and |, | and )${SCORE})*)\\.$`,
    ),
    read: ([exercise, list]) =>
      [...list.matchAll(new RegExp(SCORE, "g"))].map(([, name, score]) => ({
        id: `exercise_${exercise}.${SCORES[name]}`,
        value: Number(score),
      })),
  },
];

/// Whether one claim says what its measurements say.
export function validateClaim(claim: Claim, metrics: Metric[]): boolean {
  // "08" and other unusual spellings of a number are not accepted.
  if (/\b0\d/.test(claim.text)) return false;
  for (const { pattern, read } of FORMS) {
    const match = pattern.exec(claim.text);
    if (!match) continue;
    const reading = read(match.slice(1));
    return reading !== null &&
      new Set(reading.map(({ id }) => id)).size === reading.length &&
      reading.length === claim.numbers.length &&
      reading.every(({ id, value }, index) =>
        claim.numbers[index].metric_id === id &&
        claim.numbers[index].value === value &&
        metrics.some((metric) => metric.id === id && metric.value === value)
      );
  }
  return false;
}

/// Read the claims out of the model's answer, or null when it has another
/// shape.
export function parseClaims(answer: unknown): Claim[] | null {
  const claims = (answer as { claims?: unknown } | null)?.claims;
  if (!Array.isArray(claims)) return null;
  for (const claim of claims) {
    if (typeof claim?.text !== "string" || !Array.isArray(claim.numbers)) {
      return null;
    }
    for (const reference of claim.numbers) {
      if (
        typeof reference?.metric_id !== "string" ||
        typeof reference.value !== "number"
      ) {
        return null;
      }
    }
  }
  return claims as Claim[];
}

/// The text to show, or null when any part of the answer cannot be trusted.
export function summaryFromAnswer(
  answer: unknown,
  metrics: Metric[],
): string | null {
  const claims = parseClaims(answer);
  if (!claims || claims.length === 0 || claims.length > MAX_CLAIMS) {
    return null;
  }
  if (!claims.every((claim) => validateClaim(claim, metrics))) return null;
  const texts = claims.map((claim) => claim.text);
  if (new Set(texts).size !== texts.length) return null;
  const summary = texts.join(" ");
  return summary.split(/\s+/).length <= MAX_WORDS ? summary : null;
}
