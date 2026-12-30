# Motion Engine

Pure Dart, camera-independent motion analysis for ParkiWell. The package turns
MediaPipe world landmarks into repetition counts, scores, live coaching cues,
and a written comparison with a reference movement. It has no Flutter, camera,
network, or storage dependency. ParkiWell's app captures the frames and
converts them to `PoseFrame` values.

## How it works

A recorded session and a live session share the same exercise definitions,
form checks, and scoring.

```text
PoseFrame list ──► conditionSession ──► segmentMovements ──► compareToReference ──► buildSessionReport
                   (gaps, jumps)        (repetitions)        (measurements)         (text)

PoseFrame ───────► LiveExerciseCoach.addFrame ──► count, score, cue, motion state
```

| File | Responsibility |
|---|---|
| `exercise_specs.dart`, `expanded_exercise_specs.dart` | Definitions of the 17 exercises |
| `session_signals.dart` | Bridges short gaps and excludes implausible jumps |
| `segmentation.dart` | Finds complete repetitions and records why others were left out |
| `movement_pattern.dart` | Checks whether the movement is the coached exercise |
| `movement_form.dart` | Measures bent elbows, bent knees, and side lean |
| `phase_timing.dart` | Times the outward, hold, and return phases, and measures hesitation |
| `scoring.dart` | Converts measurements to scores from 0 to 100 |
| `comparison.dart`, `session_report.dart` | Session comparison and its written report |
| `live_exercise_coach.dart`, `routine_session.dart` | Live coaching for one exercise and for a routine |

## Compare a recording with the reference

```dart
final MovementComparison comparison = compareToReference(
  frames: frames,
  template: templateJson,
);
final SessionReport report = buildSessionReport(comparison);
```

A session that cannot be measured has `isMeasurable == false`. Its report
states the reason and contains no score. One accepted repetition is enough for a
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

## Tracking rules

- Gaps of up to 300 ms are bridged. A longer gap ends the current movement.
- A repetition that was under way before tracking came back is left out,
  because its visible range is only a lower bound. The live coach still counts
  it when the visible part reaches 85% of the reference range.
- A return counts as visible once 70% of the movement has been undone.
- A pose that moves faster than a person can move is excluded together with a
  short margin around it.
- Coverage is measured between the first and the last stable view, so walking to
  and from the chair does not lower it.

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
`motion-coach-cv` at commit `0a12dc8`. The `pose-stream.v1`,
`exercise-template.v1`, and `session-evaluation.v1` contracts are still shared.
Segmentation, smoothness, and scoring differ from the Python version, so its
cross-language parity fixtures do not apply to this copy. In
`session-evaluation.v1` this copy adds a `status` to each step: `completed`,
`ended_early`, `time_limit`, `skipped`, or `not_started`. It lists every planned
step, and `total_steps` counts them all.

## Limitations

- Thresholds were tuned on footage of one instructor and on synthetic
  movement. No footage of people with Parkinson's was available.
- Heel raises are not measurable in the available footage.
- Forward lean is not judged, and tremor is never scored.
- The results describe movement and are not a medical assessment.

## Run the checks

```bash
dart pub get --enforce-lockfile
dart format --output=none --set-exit-if-changed lib test tool
dart analyze --fatal-infos
dart test
```
