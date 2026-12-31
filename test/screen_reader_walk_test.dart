import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motion_engine/motion_engine.dart' show RoutineDefinition;
import 'package:parkiwell/Main/profile.dart';
import 'package:parkiwell/Manage/confirm_delete.dart';
import 'package:parkiwell/Manage/custom_symptom_sheet.dart';
import 'package:parkiwell/Manage/dose_history_screen.dart';
import 'package:parkiwell/Manage/editLog.dart';
import 'package:parkiwell/Manage/editSchedule.dart';
import 'package:parkiwell/Manage/log.dart';
import 'package:parkiwell/Manage/medication_detail_screen.dart';
import 'package:parkiwell/Manage/record_dose_sheet.dart';
import 'package:parkiwell/Manage/record_filter.dart';
import 'package:parkiwell/Manage/schedule.dart';
import 'package:parkiwell/Recovery/exercise.dart';
import 'package:parkiwell/Recovery/exerciseVideo.dart';
import 'package:parkiwell/Recovery/exercise_practice_sections.dart';
import 'package:parkiwell/Recovery/goal_editor_sheet.dart';
import 'package:parkiwell/Recovery/library_filter.dart';
import 'package:parkiwell/Recovery/other_movement_sheet.dart';
import 'package:parkiwell/Recovery/recovery_data.dart';
import 'package:parkiwell/Recovery/session_picker_sheet.dart';
import 'package:parkiwell/Recovery/speech.dart';
import 'package:parkiwell/Recovery/speechAudio.dart';
import 'package:parkiwell/home/dose_recorder.dart';
import 'package:parkiwell/home/dose_sheet.dart';
import 'package:parkiwell/legal/legal_acceptance.dart';
import 'package:parkiwell/legal/legal_consent.dart';
import 'package:parkiwell/legal/legal_document_screen.dart';
import 'package:parkiwell/legal/legal_update_screen.dart';
import 'package:parkiwell/motion_coach/motion_coach_consent.dart';
import 'package:parkiwell/motion_coach/motion_coach_home_screen.dart';
import 'package:parkiwell/motion_coach/motion_coach_preferences.dart';
import 'package:parkiwell/motion_coach/motion_disclosure.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_exercise_page.dart';
import 'package:parkiwell/motion_coach/motion_manual_page.dart';
import 'package:parkiwell/motion_coach/motion_coach_session.dart';
import 'package:parkiwell/motion_coach/motion_progress_screen.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:parkiwell/motion_coach/motion_report_controller.dart';
import 'package:parkiwell/motion_coach/motion_report_screen.dart';
import 'package:parkiwell/motion_coach/motion_report_source_sheet.dart';
import 'package:parkiwell/motion_coach/motion_routine_catalog.dart';
import 'package:parkiwell/motion_coach/motion_routine_results_screen.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/motion_coach/motion_session_intro_sheet.dart';
import 'package:parkiwell/motion_coach/motion_session_notices.dart';
import 'package:parkiwell/motion_coach/motion_session_screen.dart';
import 'package:parkiwell/motion_coach/motion_tutorial_instructor.dart';
import 'package:parkiwell/motion_coach/motion_tutorial_launcher.dart';
import 'package:parkiwell/motion_coach/motion_tutorial_screen.dart';
import 'package:parkiwell/motion_coach/motion_video_analyzer.dart';
import 'package:parkiwell/navbar.dart';
import 'package:parkiwell/profile/care_focus_view.dart';
import 'package:parkiwell/screens/account_screen.dart';
import 'package:parkiwell/screens/onboarding_flow.dart';
import 'package:parkiwell/screens/password_reset_sheet.dart';
import 'package:parkiwell/services/today_plan.dart';
import 'package:parkiwell/settings/account_page.dart';
import 'package:parkiwell/settings/appearance_page.dart';
import 'package:parkiwell/settings/backup_page.dart';
import 'package:parkiwell/settings/coaching_page.dart';
import 'package:parkiwell/settings/community_privacy_page.dart';
import 'package:parkiwell/settings/erase_page.dart';
import 'package:parkiwell/settings/help_page.dart';
import 'package:parkiwell/settings/reminders_page.dart';
import 'package:parkiwell/settings/restore_page.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/summary/health_summary_screen.dart';
import 'package:parkiwell/widgets/date_time_controls.dart';
import 'package:parkiwell/widgets/day_chooser.dart';
import 'package:parkiwell/widgets/edit_profile_sheet.dart';
import 'package:parkiwell/widgets/guide_dialog.dart';
import 'package:parkiwell/widgets/password_update_dialog.dart';
import 'package:parkiwell/widgets/recovery_log_sheet.dart';
import 'package:parkiwell/theme/app_icons.dart';

