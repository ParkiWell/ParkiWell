import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart'
    show Finder, LiveWidgetController, Plurality, find;
import 'package:motion_engine/motion_engine.dart' show ExerciseCueKind;
import 'package:parkiwell/Manage/record_summary.dart';
import 'package:parkiwell/Manage/symptom_shortcuts.dart';
import 'package:parkiwell/legal/legal_acceptance.dart';
import 'package:parkiwell/main.dart' as app;
import 'package:parkiwell/motion_coach/motion_coach_preferences.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:parkiwell/motion_coach/motion_report_controller.dart';
import 'package:parkiwell/motion_coach/motion_report_screen.dart';
import 'package:parkiwell/motion_coach/motion_report_tools.dart';
import 'package:parkiwell/motion_coach/motion_routine_controller.dart';
import 'package:parkiwell/motion_coach/motion_session_screen.dart';
import 'package:parkiwell/motion_coach/motion_session_view.dart';
import 'package:parkiwell/motion_coach/motion_simulated_camera.dart';
import 'package:parkiwell/motion_coach/motion_video_analyzer.dart';
import 'package:parkiwell/navbar.dart';
import 'package:parkiwell/profile/care_focus_view.dart';
import 'package:parkiwell/services/care_focus.dart';
import 'package:parkiwell/singleton.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sample_records.dart';

/// Walks through the app for the App Store screens.
///
/// `tool/store_shots.sh` builds and starts it. Both sides share [_folder] on
/// the Mac, which the simulator can write to: this side names what it needs in
/// `ask`, and the script deletes the file when it is done.
const String _folder = '/tmp/parkiwell-shots';

final Map<String, Future<void> Function()> _scenes =
    <String, Future<void> Function()>{
      'home': _home,
      'health': _health,
      'practice': _practice,
      'session': _session,
      'report': _report,
      'profile': _profile,
    };

final Singleton _store = Singleton();
final WidgetsBinding _binding = WidgetsBinding.instance;
final LiveWidgetController _finger = LiveWidgetController(_binding);

Future<void> main() async {
  if (!kDebugMode) throw StateError('Store screens need a debug build.');
  final String scene = File('$_folder/scene').readAsStringSync().trim();
  try {
    if (!await openSampleProfile()) throw StateError('Erase the app first.');
    await LegalAcceptance.shared.give(LegalConsent.motionCoach);
    await MotionCoachPreferences.shared.setSpeechEnabled(false);
    // The explanations of the ring belong to a first session.
    await (await SharedPreferences.getInstance()).setBool(
      motionTipsGivenKey,
      true,
    );
    // A layout that overflows must not reach the store. A thumbnail that does
    // not load is no reason to stop.
    FlutterError.onError = (details) {
      FlutterError.presentError(details);
      if (details.library == 'image resource service') return;
      _failure ??= 'failed ${details.exceptionAsString()}';
    };
    app.main();
    // A finder fails before the app has its first widget.
    await _until(() => _binding.rootElement != null, seconds: 20);
    await _see(find.byType(Navbar), seconds: 20);
    await _scenes[scene]!();
    await _ask('done');
  } on Object catch (error, trace) {
    // The script prints one line, so the rest goes to a file beside it.
    File('$_folder/failure.txt').writeAsStringSync('$error\n$trace');
    await _ask('failed $scene: $error');
  }
}

Future<void> _home() async {
  await _see(find.text('Mark as taken'));
  await _shot('home');

  // With every dose recorded, the first priority opens Home. It takes a new
  // order when a person comes back to it.
  await _tap(find.text('Mark as taken'));
  await CareFocusStore.shared.save(const <CareFocus>{
    CareFocus.symptoms,
  }, first: CareFocus.symptoms);
  _store.setPage(AppTab.health);
  await _settle();
  _store.setPage(AppTab.home);
  await _until(
    () => find.text('Undo').evaluate().isEmpty,
    seconds: 30,
    what: 'The end of the confirmation',
  );
  await _device('appearance', 'dark', () => _brightness == Brightness.dark);
  // One of the larger text sizes that a person can choose in the iOS settings.
  await _device(
    'content_size',
    'extra-extra-extra-large',
    () => _textSize > 1.2,
  );
  await _shot('home-symptoms-dark');
}

Brightness get _brightness => _binding.platformDispatcher.platformBrightness;
double get _textSize => _binding.platformDispatcher.textScaleFactor;

Future<void> _health() async {
  _store.openView(TabView.medications);
  await _see(find.text("Today's medications"));
  await _shot('medications');

  _store.openView(TabView.symptoms);
  await _see(find.text('Recent symptoms'));
  // Higher than usual, so the bar at the bottom covers no part of the chart.
  await _bring(find.text('Symptom trends'), at: 0.06);
  await _shot('symptom-trend');

  _onShell((context) => openSymptomForm(context, 'Tremor'));
  await _tap(find.text('Mild'));
  await _shot('symptom-form');
}

Future<void> _practice() async {
  _store.openView(TabView.practicePlan);
  await _see(find.text('Ways to practice'));
  await _shot('practice');
}

const MotionExerciseDefinition _exercise = seatedArmRaiseExercise;

