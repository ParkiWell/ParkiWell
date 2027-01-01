import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motion_engine/motion_engine.dart' show UncomparedRepetition;
import 'package:parkiwell/motion_coach/motion_disclosure.dart';
import 'package:parkiwell/motion_coach/motion_exercise_page.dart';
import 'package:parkiwell/motion_coach/motion_feedback_copy.dart';
import 'package:parkiwell/motion_coach/motion_pose_compare.dart';
import 'package:parkiwell/motion_coach/motion_report_compare.dart';
import 'package:parkiwell/motion_coach/motion_report_page.dart';
import 'package:parkiwell/motion_coach/motion_report_repetitions.dart';
import 'package:parkiwell/motion_coach/motion_report_screen.dart';
import 'package:parkiwell/motion_coach/motion_routine_results_screen.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'phone.dart';

List<Object?> _fixture() =>
    jsonDecode(
          File(
            'test/fixtures/stored-motion-results.v1.json',
          ).readAsStringSync(),
        )
        as List<Object?>;

/// Results that engine version 0.5.0 stored, with the sentences of its time.
final Map<String, MotionSessionRecord> _stored = <String, MotionSessionRecord>{
  for (final Object? entry in _fixture())
    if (MotionSessionRecord.fromJson(entry! as Map<String, Object?>)
        case final MotionSessionRecord record)
      record.id: record,
};

/// The four stored arm raises, of which the camera saw those in [hidden] too
/// badly for a comparison.
MotionSessionRecord _partlySeen(Map<int, String?> hidden) {
  final Map<String, Object?> json = _fixture().first! as Map<String, Object?>;
  final Map<String, Object?> report = json['report']! as Map<String, Object?>;
  (report['repetitions']! as List<Object?>).removeWhere(
    (Object? rep) =>
        hidden.containsKey((rep! as Map<String, Object?>)['index']),
  );
  report['uncompared'] = <Object?>[
    for (final MapEntry<int, String?> rep in hidden.entries)
      UncomparedRepetition(
        index: rep.key,
        side: 'both',
        part: rep.value,
      ).toJson(),
  ];
  if (hidden.length == 4) {
    report
      ..['sections'] = <Object?>[]
      ..['focus_points'] = <Object?>[]
      ..['confidence'] = 'partial'
      ..['score'] = null;
  }
  return MotionSessionRecord.fromJson(json);
}

