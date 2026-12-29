# Motion Coach

Camera-coached exercise for ParkiWell. The engine
([packages/motion_engine](../../packages/motion_engine/), vendored from the
motion-coach-cv repo) measures movement from pose landmarks; everything in
this directory adapts the camera, assets, and app around it.

## Purpose

Two product modes, per the engine repo's design docs:

1. Realtime coaching: while the person moves, count repetitions, score each
   one for range, tempo, smoothness, and symmetry where supported, and deliver
   adjustments by text and speech. Optional haptics mark a counted movement.
2. Evidence-based feedback: after a session, show what was measured, per
   movement, against the guide, with a recap of live adjustments.

## Architecture invariants

- The engine decides; the app delivers. Every score, threshold, cue string,
  and summary sentence comes from `motion_engine` or from a template it
  validated. UI code never invents a measurement. The engine's sentence is
  spoken in full, and `shortCueText` gives a form of at most six words for
  the screen.
- Templates and routines are generated assets. The original ten exercises
  use `scripts/sync-motion-assets.py`. Seven additional exercises and two
  routines use `scripts/build-expanded-motion-assets.dart`. Live thresholds
  come from the associated template. The added references are analytical
  demonstrations with draft review status.
- One session path. `motion_session_launcher.dart` opens every live session,
  and `MotionSessionScreen` runs it. A single exercise is a one-step routine
  (`singleExerciseRoutine`), so exercises and routines share the
  `RoutineSession` engine path, one evaluation schema, and one history
  format.
- A single exercise is recorded and leads to the report. The recording
  covers the whole session or does not exist: a pause inside the app holds
  it, and leaving the app, a detector failure, or closing the session deletes
  it. If recording cannot start, the coaching goes on and the report uses the
  measured samples. The video stays on the device.
- A routine records nothing. The camera stream is measured frame by frame
  and discarded. Only derived numbers (scores, rep measurements, allowlisted
  sentences) are stored in encrypted history and can be deleted in the app.
  Signed-in users can back up these results.
- One save per session. The report saves a single exercise, and
  `saveMotionRoutine` saves a routine.
- Per-frame work stays off the widget tree. Controllers notify only when
  something renderable changed. Per-frame data flows through two
  `ValueNotifier`s, `skeleton` and `gauge`, and each repaints one canvas.

## Map

| File | Role |
| --- | --- |
| `motion_reference_library.dart` | Loads template/routine/demonstration assets; the engine's IO adapter |
| `motion_exercise_catalog.dart` | App-facing exercise copy; must cover exactly the engine's registry |
| `motion_routine_catalog.dart` | Routine descriptions for the committed `routine.v1` assets |
| `motion_capture_driver.dart` | Camera + pose bridge; detects persistent detector failure |
| `motion_pose_bridge.dart` | Platform channel to the MediaPipe pose landmarker |
| `motion_coach_session.dart` | Pose samples and framing checks |
| `motion_routine_controller.dart` | Adapts camera samples into the engine `RoutineSession` |
| `motion_session_launcher.dart` | Opens a session after consent, and waits for its results |
| `motion_session_screen.dart` | Session state: camera, countdown, pause, finish, hand-off |
| `motion_session_view.dart`, `motion_session_stage.dart`, `motion_session_panels.dart` | Session UI: picture, guide, and the panel under it |
| `motion_session_gauge.dart` | The ring that shows the movement against the guide |
| `motion_session_cue.dart`, `motion_session_framing.dart` | What a cue or a framing status says on screen |
| `motion_session_camera.dart` | Camera and recording lifetime |
| `motion_session_voice.dart`, `motion_session_clock.dart` | Spoken lines, and the ring when it follows time |
| `motion_routine_save.dart` | Saves a finished routine once in each place that keeps it |
| `motion_skeleton_overlay.dart` | Live tracking overlay on the camera preview |
| `motion_demonstration_view.dart` | Stick-figure reference loop; honors reduce-motion |
| `motion_session_intro_sheet.dart` | What a routine contains, before the camera opens |
| `motion_routine_results_screen.dart` | Evaluation rendering incl. per-movement evidence |
| `motion_session_history.dart` | Encrypted session store, backup reconciliation, trends, streaks |
| `motion_progress_screen.dart` | History, per-exercise trends, drill-down, delete |
| `motion_coach_preferences.dart` | Spoken cues, haptics, result backup, and AI summary preferences |
| `motion_coach_home_screen.dart` | Entry point: routines, practice, progress, preferences |
| `motion_analysis.dart` | Offline detailed analysis (arm raise only; engine limit) |
| `motion_cue_speaker.dart` | Best-effort on-device TTS for cues |

The native pose bridges switch to CPU inference when the GPU delegate fails
to initialize or process a frame. The replacement still uses the bundled model.
The iOS simulator starts with CPU inference to avoid a Metal process abort.

Home and Recovery link to the coach on Android and iOS. Guided sessions with
at least one assessed exercise count toward the weekly physical goal. New
Recovery history entries share an ID with the coach result, so users can open
that result from either history while it is available on the device.

## Boundaries that are intentional

- Leaving the app during a session releases the camera and holds completed
  movements in memory. Going on rechecks framing and discards any movement
  that straddled the pause. Finishing early keeps the measured work. An app
  process restart ends an unsaved run.
- Camera frames, recordings, and landmarks stay on the device. Account
  backup applies to derived results. An optional AI summary uses a bounded
  set of measurements and requires separate opt-in.
- Clinical thresholds, device performance, and PT approval remain unverified
  externally; templates carry `review.status: draft`.
