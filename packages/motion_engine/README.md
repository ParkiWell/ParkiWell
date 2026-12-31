# Motion Engine

Pure Dart, camera-independent motion analysis for ParkiWell. The package turns
MediaPipe world landmarks into repetition counts, scores, live coaching cues,
and a written comparison with a reference movement. It has no Flutter, camera,
network, or storage dependency. ParkiWell's app captures the frames and
converts them to `PoseFrame` values.

## How it works

A recorded session and a live session share the same exercise definitions,
repetition counter, form checks, and scoring. They cannot count differently.

```text
                 ┌──► LiveExerciseCoach ───► count, score, prompt, motion state
                 │
PoseFrame ───► RepetitionCounter
                 │
                 └──► compareToReference ──► buildSessionReport
                      (measurements)         (text)
```

`RepetitionCounter` follows each limb with a `LimbTracker`. A repetition is a
movement away from the person's own resting position and back. The range and the
pace of the reference play no part in it. `exercise_check.dart` then checks
whether the movement was the coached exercise.

| File | Responsibility |
|---|---|
| `exercise_specs.dart`, `expanded_exercise_specs.dart` | Definitions of the 17 exercises |
| `repetition_counter.dart`, `limb_tracker.dart`, `decision_signal.dart` | Find repetitions in the smoothed angle of each limb |
| `exercise_check.dart`, `movement_pattern.dart` | Check whether the movement is the coached exercise |
| `movement_form.dart` | Measures one repetition: range, duration, sides, and form |
| `phase_timing.dart` | Times the outward, hold, and return phases, and measures hesitation |
| `scoring.dart` | Converts measurements to scores from 0 to 100 |
| `tracking_quality.dart` | Coverage, frame rate, and jumps of a recording |
| `comparison.dart` | Compares a session with the reference |
| `session_report.dart`, `session_report_builder.dart` | The written report, and the sentences that go into it |
| `live_exercise_coach.dart`, `exercise_prompter.dart` | Live coaching for one exercise, and when the coach says something |
| `routine_session.dart` | Live coaching for a routine |

## Compare a recording with the reference

```dart
final MovementComparison comparison = compareToReference(
  frames: frames,
  template: templateJson,
);
final SessionReport report = buildSessionReport(comparison);
```

A session that cannot be measured has `isMeasurable == false`. Its report
states the reason and contains no score. One measured repetition is enough for a
result. Low coverage or few repetitions lower its confidence to `partial`.

## Match score

`movementMatchScore` is the only formula for the score of a session, a routine
exercise, and a routine. It is the mean of the repetition scores. It returns null
for fewer than three repetitions and for a reference that comes from a movement
model. Repetitions that were planned and not done do not lower it.

Side differences and a fading range are reported only at high confidence, from
at least four repetitions, and for a clear difference. A range is called
consistent only when the smallest repetition reached 80% of the largest. The
report says that the upper body did not lean only when no repetition shows a
lean. Pass `usualRomDeg` to `buildSessionReport` to stop it from asking for more
range when the session reached 90% of what is usual for the person.

## What counts as a repetition

- The movement reaches `minimumExcursionDeg` of its exercise. That is the
  smallest range that means something there, between 5 and 18 degrees. Once a
  person has made two repetitions, 30% of their typical range counts, up to a
  quarter of the reference.
- The limb comes back to within 25% of its range from rest, or rests nearby. A
  person who turns around at half of the way back has not finished.
- It takes between 0.45 and 60 seconds.
- `watchRest` learns the resting position and the restlessness of the picture
  from the frames of a countdown. It raises the smallest range in poor light.
- In an exercise for both sides, one side is enough. The range is then the range
  of the side that moved, and the prompt and the report mention the other one.

## Tracking rules

- A movement continues through a gap of up to three seconds. A longer gap ends
  it, and it counts when the limb was nearly back.
- A repetition that was poorly seen counts, and it stays out of averages and
  scores. `LiveExerciseRepetition.isMeasured` and
  `MovementComparison.unseen` name these repetitions.
- A pose that moves faster than a person can move is left out. A new position
  that lasts for a second is accepted.
- The exercise check needs `PoseFrame.trunkInPicture` to tell a reach from
  standing up. World landmarks are centered on the hips and cannot show it.
- Coverage is measured between the first and the last stable view, so walking to
  and from the chair does not lower it.
- Eight frames per second are enough.

## Reference data

Six templates come from measured instructor footage. The other eleven are
drafts built from a movement model. `ReferenceMotion.fromTemplate(template)`
reports which kind a template is through `provenance`, and the written report
includes the same information.

`reference_patterns.dart` is generated. Run the generator from this directory
after you change a template or an exercise definition:

```bash
dart run tool/generate_reference_patterns.dart
```

## Relationship to motion-coach-cv

The package began as a port of the Python reference engine in
`motion-coach-cv` at commit `0a12dc8`. The `exercise-template.v1` and
`session-evaluation.v1` contracts are still shared.
The repetition counter, smoothness, and scoring differ from the Python version,
so its cross-language parity fixtures do not apply to this copy. In
`session-evaluation.v1` this copy adds a `status` to each step: `completed`,
`ended_early`, `time_limit`, `skipped`, or `not_started`. It lists every planned
step, and `total_steps` counts them all. The length of a rest in
`routine.v1` is not read, because a rest lasts until `startNextStep`.

## Limitations

- Thresholds were tuned on footage of one instructor and on synthetic
  movement. No footage of people with Parkinson's was available, so no number
  here describes how accurate the count is for them.
- A model that takes one leg for the other can split a repetition in two.
- Heel raises are not measurable in the available footage.
- Forward lean is not judged, and tremor is never scored.
- The results describe movement and are not a medical assessment.

## Run the checks

```bash
dart pub get
dart format --output=none --set-exit-if-changed lib test tool
dart analyze --fatal-infos
dart test
```

`test/support/people.dart` generates people with any range, pace, tremor, and
picture quality. The following command prints how many of their repetitions
count, and how often something counts while they keep still:

```bash
dart run test/support/counting_table.dart
```
