# Motion Coach

Camera-coached exercise for ParkiWell. The engine
([packages/motion_engine](../../packages/motion_engine/), vendored from the
motion-coach-cv repo) measures movement from pose landmarks. Everything in
this directory adapts the camera, assets, and app around it.

## Purpose

Two product modes, per the engine repo's design docs:

1. Realtime coaching: while the person moves, count repetitions, say what comes
   next, and offer a suggestion now and then, as text and speech. Every
   suggestion is optional. Optional haptics mark a counted movement.
2. Evidence-based feedback: after a session, show what was done and what was
   measured. A report starts with the counted repetitions and the range of
   motion beside the demonstration, in degrees. One explanation, a note when the
   data is limited, and one optional suggestion follow. Sides, repetitions, and
   pace each have a small chart, and then comes the video. Other measurements
   and the match score are in closed rows under "Details".

## Architecture invariants

- The engine decides, and the app delivers. Every score, threshold, and decision to
  say something comes from `motion_engine` or from a template it validated. UI
  code never invents a measurement. The engine gives a prompt as a code, and
  `motion_session_words.dart` turns it into the one sentence that is shown and
  spoken.
- Nothing starts by itself. The person starts every exercise and ends every
  rest, with a raised hand or a tap. The setting "Start automatically" is off by
  default, and a session offers it once after 40 seconds without a sign.
- One thing to read at a time. The live page has one headline, one number, and
  one figure, for someone 2 to 3 meters away. The ring fills with the person's
  own range. A suggestion takes the place of the headline while the person rests
  and ends when the next movement begins.
- Nobody is asked to step backward, because that makes a fall more likely.
- Templates are generated assets. The original ten exercises use
  `scripts/sync-motion-assets.py`. Seven additional exercises and two routines
  use `scripts/build-expanded-motion-assets.dart`. The two other routines in
  `assets/motion/routines/` are edited by hand. Live thresholds
  come from the associated template. The added references are analytical
  demonstrations with draft review status.
- One list decides what the camera coaches: `_withoutCamera` in
  `motion_exercise_catalog.dart`. An exercise in it is offered without the
  camera only. It leaves the routines, the suggestions, and the analysis of a
  video by itself, and its earlier results stay.
- One session path. `motion_session_launcher.dart` opens every live session,
  and `MotionSessionScreen` runs it. A single exercise is a one-step routine
  (`singleExerciseRoutine`), so exercises and routines share the
  `RoutineSession` engine path, one evaluation schema, and one history
  format.
- A single exercise is recorded and leads to the report. The recording
  covers the whole session or does not exist: a pause inside the app holds
  it for up to 2 minutes, and leaving the app, a detector failure, or closing
  the session deletes it. If recording cannot start, the coaching goes on and
  the report uses the measured samples. The video stays on the device.
- The camera turns off after 2 minutes without a use: during a pause, or when
  nobody comes into view before an exercise or in the tutorial. Every wait for
  the camera has a limit, and results are saved before the camera closes.
- An exercise belongs to the person who started it. When they leave the
  picture, nobody else is measured in their place. The camera may choose again
  between exercises and after a pause.
- A routine records nothing. The camera stream is measured frame by frame
  and discarded. Only derived numbers (scores, rep measurements, allowlisted
  sentences) are stored in encrypted history and can be deleted in the app.
  Signed-in users can back up these results.
- One record per session. `MotionSessionKeeper` stores the count whenever the
  session stops, for a pause, a rest, or a camera that turned off, and it stores
  the end in its place under the same id and time. The account receives the
  finished session. A session that never ends reaches it with the next load. A
  practice is saved when at least one repetition was counted live, even if the
  video could not be measured. The report of a single exercise then takes the
  place of the count, under its id.
- One match score. `movementMatchScore` in the engine is the mean of the
  measured repetition scores. It needs three repetitions and a reference that
  was measured from a video. Stored sessions of earlier versions are corrected
  when they are read. Completion is shown apart, as "2 of 5 repetitions".
- Session time comes from camera frames. It stops while the person is out of
  view, and during a gap of more than a second between two frames. Coverage
  still counts the time out of view. The pose model does not run during a pause
  or behind a question, and `MotionFrameWatch` reports a camera that stops
  without an error.
- Someone who cannot get into view completely can still exercise. After 30
  seconds, "Start anyway" begins the countdown, and the coach counts what it can
  see.
