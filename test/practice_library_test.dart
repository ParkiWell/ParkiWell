import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Recovery/exercise.dart';
import 'package:parkiwell/Recovery/exerciseVideo.dart';
import 'package:parkiwell/Recovery/library_filter.dart';
import 'package:parkiwell/Recovery/recovery_data.dart';
import 'package:parkiwell/Recovery/recovery_library_screen.dart';
import 'package:parkiwell/Recovery/speech.dart';
import 'package:parkiwell/Recovery/speechAudio.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_exercise_page.dart';
import 'package:parkiwell/navbar.dart';
import 'package:parkiwell/services/practice_week.dart' show speechTalks;
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/widgets/choice_row.dart';
import 'package:parkiwell/widgets/modern_button.dart';
import 'package:parkiwell/widgets/recovery_lesson_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_web_view.dart';
import 'phone.dart';
import 'real_font.dart';
import 'whole_words.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Singleton singleton;
  late FakeWebViews videos;
  const tall = Size(402, 4000);

  setUpAll(() async {
    videos = FakeWebViews.install();
    SharedPreferences.setMockInitialValues(<String, Object>{
      'parkiwell_main_tutorial_completed_v1': true,
    });
    singleton = Singleton();
    await loadAppFont();
  });

  setUp(() {
    singleton.recoverySessions.clear();
    videos.loaded.clear();
  });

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
    expect(find.text('1 video'), findsOneWidget);
    expect(await search('davis'), ['b']);
    expect(await search('swimming'), isEmpty);
    expect(find.text('No matching videos'), findsOneWidget);
    // No filter is on, so nothing asks to remove one.
    expect(find.text('Try a different search.'), findsOneWidget);

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pump();
    expect(shown(tester), hasLength(2));
    expect(find.text('2 videos'), findsOneWidget);
    expect(find.text('Show all 2 videos'), findsNothing);
  });

  /// The rows of the sheet with their numbers, such as "Any duration, 13 videos".
  List<String> choices(WidgetTester tester) => [
    for (final row in tester.widgetList<ChoiceRow>(find.byType(ChoiceRow)))
      row.semanticLabel!,
  ];

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  const headings = ['Under 15 minutes', '15 to 30 minutes', 'Over 30 minutes'];

  testWidgets('the filter sheet counts what each choice would show', (
    tester,
  ) async {
    await pumpPage(tester, const ExerciseScreen());
    for (final heading in headings) {
      expect(find.text(heading), findsOneWidget);
    }
    await tapText(tester, 'Filters');
    expect(choices(tester), [
      'Any duration, 13 videos',
      'Under 15 minutes, 3 videos',
      '15 to 30 minutes, 6 videos',
      'Over 30 minutes, 4 videos',
      'Seated or with a chair, 5 videos',
    ]);
    expect(find.text('Show 13 videos'), findsOneWidget);

    await tapText(tester, 'Seated or with a chair');
    expect(choices(tester), [
      'Any duration, 5 videos',
      'Under 15 minutes, 2 videos',
      '15 to 30 minutes, 2 videos',
      'Over 30 minutes, 1 video',
      'Seated or with a chair, 5 videos',
    ]);
    await tapText(tester, 'Over 30 minutes');
    expect(find.text('Show 1 video'), findsOneWidget);
    await tapText(tester, 'Under 15 minutes');
    await tapText(tester, 'Show 2 videos');

    expect(shown(tester).map((session) => session.title), [
      'Seated Workout',
      "Sit 'n' Fit Workout",
    ]);
    expect(find.text('Filters (2)'), findsOneWidget);
    expect(
      find.text(
        '2 videos \u00B7 Under\u00A015\u00A0min \u00B7 '
        'Seated\u00A0or\u00A0with\u00A0a\u00A0chair',
      ),
      findsOneWidget,
    );
    // The headings would only repeat the filter.
    for (final heading in headings) {
      expect(find.text(heading), findsNothing);
    }
  });

  testWidgets('a filtered list ends with the way back to every video', (
    tester,
  ) async {
    await pumpPage(tester, const ExerciseScreen());
    await tapText(tester, 'Filters');
    await tapText(tester, 'Under 15 minutes');
    // Closing the sheet another way keeps the choice.
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(shown(tester), hasLength(3));

    await tapText(tester, 'Show all 13 videos');
    expect(shown(tester), hasLength(singleton.exercises.length));
    expect(find.text('Filters'), findsOneWidget);
    expect(find.text('Show all 13 videos'), findsNothing);
  });

  testWidgets('no choice of the filter sheet moves the others', (tester) async {
    await pumpPage(tester, const ExerciseScreen(), size: usualPhone);
    await tapText(tester, 'Filters');
    List<Rect> places() => [
      for (final row in find.byType(ChoiceRow).evaluate())
        tester.getRect(find.byWidget(row.widget)),
    ];
    TextActionButton reset() => tester.widget<TextActionButton>(
      find.widgetWithText(TextActionButton, 'Reset filters'),
    );
    final before = places();
    expect(reset().onPressed, isNull);

    await tapText(tester, 'Under 15 minutes');
    expect(places(), before);
    await tapText(tester, 'Seated or with a chair');
    expect(places(), before);
    await tapText(tester, 'Reset filters');
    expect(places(), before);
    expect(find.text('Show 13 videos'), findsOneWidget);
    expect(reset().onPressed, isNull);
  });

  testWidgets('filters stay while a video is open', (tester) async {
    await pumpPage(tester, const ExerciseScreen());
    await tapText(tester, 'Filters');
    await tapText(tester, 'Under 15 minutes');
    await tapText(tester, 'Show 3 videos');

    await tester.tap(find.text('Seated Workout'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(videos.loaded.single.pathSegments.last, '4wB43bbSdm8');
    await tester.tap(find.byTooltip('Back'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(shown(tester), hasLength(3));
    expect(find.text('Filters (1)'), findsOneWidget);
  });

  testWidgets('keyboard focus returns to Filters when the sheet closes', (
    tester,
  ) async {
    await pumpPage(tester, const ExerciseScreen(), size: usualPhone);
    bool isOnFilters() {
      final context = FocusManager.instance.primaryFocus?.context;
      return context != null &&
          find
              .ancestor(
                of: find.byElementPredicate((element) => element == context),
                matching: find.widgetWithText(TextButton, 'Filters'),
              )
              .evaluate()
              .isNotEmpty;
    }

    for (var step = 0; step < 8 && !isOnFilters(); step++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(isOnFilters(), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(ChoiceRow), findsNothing);
    expect(isOnFilters(), isTrue);
  });

  testWidgets('a screen reader hears the result of a filter', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpPage(tester, const ExerciseScreen(), size: usualPhone);
    expect(
      tester.getSemantics(find.text('13 videos')),
      isSemantics(label: '13 videos', isLiveRegion: true),
    );
    expect(
      tester.getSemantics(find.byType(TextField)),
      isSemantics(label: 'Search movement videos', isTextField: true),
    );
    await tester.enterText(find.byType(TextField), 'workout');
    // The hint fades out.
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.byType(TextField)),
      isSemantics(label: 'Search movement videos', value: 'workout'),
    );
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pump();
    await tapText(tester, 'Filters');
    expect(
      tester.getSemantics(find.bySemanticsLabel('Any duration, 13 videos')),
      isSemantics(
        isButton: true,
        isChecked: true,
        isInMutuallyExclusiveGroup: true,
      ),
    );
    await tapText(tester, 'Seated or with a chair');
    await tapText(tester, 'Show 5 videos');
    expect(find.bySemanticsLabel('Filters, 1 selected'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a filter that no video matches is not offered', (tester) async {
    await pumpPage(
      tester,
      library(const {
        'a': ['Walk', '', '12:00'],
      }),
    );
    await tapText(tester, 'Filters');
    expect(choices(tester), [
      'Any duration, 1 video',
      'Under 15 minutes, 1 video',
    ]);
    expect(find.text('Position'), findsNothing);
  });

  test('no two filters of the movement videos lead to an empty list', () {
    final sessions = [
      for (final MapEntry(:key, :value) in singleton.exercises.entries)
        GuidedSession.fromCatalog(key, PracticeKind.movement, value),
    ];
    for (final length in [null, ...SessionLength.values]) {
      for (final chairOnly in [false, true]) {
        final filter = LibraryFilter(length: length, chairOnly: chairOnly);
        expect(
          sessions.where(filter.matches),
          isNotEmpty,
          reason: '${filter.choices}',
        );
      }
    }
  });

  for (final (page, about) in [
    (const ExerciseScreen(), 'About movement videos'),
    (const SpeechScreen(), 'About speech videos'),
  ]) {
    testWidgets('"$about" says what YouTube receives', (tester) async {
      await pumpPage(tester, page);
      await tester.tap(find.byTooltip(about));
      await tester.pumpAndSettle();
      expect(find.text(youTubeNotice), findsOneWidget);
    });
  }

  test('a video named after a program says what the program is', () {
    for (final [title, description, ...] in {
      ...singleton.speeches,
      ...singleton.exercises,
    }.values) {
      if (!title.contains('LSVT')) continue;
      expect(description, contains('program'), reason: title);
    }
  });

  testWidgets('a video says that it works with Motion Coach', (tester) async {
    await pumpPage(tester, const ExerciseScreen());
    for (final card in tester.widgetList<RecoveryLessonCard>(
      find.byType(RecoveryLessonCard),
    )) {
      expect(
        card.worksWithCoach,
        motionExerciseForVideo(card.session.videoId) != null,
      );
    }
    expect(find.text('Works with Motion Coach'), findsOneWidget);
  });

  testWidgets(
    'a device without Motion Coach says nothing about it',
    (tester) async {
      await pumpPage(tester, const ExerciseScreen());
      expect(find.textContaining('Motion Coach'), findsNothing);
    },
    variant: const TargetPlatformVariant({TargetPlatform.macOS}),
  );

  testWidgets('a picture is decoded at the size that it has on the screen', (
    tester,
  ) async {
    await pumpPage(tester, const ExerciseScreen(), size: usualPhone);
    final picture = find.byType(Image).first;
    expect(tester.getSize(picture), const Size(128, 72));
    int width() => (tester.widget<Image>(picture).image as ResizeImage).width!;
    expect(width(), 128);
    tester.view
      ..physicalSize = usualPhone * 3
      ..devicePixelRatio = 3;
    await tester.pump();
    expect(width(), 384);
  });

  testWidgets('talks have a section of their own at the end', (tester) async {
    await pumpPage(tester, const SpeechScreen());
    // Two sections of a short list need no filter and no count.
    expect(find.text('Practice sessions'), findsOneWidget);
    expect(find.text('Filters'), findsNothing);
    expect(find.text('11 videos'), findsNothing);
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

  testWidgets('a search in the speech videos says how many it found', (
    tester,
  ) async {
    await pumpPage(tester, const SpeechScreen());
    await tester.enterText(find.byType(TextField), 'loud therapy');
    await tester.pump();
    expect(find.text('1 video'), findsOneWidget);
    await tapText(tester, 'Show all 11 videos');
    expect(shown(tester), hasLength(singleton.speeches.length));
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '',
    );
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
    Future<void> markAsComplete(WidgetTester tester) async {
      await tester.tap(find.text('Mark as complete'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.runAsync(() async {
        await tester.tap(find.text('Add to history'));
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Added to your history'), findsOneWidget);
    }

    Future<void> complete(WidgetTester tester, String videoId) async {
      await pumpPage(
        tester,
        ExerciseVideo(key: UniqueKey(), videoId: videoId),
        size: const Size(402, 2400),
      );
      expect(find.text('Practice arm raises'), findsNothing);
      await markAsComplete(tester);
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

    testWidgets('"View history" opens the practice history', (tester) async {
      final wasFirst = singleton.firstTime;
      singleton
        ..firstTime = false
        ..page = AppTab.home;
      addTearDown(() => singleton.firstTime = wasFirst);
      await pumpPage(tester, const Navbar(), size: const Size(402, 2400));
      final navigator = Navigator.of(tester.element(find.byType(Navbar)));
      for (final page in [
        const ExerciseScreen(),
        const ExerciseVideo(videoId: '4wB43bbSdm8'),
      ]) {
        unawaited(
          navigator.push(MaterialPageRoute<void>(builder: (_) => page)),
        );
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
      }
      await markAsComplete(tester);
      await tester.tap(find.text('View history'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(find.byType(ExerciseVideo), findsNothing);
      expect(find.byType(ExerciseScreen), findsNothing);
      expect(find.text('1 practice day'), findsOneWidget);
      expect(find.byTooltip('Options for Seated Workout'), findsOneWidget);
    });

    testWidgets('nothing is offered without a match', (tester) async {
      expect(motionExerciseForVideo('4wB43bbSdm8'), isNull);
      await complete(tester, '4wB43bbSdm8');
      expect(find.textContaining(RegExp('^Practice ')), findsNothing);
    });
  });

  testWidgets('the filters work at the largest text', (tester) async {
    await pumpPage(
      tester,
      const ExerciseScreen(),
      size: smallPhone,
      textScale: largestText,
    );
    await tapText(tester, 'Filters');
    expect(splitWords(tester), isEmpty);
    await tapText(tester, 'Under 15 minutes');
    expect(splitWords(tester), isEmpty);
    await tapText(tester, 'Show 3 videos');
    // Each fact has a line of its own.
    expect(find.text('3 videos\nUnder 15 min'), findsOneWidget);
    expect(find.text('Filters (1)'), findsOneWidget);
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
