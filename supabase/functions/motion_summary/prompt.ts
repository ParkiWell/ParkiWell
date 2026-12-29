// The request to the model: the instructions, the measurements, and the shape
// of the answer.

import type { Metric } from "./summary_input.ts";
import { VALIDATOR_VERSION } from "./validate.ts";

/// Raise this when the instructions, the measurements, or the answer format
/// change.
const PROMPT_VERSION = 3;

const DESCRIPTIONS: Record<Metric["kind"], string> = {
  match_score: "movement match score, 0 to 100",
  previous_match_score:
    "movement match score of the previous session of this routine, 0 to 100",
  range_score: "range of motion score, 0 to 100",
  pace_score: "pace score, 0 to 100",
  smoothness_score: "smoothness score, 0 to 100",
  symmetry_score: "left and right symmetry score, 0 to 100",
  completed_repetitions: "repetitions completed",
  planned_repetitions: "repetitions planned",
  measured_exercises: "exercises that could be measured",
  total_exercises: "exercises in the session",
};

export const SYSTEM_PROMPT = `\
Write a short factual summary of one Motion Coach session for the person who
did it. Motion Coach is the camera feature of ParkiWell, a wellness app for
people with Parkinson's disease. It compares each repetition of an exercise
with a reference movement. The summary appears under the measured results.

You receive a list of measurements. Each has an id, a description, and a
value. A higher score is a closer match to the reference movement. A score
says nothing about health, symptoms, or ability.

Return 2 to 4 claims. Each claim is one sentence in "text", and "numbers"
lists every number of that sentence in order, with the id and the value of the
measurement it comes from. Software compares each sentence word for word with
the forms below and discards the whole summary if one sentence differs, so
change only the numbers and the names of the scores.

- "Your movement match score was 80."
- "Your movement match score was 80, which is higher than your previous
  movement match score of 76." Use "higher than", "lower than", or "the same
  as". The score of this session comes first.
- "2 of 3 exercises could be measured."
- "You completed 8 of 10 repetitions in exercise 1."
- "In exercise 1, your range of motion score was 84 and your pace score was
  72." The other names are "smoothness score", "left and right symmetry
  score", and "movement match score". One, two, or three scores can follow
  each other in this form.

Rules:
- Begin with what the person completed. Then choose the measurements that say
  the most about this session, such as the highest and the lowest score of one
  exercise, and give their values.
- Every sentence contains at least one measurement. Write numbers as digits.
- Keep the whole session and a single exercise in separate sentences, and name
  an exercise by its number, such as "exercise 2". The number in the name is
  not a measurement, so leave it out of "numbers".
- Do not calculate anything, and do not compare anything except the two
  movement match scores of the session and the previous session.
- Do not explain a result, praise, encourage, give advice, or say anything
  about health, treatment, or change over time.`;

/// Constrains the answer to claims. The validator checks what they say.
export const ANSWER_SCHEMA = {
  type: "object",
  properties: {
    claims: {
      type: "array",
      items: {
        type: "object",
        properties: {
          text: { type: "string" },
          numbers: {
            type: "array",
            items: {
              type: "object",
              properties: {
                metric_id: { type: "string" },
                value: { type: "integer" },
              },
              required: ["metric_id", "value"],
              additionalProperties: false,
            },
          },
        },
        required: ["text", "numbers"],
        additionalProperties: false,
      },
    },
  },
  required: ["claims"],
  additionalProperties: false,
};

export function buildMessage(metrics: Metric[]): string {
  return "Session measurements:\n" + JSON.stringify(
    metrics.map(({ id, kind, value }) => ({
      id,
      description: DESCRIPTIONS[kind],
      value,
    })),
  );
}

/// Identifies the rules and the measurements that a stored summary was written
/// under. A summary with another version is written again instead of shown,
/// which also covers a session whose measurements changed after a restore.
export async function summaryVersion(metrics: Metric[]): Promise<string> {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(buildMessage(metrics)),
  );
  const hash = Array.from(new Uint8Array(digest).slice(0, 8))
    .map((byte) => byte.toString(16).padStart(2, "0")).join("");
  return `p${PROMPT_VERSION}-v${VALIDATOR_VERSION}-${hash}`;
}