- Per-frame work stays off the widget tree. Controllers notify only when
  something renderable changed. Per-frame data flows through two
  `ValueNotifier`s, `skeleton` and `fill`, and each repaints one canvas.

## Map

| File | Role |
| --- | --- |
| `motion_reference_library.dart` | Loads templates and routines for the engine |
| `motion_exercise_catalog.dart` | App-facing exercise copy, equipment, words for each part of the movement, body areas, and what the camera can do for each exercise. Covers exactly the engine's registry |
| `motion_exercise_page.dart`, `motion_manual_page.dart` | One exercise before it starts, and the same exercise without the camera |
| `motion_exercise_instructions.dart` | The written instructions of an exercise, and the button that reads them aloud |
| `motion_instructor_clip.dart` | The video of a real person for the four exercises that have one, with its credit |
| `figure/` | The figure that demonstrates every exercise. See below |
| `motion_routine_catalog.dart` | Routine descriptions and lengths for the committed `routine.v1` assets |
| `motion_capture_driver.dart` | The camera and the pose bridge. Detects a detector that keeps failing |
| `motion_pose_bridge.dart` | Platform channel to the MediaPipe pose landmarker |
| `motion_coach_session.dart` | Pose samples and framing checks |
| `motion_routine_controller.dart` | Adapts camera samples into the engine `RoutineSession` |
| `motion_raised_hand.dart` | Tells one raised hand from an exercise, a tremor, and someone who walks into place |
| `motion_session_launcher.dart` | Opens a session after consent, and waits for its results |
| `motion_session_screen.dart` | Session state: position, sign, countdown, exercise, rest, pause, finish, hand-off |
| `motion_session_view.dart` | Which picture, headline, count, and buttons each state has |
| `motion_session_stage.dart`, `motion_session_panel.dart` | The camera picture with its controls, and the panel with the words and the count |
| `motion_session_pages.dart`, `motion_session_notices.dart` | The pages without a picture: pause, rest, camera problems, and questions |
| `motion_session_gauge.dart` | The ring around the picture. It fills with the person's own range |
| `motion_session_outline.dart` | The sitting or standing outline that shows where to be |
| `motion_session_message.dart` | One headline and its look |
| `motion_session_words.dart` | Every sentence that a session shows and says |
| `motion_live_cue.dart` | Which headline fits the movement, and how long a suggestion stays |
| `motion_session_framing.dart` | What to say when the camera cannot see enough |
| `motion_session_camera.dart` | Camera and recording lifetime |
| `motion_session_voice.dart` | Order of spoken lines |
| `motion_routine_save.dart` | Stores a session at each stop and at its end, once in each place that keeps it |
| `motion_skeleton_overlay.dart` | The joints over the camera picture while the person gets into place |
| `motion_pose_compare.dart` | The person's pose drawn over the demonstration's, with arrows, for reports |
| `motion_session_intro_sheet.dart` | What a routine contains, before the camera opens |
| `motion_routine_results_screen.dart` | Results of a routine, or of an exercise that could not be measured |
| `motion_session_history.dart` | Encrypted session store that announces its changes, comparisons with earlier sessions, and backup reconciliation. Keeps the latest 1,000 sessions, compressed |
| `motion_progress_screen.dart` | "Motion Coach results": totals, exercises, past sessions, export, delete |
| `motion_coach_preferences.dart` | Speech, haptics, automatic start, result backup, and AI summary preferences, and whether the introduction was answered |
| `motion_score.dart` | The movement match score and what it means, shared by the results pages |
| `motion_report_figures.dart`, `motion_range_trend.dart` | The charts of the report and of the results: repetitions and sessions over the line of the demonstration |
| `motion_disclosure.dart` | A row that opens to show more, shared by the results and exercise pages |
| `motion_feedback_copy.dart` | Fixed wording for engine codes, scores, and video problems |
| `motion_report_*.dart` | The report on one recorded exercise: reading the video, comparison, player, and feedback |
| `motion_tutorial_launcher.dart` | Opens the tutorial, its first step as positioning help, and the one question before the first exercise |
| `motion_tutorial_screen.dart` | The tutorial in four steps: position, sign, movement, and pause. Each waits for the person, with or without the camera |
| `motion_tutorial_instructor.dart` | The instructor: stills of one real arm raise, drawn by how high the arms are |
| `motion_simulated_camera.dart` | Plays the exercise clip as the camera in debug builds on the iOS Simulator |
| `motion_coach_home_screen.dart` | Entry point: the introduction on a first visit, exercises and routines, results, video analysis, tutorial, preferences |
| `motion_coach_preview.dart` | The moving figure with a count, for the introduction |
| `motion_coach_consent.dart` | The agreement before the first use of the camera or a video |
| `motion_analysis.dart` | Compares the poses of a recording with the reference of its exercise |
| `motion_cue_speaker.dart`, `motion_voice_clips.dart` | Plays the recording of a sentence, or the phone's own voice when there is none |
| `motion_voice_lines.dart` | Every sentence that has a recording |

