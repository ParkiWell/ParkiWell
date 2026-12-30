import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Recovery/exercise.dart';
import 'package:parkiwell/Recovery/exerciseVideo.dart';
import 'package:parkiwell/Recovery/recovery_data.dart';
import 'package:parkiwell/Recovery/recovery_library_screen.dart';
import 'package:parkiwell/Recovery/speech.dart';
import 'package:parkiwell/Recovery/speechAudio.dart';
import 'package:parkiwell/community/community_widgets.dart' show ChoicePill;
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_exercise_page.dart';
import 'package:parkiwell/services/practice_week.dart' show speechTalks;
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/widgets/recovery_lesson_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_web_view.dart';
import 'phone.dart';
import 'real_font.dart';
import 'whole_words.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Singleton singleton;
  const tall = Size(402, 4000);

  setUpAll(() async {
    FakeWebViews.install();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    singleton = Singleton();
    await loadAppFont();
  });

  setUp(() => singleton.recoverySessions.clear());

  List<GuidedSession> shown(WidgetTester tester) => [
    for (final card in tester.widgetList<RecoveryLessonCard>(
      find.byType(RecoveryLessonCard),
    ))
      card.session,
  ];

  Future<void> pumpPage(
    WidgetTester tester,
    Widget page, {
    Size size = tall,
    double textScale = 1,
  }) async {
    await pumpOnPhone(tester, page, size: size, textScale: textScale);
    // A video page keeps its spinner, so it does not settle.
    await tester.pump(const Duration(seconds: 1));
  }

  RecoveryLibraryScreen library(
    Map<String, List<String>> catalog, {
    bool Function(String)? hasMotionCoach,
    int Function(String)? count,
  }) => RecoveryLibraryScreen(
    kind: PracticeKind.movement,
    title: 'Movement videos',
    guideTitle: 'About',
    guideBody: 'About.',
    catalog: catalog,
    sessionCountForVideo: count ?? (_) => 0,
    hasMotionCoach: hasMotionCoach,
  );

  testWidgets('a video completed meanwhile says so on return', (tester) async {
    var count = 0;
    await pumpPage(
      tester,
      library(const {
        'c': ['Walk', '', '12:00'],
      }, count: (_) => count),
    );
    int shownCount() => tester
        .widget<RecoveryLessonCard>(find.byType(RecoveryLessonCard))
        .sessionCount;
    expect(shownCount(), 0);
    count = 1;
    // A new goal changes the version of the records as a new session does.
    await tester.runAsync(
      () => singleton.setTherapyGoals(weeklySpeech: 1, weeklyPhysical: 1),
    );
    // The store tells its listeners after a frame.
    await tester.pump();
    await tester.pump();
    expect(shownCount(), 1);
  });

  testWidgets('each length starts with its shortest video', (tester) async {
    await pumpPage(
      tester,
      library(const {
        'c': ['Walk', '', '12:00'],
        'a': ['Stretch', '', '5:00'],
        'd': ['Balance', '', '12:30'],
        'e': ['Dance', '', '45:00'],
      }),
    );
    expect(shown(tester).map((session) => session.title), [
      'Stretch',
      'Balance',
      'Walk',
      'Dance',
    ]);
  });

  testWidgets('the search reads the title, the text, and the source', (
    tester,
  ) async {
    await pumpPage(
      tester,
      library(const {
        'a': ['Morning stretch', 'For stiff shoulders.', '5:00', 'Source: A'],
        'b': ['Balance', 'With a counter.', '9:00', 'Source: Davis Center'],
      }),
    );
    Future<List<String>> search(String words) async {
      await tester.enterText(find.byType(TextField), words);
      await tester.pump();
      return [for (final session in shown(tester)) session.videoId];
    }

    expect(await search('SHOULDERS stretch'), ['a']);
    expect(find.text('1 video · "SHOULDERS stretch"'), findsOneWidget);
    expect(await search('davis'), ['b']);
    expect(await search('swimming'), isEmpty);
    expect(find.text('No matching videos'), findsOneWidget);

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pump();
    expect(shown(tester), hasLength(2));
    expect(find.text('Clear filters'), findsNothing);
  });

  testWidgets('the active filters stay visible until they are cleared', (
    tester,
  ) async {
    await pumpPage(tester, const ExerciseScreen());
    expect(find.text('Clear filters'), findsNothing);
    await tester.tap(find.text('Seated or chair'));
    await tester.tap(find.widgetWithText(ChoicePill, 'Under 15 min'));
    await tester.pump();
    final count = shown(tester).length;
    expect(
      find.text('$count videos · Under 15 min · Seated or chair'),
      findsOneWidget,
    );

    await tester.tap(find.text('Clear filters'));
    await tester.pump();
    expect(shown(tester), hasLength(singleton.exercises.length));
  });

  testWidgets('Motion Coach is a filter where the catalog has an exercise', (
    tester,
  ) async {
    await pumpPage(tester, const ExerciseScreen());
    await tester.tap(find.widgetWithText(ChoicePill, 'Motion Coach available'));
    await tester.pump();
    expect(shown(tester), isNotEmpty);
    for (final session in shown(tester)) {
      expect(motionExerciseForVideo(session.videoId), isNotNull);
    }
  });

  testWidgets(
    'a device without Motion Coach has no such filter',
    (tester) async {
      await pumpPage(tester, const ExerciseScreen());
      expect(find.text('Motion Coach available'), findsNothing);
    },
    variant: const TargetPlatformVariant({TargetPlatform.macOS}),
  );

  testWidgets('a filter that no video matches is not offered', (tester) async {
    await pumpPage(
      tester,
      library(const {
        'a': ['Walk', '', '12:00'],
      }, hasMotionCoach: (_) => false),
    );
    expect(
      tester.widgetList<ChoicePill>(find.byType(ChoicePill)).single.label,
      'Under 15 min',
    );
  });

  testWidgets('talks have a section of their own at the end', (tester) async {
    await pumpPage(tester, const SpeechScreen());
    final heading = tester.getTopLeft(find.text('Learn about speech')).dy;
    for (final card in find.byType(RecoveryLessonCard).evaluate()) {
      final session = (card.widget as RecoveryLessonCard).session;
      expect(
        tester.getTopLeft(find.byWidget(card.widget)).dy > heading,
        speechTalks.contains(session.videoId),
        reason: session.title,
      );
    }
    expect(
      shown(tester).where((session) => session.isTalk),
      hasLength(speechTalks.length),
    );
    expect(shown(tester), hasLength(singleton.speeches.length));
  });

  testWidgets('a talk has nothing to mark as complete', (tester) async {
    await pumpPage(tester, SpeechAudio(videoId: speechTalks.first));
    expect(find.text('Mark as complete'), findsNothing);
    expect(
      find.textContaining("doesn't count toward your weekly goal"),
      findsOneWidget,
    );
    await pumpPage(
      tester,
      SpeechAudio(key: UniqueKey(), videoId: 'dzKy4vKp5_I'),
    );
    expect(find.text('Mark as complete'), findsOneWidget);
  });

  group('after a video', () {
    Future<void> complete(WidgetTester tester, String videoId) async {
      await pumpPage(
        tester,
        ExerciseVideo(key: UniqueKey(), videoId: videoId),
        size: const Size(402, 2400),
      );
      expect(find.text('Practice arm raises'), findsNothing);
      await tester.tap(find.text('Mark as complete'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.runAsync(() async {
        await tester.tap(find.text('Add to history'));
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Added to history'), findsOneWidget);
      expect(singleton.recoverySessions.last['video_id'], videoId);
    }

    testWidgets('the one matching exercise is offered', (tester) async {
      await complete(tester, 'AZV3_NfcpVs');
      await tester.tap(find.text('Practice arm raises'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(
        tester
            .widget<MotionExercisePage>(find.byType(MotionExercisePage))
            .exercise,
        seatedArmRaiseExercise,
      );
    });

    testWidgets('nothing is offered without a match', (tester) async {
      expect(motionExerciseForVideo('4wB43bbSdm8'), isNull);
      await complete(tester, '4wB43bbSdm8');
      expect(find.textContaining(RegExp('^Practice ')), findsNothing);
    });
  });

  testWidgets('at the largest text the filters open in a sheet', (
    tester,
  ) async {
    await pumpPage(
      tester,
      const ExerciseScreen(),
      size: smallPhone,
      textScale: largestText,
    );
    expect(find.byType(ChoicePill), findsNothing);
    await tester.tap(find.text('Filters'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Under 15 min'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show videos'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Under 15 min'), findsOneWidget);
    expect(find.text('Clear filters'), findsOneWidget);
  });

  testWidgets('no word breaks at the largest text', (tester) async {
    for (final size in const [smallPhone, Size(375, 667)]) {
      for (final page in [
        const ExerciseScreen(),
        const SpeechScreen(),
        const ExerciseVideo(videoId: 'AZV3_NfcpVs'),
        SpeechAudio(videoId: speechTalks.first),
      ]) {
        await pumpPage(
          tester,
          KeyedSubtree(key: UniqueKey(), child: page),
          size: size,
          textScale: largestText,
        );
        for (var step = 0; step < 24; step++) {
          expect(splitWords(tester), isEmpty);
          await tester.drag(
            find.byType(Scrollable).first,
            const Offset(0, -350),
          );
          await tester.pump(const Duration(milliseconds: 600));
        }
        expect(tester.takeException(), isNull);
      }
    }
  });
}
