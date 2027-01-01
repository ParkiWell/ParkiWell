import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Main/recovery.dart';
import 'package:parkiwell/Recovery/exercise.dart';
import 'package:parkiwell/Recovery/recovery_data.dart';
import 'package:parkiwell/Recovery/speech.dart';
import 'package:parkiwell/Recovery/suggested_video_card.dart';
import 'package:parkiwell/motion_coach/motion_coach_home_screen.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_exercise_page.dart';
import 'package:parkiwell/navbar.dart';
import 'package:parkiwell/services/care_focus.dart';
import 'package:parkiwell/services/practice_week.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/widgets/liquid_tab_bar.dart';
import 'package:parkiwell/widgets/modern_button.dart';
import 'package:parkiwell/widgets/motion_coach_entry.dart';
import 'package:parkiwell/widgets/practice_card.dart';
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

  Finder coachButton() => find.widgetWithText(ModernButton, 'View exercise');

  const ways = [
    'Movement videos',
    'Motion Coach exercises',
    'Motion Coach routines',
    'Speech videos',
  ];

  /// The filled buttons of the page.
  Iterable<String> filled(WidgetTester tester) => [
    for (final button in tester.widgetList<ModernButton>(
      find.byType(ModernButton),
    ))
      if (!button.isOutlined) button.text,
  ];

  testWidgets('a new person starts with a named exercise', (tester) async {
    await pumpPlan(tester);
    expect(find.byType(SuggestedVideoCard), findsNothing);
    expect(find.text('Suggested exercise: Arm raises'), findsOneWidget);
    expect(find.text(motionCoachIntro), findsOneWidget);
    expect(filled(tester), ['View exercise']);

    await tester.tap(coachButton());
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<MotionExercisePage>(find.byType(MotionExercisePage))
          .exercise,
      seatedArmRaiseExercise,
    );
  });

  testWidgets('a returning person gets the next exercise and one button', (
    tester,
  ) async {
    addExercise(seatedArmRaiseExercise, noon);
    final next = RecoverySnapshot.read(singleton).leadExercise!;
    expect(next, isNot(seatedArmRaiseExercise));
    await pumpPlan(tester);
    expect(find.text('Suggested next: ${next.shortTitle}'), findsOneWidget);
    expect(find.text('Completed today: Arm raises'), findsOneWidget);
    expect(filled(tester), ['View exercise']);
    // The rows below the card open all exercises.
    expect(find.text('All exercises'), findsNothing);
  });

  testWidgets('a speech session leads for someone who put speech first', (
    tester,
  ) async {
    await CareFocusStore.shared.save({
      CareFocus.speech,
    }, first: CareFocus.speech);
    await pumpPlan(tester);

    expect(filled(tester), ['View video']);
    expect(find.byType(PracticeCard), findsNothing);
    // Speech is first in the list and in the goals as well.
    expect(
      top(tester, 'Speech videos'),
      lessThan(top(tester, 'Movement videos')),
    );
    final goals = tester.widgetList<WeeklyGoalProgress>(
      find.byType(WeeklyGoalProgress),
    );
    expect(goals.map((goal) => goal.label), ['Speech', 'Movement']);

    await tester.tap(find.text('View video'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(videos.loaded.single.pathSegments.last, isIn(singleton.speeches));
  });

  testWidgets(
    'a video leads where the device has no Motion Coach',
    (tester) async {
      await pumpPlan(tester);
      expect(find.byType(PracticeCard), findsNothing);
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
    // The suggestion and the week come before them, and nothing repeats them.
    expect(top(tester, 'This week'), lessThan(tops.first));
    expect(find.text('Suggested videos'), findsNothing);
  });

  for (final (way, isOpen) in [
    (ways[0], (Widget page) => page is ExerciseScreen),
    (ways[1], (Widget page) => page is MotionCoachHomeScreen),
    (
      ways[2],
      (Widget page) => page is MotionCoachHomeScreen && page.showsRoutines,
    ),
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

  testWidgets('the rows say what an exercise, a routine, and a video need', (
    tester,
  ) async {
    await pumpPlan(tester);
    for (final need in [
      'Practice with or without the camera',
      'Follow several exercises with camera feedback',
      'Seated and standing workouts',
      'Voice exercises and speech lessons',
    ]) {
      expect(find.text(need), findsOneWidget);
    }
  });

  testWidgets('the way that needs no camera shows without a scroll', (
    tester,
  ) async {
    await pumpPlan(tester);
    expect(find.text('Movement videos').hitTestable(), findsOneWidget);
  });

  testWidgets('only the title of the week is a heading', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpPlan(tester);
    expect(
      tester.getSemantics(find.text('This week')),
      isSemantics(label: 'This week', isHeader: true),
    );
    semantics.dispose();
  });

  test('a talk about speech is never suggested', () async {
    await CareFocusStore.shared.save({
      CareFocus.speech,
    }, first: CareFocus.speech);
    // Every speech exercise was completed more often than any talk.
    for (var round = 0; round < 60; round++) {
      final data = RecoverySnapshot.read(singleton);
      expect(data.leadVideo!.isTalk, isFalse);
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
    expect(find.text('1 of 2 sessions'), findsOneWidget);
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

    // One goal of zero is no goal, and the other one is unchanged.
    singleton.weeklySpeechExerciseGoal = 3;
    await pumpPlan(tester);
    expect(find.text('No sessions yet'), findsOneWidget);
    expect(find.text('0 of 3 sessions'), findsOneWidget);
  });

  testWidgets('an activity can be added from the first view', (tester) async {
    singleton
      ..weeklyPhysicalExerciseGoal = 4
      ..weeklySpeechExerciseGoal = 2;
    await pumpPlan(tester);
    // The floating bar covers the last 100 points.
    expect(
      tester.getBottomLeft(find.text('Log an activity')).dy,
      lessThan(usualPhone.height - 100),
    );
    expect(top(tester, 'This week'), lessThan(top(tester, 'Log an activity')));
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
          await pumpOnPhone(
            tester,
            Navbar(key: UniqueKey()),
            size: size,
            textScale: largestText,
          );
          await tester.pump(const Duration(seconds: 1));
          final button = first == null
              ? coachButton()
              : find.widgetWithText(ModernButton, 'View video');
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
