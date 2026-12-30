import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Main/recovery.dart';
import 'package:parkiwell/Recovery/exercise.dart';
import 'package:parkiwell/Recovery/recovery_data.dart';
import 'package:parkiwell/Recovery/speech.dart';
import 'package:parkiwell/Recovery/suggested_video_card.dart';
import 'package:parkiwell/motion_coach/motion_coach_home_screen.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:parkiwell/navbar.dart';
import 'package:parkiwell/services/care_focus.dart';
import 'package:parkiwell/services/practice_week.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/widgets/liquid_tab_bar.dart';
import 'package:parkiwell/widgets/modern_button.dart';
import 'package:parkiwell/widgets/motion_coach_entry.dart';
import 'package:parkiwell/widgets/weekly_goal.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_web_view.dart';
import 'phone.dart';
import 'real_font.dart';
import 'whole_words.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Singleton singleton;
  late FakeWebViews videos;
  final now = DateTime.now();
  final noon = DateTime(now.year, now.month, now.day, 12, 1);

  setUpAll(() async {
    videos = FakeWebViews.install();
    SharedPreferences.setMockInitialValues(<String, Object>{
      'parkiwell_main_tutorial_completed_v1': true,
    });
    singleton = Singleton()..firstTime = false;
    await loadAppFont();
  });

  setUp(() async {
    videos.loaded.clear();
    singleton
      ..page = AppTab.practice
      ..weeklyPhysicalExerciseGoal = 4
      ..weeklySpeechExerciseGoal = 4
      ..recoverySessions.clear();
    await CareFocusStore.shared.save({});
  });

  void add(
    String videoId,
    DateTime at, {
    String title = 'Session',
    String type = Singleton.recoveryTypePhysical,
  }) => singleton.recoverySessions.add(<String, dynamic>{
    'id': '$videoId-$at',
    'type': type,
    'video_id': videoId,
    'title': title,
    'completed_at': at.toIso8601String(),
  });

  void addExercise(MotionExerciseDefinition exercise, DateTime at) => add(
    motionVideoId(manualExerciseId(exercise)),
    at,
    title: 'Motion coach: ${exercise.shortTitle}',
  );

  Future<void> pumpPlan(
    WidgetTester tester, {
    Size size = usualPhone,
    double textScale = 1,
  }) async {
    await tester.runAsync(MotionReferenceLibrary.shared.loadGuidePoses);
    await pumpOnPhone(
      tester,
      Scaffold(body: RecoveryScreen(key: UniqueKey())),
      size: size,
      textScale: textScale,
    );
    await tester.pumpAndSettle();
  }

  double top(WidgetTester tester, String text) =>
      tester.getTopLeft(find.text(text)).dy;

  bool isFilled(WidgetTester tester, Finder button) {
    final shown = tester.widget<ModernButton>(button);
    return !shown.isTinted && !shown.isOutlined;
  }

  Finder coachButton() => find
      .descendant(
        of: find.byType(MotionCoachEntry),
        matching: find.byType(ModernButton),
      )
      .first;

  const ways = [
    'Motion Coach exercises',
    'Motion Coach routines',
    'Movement videos',
    'Speech videos',
  ];

  testWidgets('Motion Coach leads the page with the one filled button', (
    tester,
  ) async {
    await pumpPlan(tester);
    expect(find.text('Choose an exercise'), findsOneWidget);
    expect(find.byType(SuggestedVideoCard), findsNothing);
    expect(isFilled(tester, coachButton()), isTrue);
    expect(
      tester.getTopLeft(find.byType(MotionCoachEntry)).dy,
      lessThan(top(tester, 'Ways to practice')),
    );
  });

  testWidgets('a speech session leads for someone who put speech first', (
    tester,
  ) async {
    await CareFocusStore.shared.save({
      CareFocus.speech,
    }, first: CareFocus.speech);
    await pumpPlan(tester);

    final view = find.widgetWithText(ModernButton, 'View session');
    expect(isFilled(tester, view), isTrue);
    expect(isFilled(tester, coachButton()), isFalse);
    expect(
      tester.getTopLeft(view).dy,
      lessThan(tester.getTopLeft(find.byType(MotionCoachEntry)).dy),
    );
    // Speech is first in the list and in the goals as well.
    expect(
      top(tester, 'Speech videos'),
      lessThan(top(tester, 'Movement videos')),
    );
    final goals = tester.widgetList<WeeklyGoalProgress>(
      find.byType(WeeklyGoalProgress),
    );
    expect(goals.map((goal) => goal.label), ['Speech', 'Movement']);

    await tester.tap(view);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(videos.loaded.single.pathSegments.last, isIn(singleton.speeches));
  });

  testWidgets(
    'a video leads where the device has no Motion Coach',
    (tester) async {
      await pumpPlan(tester);
      expect(find.byType(MotionCoachEntry), findsNothing);
      expect(find.textContaining('Motion Coach'), findsNothing);
      final card = tester.widget<SuggestedVideoCard>(
        find.byType(SuggestedVideoCard),
      );
      expect(card.session.kind, PracticeKind.movement);
    },
    variant: const TargetPlatformVariant({TargetPlatform.macOS}),
  );

  testWidgets('each way to practice has one name and one row', (tester) async {
    await pumpPlan(tester);
    for (final way in ways) {
      expect(find.text(way), findsOneWidget);
    }
    final tops = [for (final way in ways) top(tester, way)];
    expect(tops, [...tops]..sort());
    // The week and one more video of each kind come after them.
    expect(tops.last, lessThan(top(tester, "This week's practice")));
    expect(
      top(tester, "This week's practice"),
      lessThan(top(tester, 'Suggested videos')),
    );
  });

  for (final (way, isOpen) in [
    (ways[0], (Widget page) => page is MotionCoachHomeScreen),
    (
      ways[1],
      (Widget page) => page is MotionCoachHomeScreen && page.showsRoutines,
    ),
    (ways[2], (Widget page) => page is ExerciseScreen),
    (ways[3], (Widget page) => page is SpeechScreen),
  ]) {
    testWidgets('"$way" opens its own page', (tester) async {
      await pumpPlan(tester);
      await tester.ensureVisible(find.text(way));
      await tester.pumpAndSettle();
      await tester.tap(find.text(way));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byWidgetPredicate(isOpen), findsOneWidget);
    });
  }

  group('the reason for the suggested exercise', () {
    const reason = 'Counts toward your weekly movement goal.';

    Future<bool> isShown(WidgetTester tester) async {
      await pumpPlan(tester);
      return find.text(reason).evaluate().isNotEmpty;
    }

    testWidgets('is the weekly goal while it is open', (tester) async {
      addExercise(
        seatedArmRaiseExercise,
        noon.subtract(const Duration(days: 8)),
      );
      expect(await isShown(tester), isTrue);
    });

    testWidgets('is absent when another exercise would not count', (
      tester,
    ) async {
      addExercise(seatedArmRaiseExercise, noon);
      expect(await isShown(tester), isFalse);
    });

    testWidgets('is absent without a goal and after it is reached', (
      tester,
    ) async {
      addExercise(
        seatedArmRaiseExercise,
        noon.subtract(const Duration(days: 8)),
      );
      singleton.weeklyPhysicalExerciseGoal = 0;
      expect(await isShown(tester), isFalse);

      singleton.weeklyPhysicalExerciseGoal = 1;
      add('4wB43bbSdm8', noon);
      expect(await isShown(tester), isFalse);
    });

    testWidgets('is absent for a person who has not started', (tester) async {
      expect(await isShown(tester), isFalse);
    });
  });

  test('a talk about speech is never suggested', () async {
    await CareFocusStore.shared.save({
      CareFocus.speech,
    }, first: CareFocus.speech);
    // Every speech exercise was completed more often than any talk.
    for (var round = 0; round < 60; round++) {
      final data = RecoverySnapshot.read(singleton);
      final offered = [data.leadVideo!, ...data.videos];
      expect(offered.where((session) => session.isTalk), isEmpty);
      expect(
        offered.map((session) => session.videoId).toSet(),
        hasLength(offered.length),
      );
      add(
        data.leadVideo!.videoId,
        noon.subtract(Duration(hours: 60 - round)),
        type: Singleton.recoveryTypeSpeech,
      );
    }
  });

  testWidgets('exercises of one day fill the goal once, and the page says so', (
    tester,
  ) async {
    singleton.weeklyPhysicalExerciseGoal = 2;
    addExercise(seatedArmRaiseExercise, noon);
    await pumpPlan(tester);
    expect(find.text(exerciseCountRule), findsNothing);

    addExercise(seatedHeelRaiseExercise, noon.add(const Duration(minutes: 3)));
    await pumpPlan(tester);
    expect(find.text('1 of 2 sessions completed'), findsOneWidget);
    expect(find.text(exerciseCountRule), findsOneWidget);
  });

  testWidgets('a goal of zero leaves every way to practice in place', (
    tester,
  ) async {
    singleton
      ..weeklyPhysicalExerciseGoal = 0
      ..weeklySpeechExerciseGoal = 0;
    await pumpPlan(tester);
    for (final way in ways) {
      expect(find.text(way), findsOneWidget);
    }
    expect(find.text('Set goals'), findsOneWidget);
    expect(find.text('Suggested videos'), findsOneWidget);

    // One goal of zero is no goal, and the other one is unchanged.
    singleton.weeklySpeechExerciseGoal = 3;
    await pumpPlan(tester);
    expect(find.text('No goal set'), findsOneWidget);
    expect(find.text('0 of 3 sessions completed'), findsOneWidget);
  });

  group('at the largest text', () {
    for (final size in const [smallPhone, Size(375, 667), usualPhone]) {
      for (final (name, first, isReturning) in [
        ('a new person', null, false),
        ('Motion Coach', null, true),
        ('a speech session', CareFocus.speech, true),
      ]) {
        testWidgets('the main button for $name is in the first view of '
            '${size.width.toInt()} points', (tester) async {
          if (first != null) {
            await CareFocusStore.shared.save({first}, first: first);
          }
          if (isReturning) {
            addExercise(
              seatedArmRaiseExercise,
              noon.subtract(const Duration(days: 8)),
            );
          }
          await tester.runAsync(MotionReferenceLibrary.shared.loadGuidePoses);
          await pumpOnPhone(
            tester,
            Navbar(key: UniqueKey()),
            size: size,
            textScale: largestText,
          );
          await tester.pump(const Duration(seconds: 1));
          final button = first == null
              ? coachButton()
              : find.widgetWithText(ModernButton, 'View session');
          expect(
            tester.getRect(button).bottom,
            lessThanOrEqualTo(tester.getRect(find.byType(LiquidTabBar)).top),
          );
          expect(tester.takeException(), isNull);
        });
      }

      testWidgets('no word breaks at ${size.width.toInt()} points', (
        tester,
      ) async {
        addExercise(seatedArmRaiseExercise, noon);
        addExercise(seatedHeelRaiseExercise, noon);
        for (final first in [null, CareFocus.speech]) {
          await CareFocusStore.shared.save({?first}, first: first);
          await pumpPlan(tester, size: size, textScale: largestText);
          expect(splitWords(tester), isEmpty);
          expect(tester.takeException(), isNull);
        }
      });
    }
  });
}
