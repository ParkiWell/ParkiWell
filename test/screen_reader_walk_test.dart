import 'dart:async';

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
import 'package:parkiwell/home/dose_sheet.dart';
import 'package:parkiwell/legal/legal_consent.dart';
import 'package:parkiwell/legal/legal_document_screen.dart';
import 'package:parkiwell/legal/legal_update_screen.dart';
import 'package:parkiwell/motion_coach/motion_coach_consent.dart';
import 'package:parkiwell/motion_coach/motion_coach_home_screen.dart';
import 'package:parkiwell/motion_coach/motion_coach_preferences.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_exercise_page.dart';
import 'package:parkiwell/motion_coach/motion_manual_page.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:parkiwell/motion_coach/motion_report_source_sheet.dart';
import 'package:parkiwell/motion_coach/motion_routine_catalog.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/motion_coach/motion_session_intro_sheet.dart';
import 'package:parkiwell/motion_coach/motion_session_notices.dart';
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

  setUpAll(() async {
    FakeWebViews.install();
    await loadAppFont();
    await library.templateFor(exercise.exerciseId);
    await library.loadGuidePoses();
    routine = await library.loadRoutine(seatedFoundationRoutine.routineAssetId);
    await library.loadDemonstration(exercise.exerciseId);
  });

  setUp(() {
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
      canFinish: true,
      isRecorded: true,
      wasPaused: false,
    ),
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
    // The dose sheet still scrolls as a whole.
    if (name == 'a dose') continue;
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
