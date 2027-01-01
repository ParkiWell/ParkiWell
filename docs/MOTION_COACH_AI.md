# Motion coach feedback architecture

The motion coach gives feedback in three tiers. Each tier degrades
gracefully to the one below it, and the app is fully functional with only
the first.

## Tier 1 — deterministic, on-device, always available

All measurement and coaching runs on the phone with no network:

- MediaPipe's bundled pose model tracks 33 body landmarks per camera frame.
- The vendored `motion_engine` package counts, times, and scores every
  tracked repetition. It issues movement-specific prompts during the exercise
  and produces the post-session evaluation document.
- Prompts cover movement size, pace, smoothness, matching range on both sides,
  switching sides, and returning to the starting position during a detected
  hold. The app also speaks setup changes and waits for a clear view before
  beginning the next exercise.
- The offline overview shows measured movements, per-exercise evidence,
  and which adjustments were delivered during practice.
- Every sentence shown or spoken comes from a reviewed allowlist keyed to
  machine-readable engine codes. Nothing user-facing is generated.

This tier is the source of truth. Scores, evidence chips, reason codes,
trend deltas, and cue-frequency insights all come from it.

## Tier 2 — account backup (opt-out, signed-in accounts)

Derived results only (scores, repetition counts, allowlisted sentences)
sync to the person's account through the app's offline mutation journal.
Camera frames, video, and pose landmarks are never uploaded. Controlled by
the "Back up Motion Coach results" setting.

## Tier 3 — cloud AI summary (opt-in, off by default)

An optional edge function (`supabase/functions/motion_summary`) asks a
Claude model to put one synced session's measurements into two to four
sentences.

The measurements stay the source of truth, and the function enforces this in
code:

- `summary_input.ts` selects numeric scores and repetition counts and gives
  each one an identifier, such as `exercise_1.pace_score`. It adds one earlier
  score of the same routine when the same engine version measured it. Names,
  dates, identifiers, and written feedback are left out, and so are the counts
  of an exercise that the camera could not measure. An exercise that was
  skipped or never started is left out completely, and the others are numbered
  in the order they were done.
- `prompt.ts` asks for structured output. Each sentence comes with a list that
  ties every number in it to one measurement.
- `validate.ts` accepts a sentence only when it has one of a few fixed forms and
  each number is the value of the measurement that the form puts there. A
  comparison starts with the score of this session, and its direction has to be
  true. Every other sentence is refused, which includes any statement about
  health, treatment, or change over time. One refused sentence rejects the
  whole summary.
- `handler.ts` checks the account, the owner of the session, and the consent
  for every request, and checks the consent again before it stores a text.
- A stored summary carries a version made from the prompt, the validator, and
  the measurements. A text with another version is removed instead of shown.
- The database permits up to 20 generation attempts per account in a rolling
  24 hours, with a one-minute cooldown and up to three attempts per session.

The app asks for a summary only when every exercise of the session was at least
started and the current engine measured it. Otherwise an earlier version of the
function, or a score that this app corrects when it reads it, could contradict
the results page. The app shows a summary only when the reply names its version.
In every other case it writes a short summary from the measurements on the device
(`measuredSessionSummary` in `motion_ai_summary_card.dart`) and says that it
was not written by AI.

Apply `supabase/schema.sql` first, deploy with
`supabase functions deploy motion_summary` with JWT verification enabled,
and set `ANTHROPIC_API_KEY` in Supabase Edge secrets.

## Why the AI tier is not on-device today

An on-device language model was evaluated and deliberately deferred:

- Usable on-device LLMs add roughly 0.5 GB to the install and need recent
  flagship hardware. ParkiWell also has to run well on older phones.
- Platform-provided models (Apple Foundation Models on iOS 26+, Gemini
  Nano on a small set of Android devices) cover too little of the install
  base to be the only path, so the secure cloud route would still need to
  exist.
- The offline tier already provides the movement measurements and coaching
  prompts. The cloud tier provides an optional written recap.

If platform on-device models become broadly available, the summary call
site is a single function (`getMotionSessionSummary`) behind the same
opt-in toggle, so an on-device provider can replace the edge function
without touching the feedback architecture.
