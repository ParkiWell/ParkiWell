import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Main/recovery.dart';
import 'package:parkiwell/Recovery/other_movement_sheet.dart';
import 'package:parkiwell/Recovery/practice_calendar.dart';
import 'package:parkiwell/Recovery/recovery_data.dart';
import 'package:parkiwell/Recovery/recovery_plan_view.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_progress_screen.dart';
import 'package:parkiwell/services/care_focus.dart';
import 'package:parkiwell/services/practice_week.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/state/practice_log.dart';
import 'package:parkiwell/widgets/settle_touches.dart';
import 'package:parkiwell/widgets/when_field.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'phone.dart';
import 'real_font.dart';
import 'whole_words.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Singleton singleton;
  final now = DateTime.now();
  DateTime daysAgo(int days, [int hour = 0, int minute = 5]) =>
      DateTime(now.year, now.month, now.day - days, hour, minute, 7);

  setUpAll(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    singleton = Singleton();
    await loadAppFont();
  });

  setUp(() async {
    singleton
      ..recoverySessions.clear()
      ..weeklyPhysicalExerciseGoal = 4
      ..weeklySpeechExerciseGoal = 4;
    await CareFocusStore.shared.save({});
  });

  Map<String, dynamic> record(
    String videoId,
    String title,
    DateTime at, {
    String type = Singleton.recoveryTypePhysical,
  }) => <String, dynamic>{
    'id': '$videoId-$at',
    'type': type,
    'video_id': videoId,
    'title': title,
    'completed_at': at.toIso8601String(),
  };

  /// One record of every kind, the newest first.
  List<Map<String, dynamic>> oneOfEach() => [
    record(
      motionVideoId('check:${seatedArmRaiseExercise.exerciseId}'),
      'Motion coach: Arm raises',
      daysAgo(1, 18),
    ),
    record(
      motionVideoId('seated_foundation'),
      'Motion coach: Seated foundation',
      daysAgo(1, 12),
    ),
    record(
      motionVideoId(manualExerciseId(seatedHeelRaiseExercise)),
      'Motion coach: Heel raises',
      daysAgo(1, 9),
    ),
    record('4wB43bbSdm8', 'Seated Workout', daysAgo(2, 18)),
    record(
      'dzKy4vKp5_I',
      'Voice warmup',
      daysAgo(2, 12),
      type: Singleton.recoveryTypeSpeech,
    ),
    record(
      speechTalks.first,
      'Speaking with intent',
      daysAgo(2, 9),
      type: Singleton.recoveryTypeSpeech,
    ),
    record(
      motionVideoId(otherMovementId('Walk with Sam')),
      'Walk with Sam',
      daysAgo(2, 8),
    ),
  ];

  Future<void> pumpPractice(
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

  Future<void> pumpHistory(
    WidgetTester tester, {
    Size size = usualPhone,
    double textScale = 1,
  }) async {
    await pumpPractice(tester, size: size, textScale: textScale);
    await tester.tap(find.text('History').hitTestable().first);
    await tester.pumpAndSettle();
  }

  /// The menu of each row carries its title, so it counts the rows.
  List<String> rows(WidgetTester tester) => [
    for (final menu in tester.widgetList<PopupMenuButton<VoidCallback>>(
      find.byType(PopupMenuButton<VoidCallback>),
    ))
      menu.tooltip!.replaceFirst('Options for ', ''),
  ];

  Future<void> tapText(WidgetTester tester, String text) async {
    final target = find.text(text).last;
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  /// Taps [text] and lets the save or the removal finish.
  Future<void> tapAndSave(WidgetTester tester, String text) =>
      tapAndSettle(tester, find.text(text));

  test('every record has a kind of its own', () {
    singleton.recoverySessions.addAll(oneOfEach());
    final entries = RecoverySnapshot.read(singleton).entries;
    expect(entries.map((entry) => (entry.title, entry.kind)), [
      ('Arm raises', HistoryKind.exercise),
      ('Seated foundation', HistoryKind.routine),
      ('Heel raises', HistoryKind.manualExercise),
      ('Seated Workout', HistoryKind.movementVideo),
      ('Voice warmup', HistoryKind.speechVideo),
      ('Speaking with intent', HistoryKind.speechTalk),
      ('Walk with Sam', HistoryKind.otherMovement),
    ]);
  });

  testWidgets('each row states its kind and its time', (tester) async {
    singleton.recoverySessions.add(oneOfEach().last);
    await pumpHistory(tester);
    expect(rows(tester), ['Walk with Sam']);
    expect(find.text('Other physical activity'), findsOneWidget);
    expect(find.text('8:05\u00A0AM'), findsOneWidget);
    // One kind needs no filter, and nothing here has a Motion Coach result.
    expect(find.text('All activities'), findsNothing);
    expect(find.text('Motion Coach results'), findsNothing);
  });

  testWidgets('the history can show one kind, and all of them again', (
    tester,
  ) async {
    singleton.recoverySessions.addAll(oneOfEach());
    await pumpHistory(tester, size: const Size(402, 1800));
    expect(rows(tester), hasLength(7));

    await tapText(tester, 'All activities');
    // The filter lists the kinds that the history has, with their numbers.
    expect(find.text('7 activities'), findsOneWidget);
    expect(find.text('2 activities'), findsNWidgets(2));
    expect(find.text('1 activity'), findsNWidgets(3));

    await tapText(tester, 'Exercises without the camera');
    expect(rows(tester), ['Heel raises']);
    expect(find.text('1 activity'), findsOneWidget);

    await tapText(tester, 'Exercises without the camera');
    await tapText(tester, 'Speech videos');
    expect(rows(tester), ['Voice warmup', 'Speaking with intent']);

    await tapText(tester, 'Speech videos');
    await tapText(tester, 'All activities');
    expect(rows(tester), hasLength(7));
  });

  testWidgets('a filtered history ends with the way back to all of it', (
    tester,
  ) async {
    singleton.recoverySessions.addAll(oneOfEach());
    await pumpHistory(tester, size: const Size(402, 1800));
    expect(find.text('Show all activities'), findsNothing);
    await tapText(tester, 'All activities');
    await tapText(tester, 'Speech videos');
    await tapText(tester, 'Show all activities');
    expect(rows(tester), hasLength(7));
    expect(find.text('All activities'), findsOneWidget);
  });

  testWidgets('the filter keeps its place when a kind is chosen', (
    tester,
  ) async {
    singleton.recoverySessions.addAll(oneOfEach());
    await pumpHistory(tester, size: const Size(402, 1800));
    final before = tester.getRect(find.text('All activities'));
    // It stands beside the first day.
    expect(
      tester.getRect(find.text('Yesterday')).center.dy,
      moreOrLessEquals(before.center.dy, epsilon: 1),
    );
    for (final text in ['All activities', 'Speech videos']) {
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }
    expect(
      tester.getRect(find.text('Speech videos')).center.dy,
      moreOrLessEquals(before.center.dy, epsilon: 1),
    );
  });

  testWidgets('an empty history can log a session', (tester) async {
    await pumpHistory(tester);
    await tapText(tester, 'Log an activity');
    expect(find.text('What would you like to log?'), findsOneWidget);
  });

  testWidgets('a filter ends with the last session of its kind', (
    tester,
  ) async {
    singleton.recoverySessions.addAll(oneOfEach());
    await pumpHistory(tester);
    await tapText(tester, 'All activities');
    await tapText(tester, 'Other physical activity');
    expect(rows(tester), ['Walk with Sam']);

    singleton.recoverySessions.removeLast();
    singleton.notifyListenersSafe();
    await tester.pumpAndSettle();
    expect(find.text('All activities'), findsOneWidget);
    expect(rows(tester), isNotEmpty);
    expect(rows(tester), isNot(contains('Walk with Sam')));
  });

  testWidgets('the Motion Coach results are one tap from the history', (
    tester,
  ) async {
    singleton.recoverySessions.addAll(oneOfEach());
    await pumpHistory(tester);
    // They are the last row of the calendar card.
    expect(
      find.descendant(
        of: find.byType(PracticeCalendar),
        matching: find.text('Motion Coach results'),
      ),
      findsOneWidget,
    );
    await tapText(tester, 'Motion Coach results');
    expect(find.byType(MotionProgressScreen), findsOneWidget);
  });

  testWidgets('the calendar counts like the weekly goals', (tester) async {
    for (final exercise in [seatedArmRaiseExercise, seatedHeelRaiseExercise]) {
      singleton.recoverySessions.add(
        record(
          motionVideoId(manualExerciseId(exercise)),
          'Motion coach: ${exercise.shortTitle}',
          daysAgo(0),
        ),
      );
    }
    singleton.recoverySessions.add(
      record(
        speechTalks.first,
        'Speaking with intent',
        daysAgo(0),
        type: Singleton.recoveryTypeSpeech,
      ),
    );
    await pumpHistory(tester);
    expect(find.text('1 practice day'), findsOneWidget);
    expect(find.text('1 session in the last 4 weeks'), findsOneWidget);
    expect(find.text(exerciseCountRule), findsOneWidget);
    expect(practiceWeekOf(singleton, now).done, 1);
    // The list still has every one of them.
    expect(RecoverySnapshot.read(singleton).entries, hasLength(3));
  });

  testWidgets('a year of practice builds only the rows in view', (
    tester,
  ) async {
    final kinds = oneOfEach();
    singleton.recoverySessions.addAll([
      for (var i = 0; i < 1100; i++)
        {
          ...kinds[i % kinds.length],
          'id': 'year-$i',
          'completed_at': now
              .subtract(Duration(hours: i * 8))
              .toIso8601String(),
        },
    ]);
    expect(RecoverySnapshot.read(singleton).entries, hasLength(1100));

    await pumpHistory(tester);
    expect(rows(tester).length, lessThan(20));
    await tapText(tester, 'All activities');
    expect(find.text('1100 activities'), findsOneWidget);
    await tapText(tester, 'Speech videos');
    expect(rows(tester).length, lessThan(20));
    expect(rows(tester).toSet(), {'Voice warmup', 'Speaking with intent'});
    expect(tester.allElements.length, lessThan(3000));
  });

  testWidgets('no word of the history breaks at the largest text', (
    tester,
  ) async {
    for (final size in const [smallPhone, Size(375, 667)]) {
      singleton.recoverySessions.clear();
      await pumpHistory(tester, size: size, textScale: largestText);
      expect(splitWords(tester), isEmpty);
      singleton.recoverySessions.addAll(oneOfEach());
      await pumpHistory(tester, size: size, textScale: largestText);
      for (var step = 0; step < 12; step++) {
        expect(splitWords(tester), isEmpty);
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -350));
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    }
  });

  group('logging a completed session', () {
    Future<void> openLog(WidgetTester tester) async {
      await pumpPractice(tester);
      await tapText(tester, 'Log an activity');
    }

    testWidgets('offers every kind of practice', (tester) async {
      await openLog(tester);
      for (final kind in [
        'Exercise without the camera',
        'Movement video',
        'Speech video',
        'Other physical activity',
      ]) {
        expect(find.text(kind), findsOneWidget);
      }
    });

    testWidgets('an exercise without the camera is saved for its day, with '
        'Undo', (tester) async {
      await openLog(tester);
      await tapText(tester, 'Exercise without the camera');
      expect(find.text('Which exercise did you do?'), findsOneWidget);
      await tapText(tester, 'Arm raises');
      await tapText(tester, 'Yesterday');
      await tapAndSave(tester, 'Add to history');

      final saved = singleton.recoverySessions.single;
      expect(
        saved['video_id'],
        motionVideoId(manualExerciseId(seatedArmRaiseExercise)),
      );
      expect(
        DateTime.parse('${saved['completed_at']}').toLocal(),
        completionOn(daysAgo(1)),
      );
      expect(find.text('Arm raises added to your history'), findsOneWidget);

      await tapAndSave(tester, 'Undo');
      expect(singleton.recoverySessions, isEmpty);
    });

    testWidgets('a session that is gone offers no undo', (tester) async {
      await openLog(tester);
      await tapText(tester, 'Exercise without the camera');
      await tapText(tester, 'Arm raises');
      await tapAndSave(tester, 'Add to history');
      expect(find.text('Undo'), findsOneWidget);
      await tester.runAsync(
        () => singleton.deleteRecoverySessionById(
          '${singleton.recoverySessions.single['id']}',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Undo'), findsNothing);
    });

    testWidgets('a named movement needs a name and is saved with its time, '
        'with Undo', (tester) async {
      await openLog(tester);
      await tapText(tester, 'Other physical activity');
      await tapText(tester, 'Add to history');
      expect(
        find.text('Enter a name for the activity, such as Walk.'),
        findsOneWidget,
      );
      expect(singleton.recoverySessions, isEmpty);

      await tester.enterText(find.byType(TextField), '  Walk with Sam ');
      await tester.pump();
      expect(
        find.text('Enter a name for the activity, such as Walk.'),
        findsNothing,
      );
      await tapAndSave(tester, 'Add to history');

      final saved = singleton.recoverySessions.single;
      expect(saved['title'], 'Walk with Sam');
      expect(saved['type'], Singleton.recoveryTypePhysical);
      expect('${saved['video_id']}'.length, 32);
      expect(practiceWeekOf(singleton, DateTime.now()).movementDone, 1);
      final entry = RecoverySnapshot.read(singleton).entries.single;
      expect(entry.kind, HistoryKind.otherMovement);
      expect(historyTime(entry.completedAt, is24Hour: false), isNotNull);

      await tapAndSave(tester, 'Undo');
      expect(singleton.recoverySessions, isEmpty);
    });

    testWidgets('an activity can have a length, which is part of its name', (
      tester,
    ) async {
      await openLog(tester);
      await tapText(tester, 'Other physical activity');
      await tapText(tester, 'Walk');
      await tapText(tester, '45 min');
      await tapText(tester, '30 min');
      await tapAndSave(tester, 'Add to history');
      final saved = singleton.recoverySessions.single;
      expect(saved['title'], 'Walk, 30 minutes');
      // Walks of every length are the same activity.
      expect(saved['video_id'], motionVideoId(otherMovementId('Walk')));
      expect(find.text('Walk added to your history'), findsOneWidget);
    });

    WhenField whenField(WidgetTester tester) =>
        tester.widget<WhenField>(find.byType(WhenField));

    testWidgets('an activity is saved for the day and time that were set', (
      tester,
    ) async {
      await openLog(tester);
      await tapText(tester, 'Other physical activity');
      await tapText(tester, 'Walk');
      await tapText(tester, 'Earlier');
      await tester.pump(kTouchSettle);
      await tapText(tester, 'Yesterday');
      await tapText(tester, '1 hour earlier');
      final set = whenField(tester).value!;
      expect(DateUtils.isSameDay(set, daysAgo(1)), isTrue);
      await tapAndSave(tester, 'Add to history');
      expect(
        DateTime.parse(
          '${singleton.recoverySessions.single['completed_at']}',
        ).toLocal(),
        completionAt(set),
      );
    });

    testWidgets('an activity cannot be saved for a time to come', (
      tester,
    ) async {
      await openLog(tester);
      await tapText(tester, 'Other physical activity');
      await tapText(tester, 'Walk');
      whenField(
        tester,
      ).onChanged(DateTime.now().add(const Duration(minutes: 5)));
      await tester.pumpAndSettle();
      expect(find.text(futureTimeError), findsOneWidget);
      await tapAndSave(tester, 'Add to history');
      expect(singleton.recoverySessions, isEmpty);

      await tapText(tester, 'Now');
      await tapAndSave(tester, 'Add to history');
      expect(singleton.recoverySessions, hasLength(1));
    });

    for (final (size, scale) in [
      (usualPhone, 1.0),
      (smallPhone, 1.0),
      (smallPhone, largestText),
    ]) {
      testWidgets('the time of an activity fits $size at $scale', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await pumpOnPhone(
          tester,
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showOtherMovementSheet(context, singleton),
                child: const Text('Open'),
              ),
            ),
          ),
          size: size,
          textScale: scale,
        );
        await tapText(tester, 'Open');
        expect(
          tester.getSemantics(find.text('Date and time')),
          isSemantics(label: 'Date and time', isHeader: true),
        );
        await tapText(tester, 'Earlier');
        for (final label in ['Yesterday', '5 minutes earlier']) {
          await tester.ensureVisible(find.bySemanticsLabel(label).first);
          await tester.pumpAndSettle();
          expect(
            find.bySemanticsLabel(label).hitTestable(),
            findsAtLeast(1),
            reason: '$label can be reached',
          );
        }
        expect(tester.takeException(), isNull);
        expect(splitWords(tester), isEmpty);
        handle.dispose();
      });
    }

    testWidgets('a second tap takes the length away', (tester) async {
      await openLog(tester);
      await tapText(tester, 'Other physical activity');
      await tapText(tester, 'Walk');
      await tapText(tester, '30 min');
      await tapText(tester, '30 min');
      await tapAndSave(tester, 'Add to history');
      expect(singleton.recoverySessions.single['title'], 'Walk');
    });

    testWidgets('a long name is cut and its length is not', (tester) async {
      await openLog(tester);
      await tapText(tester, 'Other physical activity');
      await tester.enterText(find.byType(TextField), '👨‍👩‍👧‍👦' * 90);
      await tapText(tester, '30 min');
      await tapAndSave(tester, 'Add to history');
      final title = '${singleton.recoverySessions.single['title']}';
      expect(title.runes.length, 200);
      expect(title, endsWith(', 30 minutes'));
    });

    testWidgets('a name fits in the account, also with many emoji', (
      tester,
    ) async {
      await openLog(tester);
      await tapText(tester, 'Other physical activity');
      await tester.enterText(find.byType(TextField), '👨‍👩‍👧‍👦' * 90);
      await tapAndSave(tester, 'Add to history');
      final title = '${singleton.recoverySessions.single['title']}';
      expect(title.runes.length, 200);
    });

    testWidgets('a named movement is not lost by a tap outside', (
      tester,
    ) async {
      await openLog(tester);
      await tapText(tester, 'Other physical activity');
      await tester.enterText(find.byType(TextField), 'Tai chi');
      await tester.pump();
      await tester.tapAt(const Offset(200, 30));
      await tester.pumpAndSettle();
      expect(find.text('Add this session?'), findsOneWidget);
      await tester.tap(find.text('Discard session'));
      await tester.pumpAndSettle();
      expect(singleton.recoverySessions, isEmpty);
      expect(find.byType(RecoveryPlanView), findsOneWidget);
    });

    testWidgets('talks about speech are left out', (tester) async {
      await openLog(tester);
      await tapText(tester, 'Speech video');
      final sheet = find.byType(BottomSheet);
      final seen = <String>{};
      for (var step = 0; step < 12; step++) {
        seen.addAll(
          tester
              .widgetList<Text>(
                find.descendant(of: sheet, matching: find.byType(Text)),
              )
              .map((text) => text.data ?? ''),
        );
        await tester.drag(
          find.descendant(of: sheet, matching: find.byType(Scrollable)).first,
          const Offset(0, -400),
        );
        await tester.pumpAndSettle();
      }
      for (final MapEntry(:key, :value) in singleton.speeches.entries) {
        expect(
          seen.contains(value.first),
          !speechTalks.contains(key),
          reason: value.first,
        );
      }
    });
  });

  test('the names used last come first, each of them once', () {
    Map<String, dynamic> named(String name, int days) =>
        record(motionVideoId(otherMovementId(name)), name, daysAgo(days));
    expect(otherMovementNames([]), ['Walk', 'Exercise class']);
    expect(
      otherMovementNames([
        named('Swimming', 3),
        named('walk', 1),
        named('Swimming', 9),
        record('4wB43bbSdm8', 'Seated Workout', now),
      ]),
      ['walk', 'Swimming', 'Exercise class'],
    );
  });

  test('a length can be read back from the name', () {
    expect(activityTitle('Walk', null), 'Walk');
    expect(activityTitle('Walk', 30), 'Walk, 30 minutes');
    expect(readActivity('Walk, 30 minutes'), (name: 'Walk', minutes: 30));
    expect(readActivity('Walk, 30 min'), (name: 'Walk', minutes: 30));
    // A length that the person typed is not repeated.
    expect(activityTitle('Walk, 20 minutes', 30), 'Walk, 30 minutes');
    for (final name in ['Walk', 'Walk for 30 minutes', ', 30 minutes', '']) {
      expect(readActivity(name), (name: name, minutes: null));
    }
  });

  test('a name used before is offered without its length', () {
    expect(
      otherMovementNames([
        record(
          motionVideoId(otherMovementId('Walk')),
          'Walk, 45 minutes',
          daysAgo(2),
        ),
        record(motionVideoId(otherMovementId('Walk')), 'Walk', daysAgo(3)),
      ]),
      ['Walk', 'Exercise class'],
    );
  });

  test('a named movement survives a backup, a reload, and a sync', () {
    final stored = record(
      motionVideoId(otherMovementId('Walk with Sam')),
      'Walk with Sam',
      daysAgo(1, 8),
    );
    final read = PracticeLog().normalizedRecoverySession(stored)!;
    expect(read['video_id'], stored['video_id']);
    expect(read['title'], 'Walk with Sam');
    expect(HistoryKind.of(read), HistoryKind.otherMovement);
    // The account and earlier versions of the app accept these ids.
    expect(read['video_id'], matches(RegExp(r'^motion:.{1,25}$')));
    expect(otherMovementId('WALK '), otherMovementId('walk'));
  });
}