/// A live session. The instructor's video stands in for the camera.
Future<void> _session() async {
  final MotionReferenceLibrary library = MotionReferenceLibrary.shared;
  await library.templateFor(_exercise.exerciseId);
  // `startMotionExercise` pushes the same page with the camera of the device.
  await _open(
    MotionSessionScreen.exercise(
      exercise: _exercise,
      library: library,
      driverFactory: () => SimulatedMotionCamera(
        currentExercise: () => _exercise,
        // The joints then lie on the body in the picture.
        movementSize: () => 1,
        label: null,
      ),
    ),
  );
  // The view appears after the camera starts.
  await _until(
    () => find.byType(MotionSessionView).evaluate().isNotEmpty,
    seconds: 40,
    what: 'The live session',
  );
  // The app confirms the first repetition while the arms rise for the second.
  // At the edge of the picture a knee comes and goes as one loose line.
  await _shotWhen('motion-live', () {
    final body = _controller.skeleton.value;
    return _controller.completedRepetitions >= 1 &&
        _controller.cue?.kind == ExerciseCueKind.positive &&
        _controller.gauge.value.progress > 0.76 &&
        (body?.visibility(25) ?? 1) < 0.5 &&
        (body?.visibility(26) ?? 1) < 0.5;
  });
}

/// The report of a session with a smaller range than the reference. The app
/// measures and words it.
Future<void> _report() async {
  final File clip = await exerciseClip(_exercise);
  final MotionVideoAnalysis video = resizedMovement(
    await measureClip(clip),
    0.74,
  );
  await _open(
    MotionReportScreen(
      request: MotionReportRequest(
        exercise: _exercise,
        videoPath: clip.path,
        source: MotionVideoSource.inAppFrontCamera,
      ),
      tools: MotionReportTools(
        readVideo: (path, source) => Stream<MotionVideoAnalysisEvent>.value(
          MotionVideoAnalysisCompleted(video),
        ),
      ),
    ),
  );
  await _see(find.text('Range of motion'), seconds: 60);
  await _shot('motion-report');
}

MotionRoutineController get _controller =>
    (find.byType(MotionSessionView).evaluate().single.widget
            as MotionSessionView)
        .controller;

Future<void> _profile() async {
  _store.setPage(AppTab.profile);
  await _see(find.text('Edit profile'));
  await _open(const RecordSummaryScreen());
  await _tap(find.text(SummaryPart.symptoms.label));
  await _tap(find.text(SummaryPart.doses.label));
  await _shot('summary');
  await _bring(find.text('Preview'), at: 0.07);
  await _shot('summary-text');
  _close();

  // This changes the order of Home, so it comes last.
  _onShell((context) => unawaited(openHealthPriorities(context)));
  await _see(find.byType(HealthPrioritiesPage));
  await CareFocusStore.shared.save(const <CareFocus>{
    CareFocus.symptoms,
  }, first: CareFocus.symptoms);
  await _shot('priorities');
}

// What a walk is made of.

/// Runs [work] on the page with the tabs, which is offstage while another page
/// covers it.
void _onShell(void Function(BuildContext context) work) =>
    work(find.byType(Navbar, skipOffstage: false).evaluate().single);

Future<void> _open(Widget page) async {
  _onShell(
    (context) => unawaited(
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page)),
    ),
  );
  await _see(find.byType(page.runtimeType));
  await _settle();
}

/// Leaves every page above the tabs, also a form with unsaved changes.
void _close() => _onShell(
  (context) => Navigator.of(context).popUntil((route) => route.isFirst),
);

Future<void> _tap(Finder finder) async {
  await _finger.tap((await _see(finder)).first);
  await _settle();
}

/// Scrolls until [finder] is at a fraction of the height of the page.
Future<void> _bring(Finder finder, {double at = 0.2}) async {
  final Element target = finder.evaluate().last;
  await Scrollable.ensureVisible(target, alignment: at);
  await _settle();
}

Future<Finder> _see(Finder finder, {int seconds = 10}) async {
  final Finder shown = finder.hitTestable();
  await _until(
    () => shown.evaluate().isNotEmpty,
    seconds: seconds,
    what: finder.describeMatch(Plurality.one),
  );
  return shown;
}

/// Waits until [isTrue] holds, asking after every frame.
Future<void> _until(
  bool Function() isTrue, {
  int seconds = 10,
  String what = 'A condition',
}) async {
  final Stopwatch waited = Stopwatch()..start();
  while (!isTrue()) {
    if (waited.elapsed.inSeconds >= seconds) {
      throw TimeoutException('$what did not come up in $seconds seconds');
    }
    await _binding.endOfFrame;
  }
}

/// Waits until nothing moves. A page with a playing clip never gets there, so
/// the wait has a limit.
Future<void> _settle() async {
  final Stopwatch waited = Stopwatch()..start();
  int still = 0;
  while (still < 8 && waited.elapsedMilliseconds < 2500) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    still = _binding.hasScheduledFrame ? 0 : still + 1;
  }
}

Future<void> _device(
  String option,
  String value,
  bool Function() isApplied,
) async {
  await _ask('ui $option $value');
  await _until(isApplied, what: '$option $value');
  await _settle();
}

Future<void> _shot(String name) async {
  await _settle();
  await _shotWhen(name, () => true);
}

/// Takes the first frame for which [isRight] holds.
Future<void> _shotWhen(String name, bool Function() isRight) async {
  await _until(isRight, seconds: 90, what: name);
  await _binding.endOfFrame;
  await _ask('shot $name', holdsFrame: true);
}

/// The first layout or widget error. It takes the place of the next request, so
/// it cannot replace a request that the script is still working on.
String? _failure;

/// Asks the script for something and waits for it.
///
/// [holdsFrame] keeps this isolate busy. It runs on the main thread of the app,
/// so no video, timer, or animation can change the picture meanwhile.
Future<void> _ask(String request, {bool holdsFrame = false}) async {
  File('$_folder/ask.part').writeAsStringSync(_failure ?? request);
  final File ask = File('$_folder/ask.part').renameSync('$_folder/ask');
  while (ask.existsSync()) {
    if (holdsFrame) {
      sleep(const Duration(milliseconds: 20));
    } else {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }
}