## The figure

One figure demonstrates all 17 exercises. It is drawn from joint angles, so
its limbs keep their length, its planted feet stay in place, and nothing goes
below the floor.

| File | Role |
| --- | --- |
| `figure/figure_specs.dart` | For each exercise: the resting and the peak position, the camera angle, the chair, the arrow, and the highlighted part |
| `figure/figure_body.dart` | Turns joint angles into body points and blends two positions |
| `figure/figure_painter.dart` | Draws the body, the chair, the floor, and the enlarged circle |
| `figure/figure_timing.dart` | The six seconds of one repetition, and the clock of the player |
| `figure/motion_figure.dart` | `MotionFigure` for a moment that the caller gives, `MotionFigure.still` for lists, and `MotionPhaseFigure` for a session |
| `figure/motion_figure_player.dart` | The figure with its words, "Pause", and "Slower". It stops when it is off the screen, and Reduce Motion shows two still pictures |

To change how an exercise looks, edit its entry in `figure_specs.dart` and run
`test/motion_figure_test.dart`. The test checks the length of the limbs, the
floor, and the planted parts, and it sends the movement through the engine to
see that each demonstrated repetition is counted.

## Voice

The coach speaks with recordings in `assets/motion/voice`, so it sounds the
same on every phone and needs no network. `scripts/build-coach-voice.py` makes
them with the Kokoro-82M voice (Apache 2.0). After you add or reword a
sentence in `motion_session_words.dart`, check that `motion_voice_lines.dart`
lists it, and run the script. `test/motion_voice_test.dart` fails while a
sentence has no recording, except for the ones in
`test/fixtures/voice-lines-without-recording.txt`. The phone's own voice reads
those.

`MotionSessionVoice.sayNext` waits for the sentence in progress, and it drops
advice that waited too long. Use `say` only for a line that must replace the
current one.

## Tutorial pictures

The instructor in the tutorial is the one from the arm raise clip.
`scripts/build-tutorial-frames.py` cuts 30 stills of one repetition into
`assets/motion/tutorial/arm_raise.webp` and stores the height of the arms in
each in `arm_raise.json`. The stills let the instructor move at any pace in both
directions, and no second video is decoded while the camera runs. Run the script
again if you replace the clip. `scripts/build-clip-tracks.py` makes the track
that it reads from `scripts/data`.

## Try it without a phone

The iOS Simulator has no camera. A debug build there plays the clip of the
exercise as the camera picture, sends its real pose measurements through the
same path, and labels the picture "Simulated camera". The first movements are
made smaller on purpose, so you can see a correction.

The native pose bridges switch to CPU inference when the GPU delegate fails
to initialize or process a frame. The replacement still uses the bundled model.
The iOS simulator starts with CPU inference to avoid a Metal process abort.

Home and Recovery link to the coach on Android and iOS. Sessions with at least
one counted repetition count toward the weekly physical goal, and so does an
exercise that the person did without the camera and marked as complete. New
Recovery history entries share an ID with the coach result, so users can open
that result from either history while it is available on the device.

## Boundaries that are intentional

- Leaving the app during a session releases the camera and stores the completed
  movements. Going on rechecks framing and discards any movement that straddled
  the pause. Finishing early keeps the measured work. When the phone closes the
  app, the stored part stays in the history, and the session cannot go on.
- Camera frames, recordings, and landmarks stay on the device. Account
  backup applies to derived results. An optional AI summary uses a bounded
  set of measurements and requires separate opt-in.
- Clinical thresholds, device performance, and PT approval remain unverified
  externally. Templates carry `review.status: draft`.