/// The figure at the top of a report. Rows of earlier sessions have the same
/// words in one style.
Finder _count(String text) => find.byWidgetPredicate(
  (Widget widget) => widget is Text && widget.textSpan?.toPlainText() == text,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MotionSessionHistory history;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    history = MotionSessionHistory();
    for (final MotionSessionRecord record in _stored.values) {
      await history.add(record);
    }
  });

  Future<void> showRecord(
    WidgetTester tester,
    MotionSessionRecord record, {
    double scale = 1,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = Size(scale == 1 ? 402 : 320, 12000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        builder: (BuildContext context, Widget? child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: record.report == null
            ? MotionRoutineResultsScreen(
                title: record.routineName,
                record: record,
                history: history,
                isEarlier: true,
              )
            : StoredMotionReportScreen(record: record, history: history),
      ),
    );
    await tester.pumpAndSettle();
    for (final Element row in find.byType(MotionDisclosure).evaluate()) {
      await tester.tap(
        find
            .descendant(
              of: find.byElementPredicate((Element e) => e == row),
              matching: find.byType(InkWell),
            )
            .first,
      );
    }
    await tester.pumpAndSettle();
  }

  Future<void> show(WidgetTester tester, String id, {double scale = 1}) =>
      showRecord(tester, _stored[id]!, scale: scale);

  for (final String id in _stored.keys) {
    for (final double scale in const <double>[1, 2.4]) {
      testWidgets('$id opens in the words of this version at $scale', (
        tester,
      ) async {
        await show(tester, id, scale: scale);
        expect(tester.takeException(), isNull);
        for (final String word in const <String>['movement', 'video']) {
          expect(find.textContaining('reference $word'), findsNothing);
        }
        expect(find.textContaining('If comfortable, try'), findsNothing);
        // The video and the poses were never kept.
        expect(find.byType(MotionReportCompare), findsNothing);
        expect(find.byType(MotionPoseCompare), findsNothing);
      });
    }
  }

  testWidgets('an old report reads like a new one', (tester) async {
    await show(tester, 'arm-raises');
    expect(_count('4 repetitions'), findsOneWidget);
    for (final String text in const <String>[
      'Your range of motion was smaller than in your last 2 sessions of arm '
          'raises. This can vary from day to day.',
      'You raised your arms about half as far as in the demonstration, and '
          'your pace was about the same.',
      "You don't need to match the demonstration.",
      '4.9',
      '5.3',
      'Your elbow position was similar to the demonstration, and your upper '
          'body did not lean noticeably to either side.',
      '55/100',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    // The old suggestion repeated a number that now stands as a value. It asked
    // for more height without knowing where the arms started, so it is gone.
    expect(find.textContaining('Your typical range of motion'), findsNothing);
    expect(find.textContaining('slightly higher'), findsNothing);
    expect(find.text('For next time'), findsNothing);
  });

  testWidgets('an earlier result leads to the exercise and not to the camera', (
    tester,
  ) async {
    await show(tester, 'arm-raises');
    await tester.ensureVisible(find.text('Practice again'));
    await tester.tap(find.text('Practice again'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(MotionExercisePage), findsOneWidget);
    expect(find.text('Start with the camera'), findsOneWidget);
    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(_count('4 repetitions'), findsOneWidget);
  });

  testWidgets('one repetition is described as one', (tester) async {
    await show(tester, 'one-reach');
    expect(_count('1 repetition'), findsOneWidget);
    expect(
      find.textContaining(
        'You reached forward a little farther than in the demonstration',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Every repetition'), findsNothing);
    // This version measured 77 degrees in all, but 70 left and 66 right.
    expect(find.text('77°'), findsOneWidget);
    expect(find.text('70°'), findsNothing);
    // The suggestion is about the two times above it.
    expect(
      tester
          .getTopLeft(
            find.text(
              'Reaching forward took about 1.0 seconds, and bringing your arms '
              'back took about 0.6 seconds.',
            ),
          )
          .dy,
      lessThan(
        tester.getTopLeft(find.text('Try taking the same time for both.')).dy,
      ),
    );
    expect(find.textContaining('at least 3 repetitions'), findsOneWidget);
    expect(find.textContaining('/100'), findsNothing);
  });

  testWidgets('an estimated demonstration is called one', (tester) async {
    await show(tester, 'marching');
    expect(find.textContaining(estimatedReference), findsOneWidget);
    expect(
      find.text(
        "This exercise doesn't have a match score because the measurements in "
        'its demonstration are estimates.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('nstructor'), findsNothing);
    expect(find.textContaining('/100'), findsNothing);
  });

  testWidgets('an old routine opens with what was done', (tester) async {
    await show(tester, 'routine');
    for (final String text in const <String>[
      '4 repetitions completed',
      '1 of 3 exercises fully completed. You stopped during forward reaches.',
      'Not started',
      'If it feels comfortable, try making each movement a little larger.',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(
      findFacts(['Completed', '3 repetitions', 'Range 80°']),
      findsOneWidget,
    );
    expect(findFacts(['1 of 3 repetitions', 'Not measured']), findsOneWidget);
    expect(
      find.textContaining('Both sides moved through a similar range'),
      findsOneWidget,
    );
    expect(find.textContaining('are saved on this device'), findsNothing);
  });

  group('a repetition that the camera saw too badly', () {
    testWidgets('counts and has no comparison', (tester) async {
      await showRecord(
        tester,
        _partlySeen(<int, String?>{3: 'your left hand'}),
      );
      expect(_count('4 repetitions'), findsOneWidget);
      expect(
        find.text(
          "All 4 repetitions were counted, but the camera couldn't see your left "
          'hand well enough to measure 1 of them.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('could compare'), findsNothing);
      // It keeps its place between the others and says why it has no column.
      final Finder chart = find.byType(MotionReportRepetitions);
      Finder inChart(String text) =>
          find.descendant(of: chart, matching: find.text(text));
      expect(
        tester.getTopLeft(inChart('3')).dx,
        inExclusiveRange(
          tester.getTopLeft(inChart('2')).dx,
          tester.getTopLeft(inChart('4')).dx,
        ),
      );
      expect(
        find.bySemanticsLabel('Repetition 3, not measured'),
        findsOneWidget,
      );
      await tester.tap(inChart('3'));
      await tester.pumpAndSettle();
      expect(
        inChart(
          "This repetition was counted, but the camera couldn't see your left "
          'hand clearly enough to measure it.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('leaves out every comparison when no other was seen', (
      tester,
    ) async {
      await showRecord(
        tester,
        _partlySeen(<int, String?>{for (int i = 1; i <= 4; i += 1) i: null}),
      );
      expect(tester.takeException(), isNull);
      expect(_count('4 repetitions'), findsOneWidget);
      expect(
        find.text(
          "All 4 repetitions were counted, but the camera couldn't see you well "
          'enough to measure them.',
        ),
        findsOneWidget,
      );
      for (final String absent in const <String>[
        'For next time',
        'Range of motion',
        'Each repetition',
        'Pace',
        'Other measurements',
      ]) {
        expect(find.text(absent), findsNothing);
      }
    });

    test('is explained for one repetition and for several', () {
      const UncomparedRepetition feet = UncomparedRepetition(
        index: 1,
        side: 'both',
        part: 'both feet',
      );
      expect(
        uncomparedText(hidden: 1, counted: 1, part: feet.part),
        "Your repetition was counted, but the camera couldn't see both feet "
        'well enough to measure it.',
      );
      expect(
        uncomparedText(hidden: 2, counted: 5),
        "All 5 repetitions were counted, but the camera couldn't see you well "
        'enough to measure 2 of them.',
      );
    });
  });

  test('the suggestion of a stored result can be shown elsewhere', () {
    expect(
      suggestionOf(_stored['one-reach']!),
      'Try taking the same time for both.',
    );
    // An earlier version could not know whether more range was right to ask.
    expect(suggestionOf(_stored['arm-raises']!), isNull);
    expect(suggestionOf(_stored['arm-raises-full']!), isNull);
    expect(suggestionOf(_stored['routine']!), isNull);
  });
}