import 'account_snapshot_fixture.dart';
import 'fake_web_view.dart';
import 'home_bench.dart';
import 'motion_report_fixtures.dart';
import 'motion_session_fakes.dart';
import 'phone.dart';
import 'real_font.dart';
import 'semantics_roles.dart';

/// Each platform has its own switch, dialog name, and way back.
const phones = TargetPlatformVariant({
  TargetPlatform.iOS,
  TargetPlatform.android,
});

typedef Open = FutureOr<void> Function(BuildContext context);

/// Goes through the app as a screen reader does. A new page, sheet, or dialog
/// belongs in one of the lists below.
void main() {
  late HomeBench bench;
  final library = MotionReferenceLibrary();
  const exercise = seatedArmRaiseExercise;
  late final RoutineDefinition routine;
  late MotionSessionHistory results;

  setUpAll(() async {
    FakeWebViews.install();
    await loadAppFont();
    await library.templateFor(exercise.exerciseId);
    routine = await library.loadRoutine(seatedFoundationRoutine.routineAssetId);
  });

  setUp(() async {
    bench = HomeBench();
    final now = DateTime.now();
    DateTime daysAgo(int days, int hour) =>
        DateTime(now.year, now.month, now.day - days, hour, 5);
    bench
      ..store.firstTime = false
      ..store.name = 'Janet Rivera'
      ..addMedication('a', 'Levodopa', '08:00, 20:00')
      ..addMedication('b', 'Rasagiline')
      ..addDose('a', 'Levodopa', daysAgo(1, 8))
      ..addDose('a', 'Levodopa', daysAgo(2, 20), status: 'skipped')
      ..addSymptom(daysAgo(0, 1), 'Stiffness')
      ..addSymptom(daysAgo(1, 9), 'Tremor: left hand', 'Severe')
      ..addSymptom(daysAgo(9, 9), 'Tremor', 'Moderate')
      ..addVideo(daysAgo(1, 10), isSpeech: true)
      ..addVideo(daysAgo(2, 10), isSpeech: false)
      ..addCoachSession(daysAgo(3, 10));
    results = MotionSessionHistory();
    for (final stored
        in jsonDecode(
              File(
                'test/fixtures/stored-motion-results.v1.json',
              ).readAsStringSync(),
            )
            as List) {
      await results.add(
        MotionSessionRecord.fromJson(stored as Map<String, Object?>),
      );
    }
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 2)),
      );
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  /// Opens something from an empty page, which stands for the page below it.
  Future<void> openFrom(
    WidgetTester tester,
    Open open, {
    required Size size,
    required double scale,
  }) async {
    late BuildContext page;
    await pumpOnPhone(
      tester,
      Builder(
        builder: (context) {
          page = context;
          return const Scaffold(body: Text('The page below'));
        },
      ),
      size: size,
      textScale: scale,
      reduceMotion: true,
    );
    unawaited(Future.sync(() => open(page)));
    await settle(tester);
    expect(find.text('The page below').hitTestable(), findsNothing);
  }

  Open push(Widget Function() page) =>
      (context) => Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => page()));

  Open tab(AppTab tab, [TabView? view]) => push(() {
    final store = Singleton();
    view == null ? store.page = tab : store.openView(view);
    return const Navbar();
  });

  final pages = <String, Open>{
    'Home': tab(AppTab.home),
    'Symptoms': tab(AppTab.health, TabView.symptoms),
    'Medications': tab(AppTab.health, TabView.medications),
    'Practice': tab(AppTab.practice),
    'Community': tab(AppTab.community),
    'Profile': tab(AppTab.profile),
    'the Profile of a member': push(
      () => const Scaffold(body: ProfileScreen(readAccount: account)),
    ),
    'all symptoms': push(() => const LogScreen()),
    'a symptom': push(() => const EditLogScreen()),
    'all medications': push(() => const ScheduleScreen()),
    'a medication': push(() => const MedicationDetailScreen(scheduleId: 'a')),
    'the medication form': push(
      () => const EditScheduleScreen(scheduleId: 'a'),
    ),
    'the dose history': push(() => const DoseHistoryScreen()),
    'the health summary': push(() => const HealthSummaryScreen()),
    'the movement videos': push(() => const ExerciseScreen()),
    'the speech videos': push(() => const SpeechScreen()),
    'a movement video': push(
      () => ExerciseVideo(videoId: bench.store.exercises.keys.first),
    ),
    'a speech video': push(
      () => SpeechAudio(videoId: bench.store.speeches.keys.first),
    ),
    'Motion Coach': push(
      () => MotionCoachHomeScreen(
        library: library,
        history: MotionSessionHistory(),
        preferences: MotionCoachPreferences(),
      ),
    ),
    'the routines': push(
      () => MotionCoachHomeScreen(
        library: library,
        history: MotionSessionHistory(),
        preferences: MotionCoachPreferences(),
        showsRoutines: true,
      ),
    ),
    'an exercise': push(
      () => MotionExercisePage(exercise: exercise, library: library),
    ),
    'an exercise without the camera': push(
      () => const MotionManualPage(exercise: exercise),
    ),
    'the Motion Coach results': push(
      () => MotionProgressScreen(history: results),
    ),
    'an earlier report': push(
      () => StoredMotionReportScreen(
        record: results.entries.firstWhere((record) => record.report != null),
        history: results,
      ),
    ),
    'an earlier routine': push(
      () => MotionRoutineResultsScreen(
        title: seatedFoundationRoutine.title,
        record: results.entries.firstWhere((record) => record.report == null),
        history: results,
        isEarlier: true,
      ),
    ),
    'the focus': push(() => const HealthPrioritiesPage()),
    'the reminders': push(() => const RemindersPage()),
    'the appearance': push(() => const AppearancePage()),
    'the Motion Coach settings': push(() => const CoachingPage()),
    'the backup': push(() => const BackupPage(readAccount: account)),
    'the backup of a guest': push(
      () => BackupPage(readAccount: () => account(isGuest: true)),
    ),
    'the account': push(() => const AccountPage(readAccount: account)),
    'the community privacy': push(() => const CommunityPrivacyPage()),
    'the help': push(() => const HelpPage()),
    'erasing': push(() => const ErasePage(isGuest: true)),
    'restoring': push(() => const RestorePage()),
    'creating an account': push(() => const AccountScreen()),
    'new Terms': push(() => LegalUpdateScreen(onComplete: () {})),
    'the consent to an account': push(
      () => Scaffold(
        body: SingleChildScrollView(child: AccountConsentForm(onAgreed: () {})),
      ),
    ),
    'a legal document': push(
      () => const LegalDocumentScreen(type: LegalDocumentType.privacyPolicy),
    ),
  };

  final dose = PlannedDose(
    scheduleId: 'a',
    name: 'Levodopa',
    details: '1 tablet',
    slot: DateTime(2026, 12, 30, 8),
  );
  final sheets = <String, Open>{
    'a dose': (context) =>
        showDoseSheet(context, [dose], now: DateTime(2026, 12, 30, 9)),
    'a dose of any day': (context) =>
        recordAnyDose(context, DoseRecorder(settle: Duration.zero)),
    'the time': (context) => showParkiWellTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 8, minute: 0),
      title: 'Time taken',
    ),
    'the day': (context) => showDayChooser(
      context: context,
      title: 'When did you do it?',
      selected: DateTime(2026, 12, 30),
      first: DateTime(2020),
      last: DateTime(2026, 12, 30),
    ),
    'a symptom of your own': showCustomSymptomSheet,
    'a filter': (context) => showFilterSheet<int>(
      context,
      title: 'Show',
      selected: 1,
      options: const [
        FilterOption(0, 'All symptoms'),
        FilterOption(1, 'Tremor'),
      ],
    ),
    'the weekly goal': (context) => showGoalEditorSheet(
      context,
      speechGoal: 2,
      movementGoal: 3,
      onSave: (_, _) async => true,
    ),
    'what to record': showLogKindSheet,
    'which video to record': (context) => showSessionPickerSheet(
      context,
      singleton: bench.store,
      kind: LogKind.movementVideo,
    ),
    'another activity': (context) =>
        showOtherMovementSheet(context, bench.store),
    'when a session was': (context) => showRecoveryLogSheet(
      context: context,
      title: 'Seated workout',
      onSave: (_) async => 1,
    ),
    'the video filters': (context) => showLibraryFilters(
      context,
      sessions: [
        for (final MapEntry(:key, :value) in bench.store.exercises.entries)
          GuidedSession.fromCatalog(key, PracticeKind.movement, value),
      ],
      filter: const LibraryFilter(),
      onChanged: (_) {},
    ),
    'your name': showEditProfileSheet,
    'a new password': (context) => showPasswordResetSheet(
      context,
      initialEmail: 'janet@example.com',
      send: (_) async => null,
    ),
    'the documents': showLegalDocuments,
    'the consent to Motion Coach': (context) async {
      await ensureMotionCoachConsent(context);
    },
    'a routine': (context) => showMotionSessionIntro(
      context,
      description: seatedFoundationRoutine,
      routine: routine,
    ),
    'where a video comes from': (context) =>
        showVideoSourceSheet(context, exercise),
  };

  final dialogs = <String, Open>{
    'a question': (context) => confirmDelete(
      context,
      title: 'Delete this symptom?',
      message: 'You cannot undo this.',
      keepLabel: 'Keep symptom',
    ),
    'a guide': (context) => showGuideDialog(
      context,
      icon: AppIcons.info,
      title: 'About these videos',
      body: 'Choose a video.',
    ),
    'the review of a recording': showRecordingReview,
    'a changed password': showPasswordUpdateDialog,
    'leaving a session': (context) => askHowToLeave(
      context,
      repetitions: 2,
      isRecorded: true,
      wasPaused: false,
    ),
    'leaving out an exercise': (context) => askToSkip(
      context,
      exercise: exercise,
      next: motionExerciseById('seated_bilateral_elbow_flexion'),
      repetitions: 2,
    ),
    'the offer to see how it works': (context) async {
      await offerMotionTutorial(
        context,
        library: library,
        preferences: MotionCoachPreferences(),
      );
    },
  };

  for (final MapEntry(key: name, value: open) in {
    ...pages,
    ...sheets,
    ...dialogs,
  }.entries) {
    // Tall enough for lists that build only what is near the screen.
    for (final (scale, size) in const [
      (1.0, Size(402, 3000)),
      (largestText, Size(320, 9000)),
    ]) {
      testWidgets('$name reads well, at $scale', (tester) async {
        final handle = tester.ensureSemantics();
        await openFrom(tester, open, size: size, scale: scale);
        expect(badlyRead(tester), isEmpty);
        handle.dispose();
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 4));
      }, variant: phones);
    }
  }

  for (final MapEntry(key: name, value: open) in sheets.entries) {
    testWidgets('$name can be closed from its end', (tester) async {
      await openFrom(tester, open, size: smallPhone, scale: largestText);
      for (final state in tester.stateList<ScrollableState>(
        find.byType(Scrollable),
      )) {
        final position = state.position;
        if (position.axis == Axis.vertical) {
          position.jumpTo(position.maxScrollExtent);
        }
      }
      await tester.pump();
      expect(find.byTooltip('Close').hitTestable(), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await settle(tester);
      expect(find.text('The page below').hitTestable(), findsOneWidget);
    });
  }

  testWidgets('every stage of setup reads well', (tester) async {
    final handle = tester.ensureSemantics();
    for (final scale in [1.0, largestText]) {
      await pumpOnPhone(
        tester,
        OnboardingFlowScreen(onComplete: () {}),
        textScale: scale,
        reduceMotion: true,
      );
      await settle(tester);
      for (final next in ['Get started', 'Skip for now', 'Finish setup']) {
        expect(badlyRead(tester), isEmpty, reason: 'before "$next" at $scale');
        tester.semantics.tap(find.semantics.byLabel(next));
        await settle(tester);
      }
      // Without the agreement, setup stays on its last stage.
      expect(badlyRead(tester), isEmpty);
      await tester.pumpWidget(const SizedBox());
    }
    handle.dispose();
  });

  /// Checks what is on the screen now, at the size of a real phone.
  void readsWell(WidgetTester tester, String stage) =>
      expect(badlyRead(tester), isEmpty, reason: stage);

  for (final scale in [1.0, largestText]) {
    testWidgets('every stage of a live routine reads well, at $scale', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final camera = FakeCaptureDriver()..initializeGate = Completer<void>();
      final body = ArmRaises(camera);
      await pumpOnPhone(
        tester,
        MotionSessionScreen.routine(
          title: seatedFoundationRoutine.title,
          routine: routine,
          library: library,
          history: MotionSessionHistory(),
          driverFactory: () => camera,
          cueSpeaker: FakeCueSpeaker(),
          onSessionLogged: (_) async {},
        ),
        textScale: scale,
        reduceMotion: true,
      );
      readsWell(tester, 'while the camera starts');
      camera.initializeGate!.complete();
      await settle(tester);
      readsWell(tester, 'with nobody in view');
      body.wait(60, wellFramed: false);
      await tester.pump();
      readsWell(tester, 'on the way into position');
      body.settle();
      await tester.pump();
      readsWell(tester, 'in position');
      body.raiseHand();
      await tester.pump();
      readsWell(tester, 'in the countdown');
      await countDown(tester);
      readsWell(tester, 'at the start of the exercise');
      body.raise();
      await tester.pump(const Duration(seconds: 1));
      readsWell(tester, 'after a repetition');
      body.wait(30, wellFramed: false);
      await tester.pump(const Duration(seconds: 1));
      readsWell(tester, 'out of view');
      await tester.tap(find.byTooltip('Pause session'));
      await settle(tester);
      expect(find.text('Session paused'), findsOneWidget);
      readsWell(tester, 'in a pause');
      await tester.tap(find.text('Resume session'));
      await tester.pump();
      await startByHand(tester, body);
      for (var i = 0; i < routine.steps.first.targetRepetitions; i++) {
        body.raise();
      }
      await tester.pump(const Duration(seconds: 2));
      expect(find.text("I'm ready"), findsOneWidget);
      readsWell(tester, 'in a rest');
      handle.dispose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets('every step of the tutorial reads well, at $scale', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await LegalAcceptance.shared.give(LegalConsent.motionCoach);
      addTearDown(
        () => LegalAcceptance.shared.withdraw(LegalConsent.motionCoach),
      );
      final camera = FakeCaptureDriver();
      final body = ArmRaises(camera);
      final instructor = (await tester.runAsync(TutorialInstructor.load))!;
      Future<void> goOn(String label) async {
        final button = find.text(label);
        await tester.ensureVisible(button);
        await tester.tap(button);
        await settle(tester);
      }

      await pumpOnPhone(
        tester,
        MotionTutorialScreen(
          instructor: instructor,
          library: library,
          driverFactory: () => camera,
          cueSpeaker: FakeCueSpeaker(),
          preferences: MotionCoachPreferences(),
        ),
        textScale: scale,
        reduceMotion: true,
      );
      readsWell(tester, 'at the start');
      await goOn('Try it with the camera');
      readsWell(tester, 'before anyone is in view');
      body.settle();
      await tester.pump();
      readsWell(tester, 'in position');
      await goOn('Continue');
      readsWell(tester, 'before the sign');
      body.raiseHand();
      await tester.pump();
      readsWell(tester, 'in the countdown');
      await countDown(tester);
      readsWell(tester, 'before the movement');
      body
        ..raise()
        ..wait(12);
      await tester.pump(const Duration(seconds: 6));
      readsWell(tester, 'after the movement');
      await goOn('Continue');
      readsWell(tester, 'before the pause');
      await tester.tap(find.byTooltip('Pause session'));
      await settle(tester);
      readsWell(tester, 'in the pause');
      await goOn('Resume session');
      readsWell(tester, 'at the end');
      handle.dispose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets('every page of a report reads well, at $scale', (tester) async {
      final handle = tester.ensureSemantics();
      for (final (stage, exerciseId, samples)
          in <(String, String, List<MotionPoseSample>?)>[
            (
              'the report',
              exercise.exerciseId,
              replaySamples(exercise.exerciseId),
            ),
            (
              'another exercise',
              'seated_bilateral_forward_reach',
              replaySamples('seated_bilateral_elbow_flexion'),
            ),
            ('a video that cannot be read', exercise.exerciseId, null),
          ]) {
        final platform = FakeReportPlatform();
        await openFrom(
          tester,
          push(
            () => MotionReportScreen(
              request: MotionReportRequest(
                exercise: motionExerciseById(exerciseId),
                videoPath: '/tmp/parkiwell-no-video.mp4',
                source: MotionVideoSource.other,
              ),
              tools: platform.tools,
              library: library,
              history: MotionSessionHistory(),
              onSessionLogged: (_) async {},
            ),
          ),
          size: scale == 1 ? const Size(402, 9000) : const Size(320, 20000),
          scale: scale,
        );
        platform.progress(0.4);
        await settle(tester);
        readsWell(tester, 'while the app reads the video for $stage');
        samples == null
            ? platform.fail(MotionVideoFailure.unreadableFile)
            : platform.complete(analysisOf(samples));
        await settle(tester);
        readsWell(tester, stage);
        for (var i = 0; i < find.byType(MotionDisclosure).evaluate().length;) {
          final row = find.descendant(
            of: find.byType(MotionDisclosure).at(i++),
            matching: find.byType(InkWell),
          );
          await tester.tap(row.first);
          await settle(tester);
        }
        readsWell(tester, '$stage with every part open');
        await tester.pumpWidget(const SizedBox());
      }
      handle.dispose();
      await tester.pump(const Duration(seconds: 4));
    });
  }

  testWidgets('a video says what its play button belongs to', (tester) async {
    final handle = tester.ensureSemantics();
    await openFrom(
      tester,
      pages['a movement video']!,
      size: usualPhone,
      scale: 1,
    );
    expect(find.semantics.byLabel('Video player'), findsOne);
    handle.dispose();
  });
}
