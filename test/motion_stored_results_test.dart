import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/motion_coach/motion_disclosure.dart';
import 'package:parkiwell/motion_coach/motion_pose_compare.dart';
import 'package:parkiwell/motion_coach/motion_report_compare.dart';
import 'package:parkiwell/motion_coach/motion_report_screen.dart';
import 'package:parkiwell/motion_coach/motion_routine_results_screen.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Results that engine version 0.5.0 stored, with the sentences of its time.
final Map<String, MotionSessionRecord> _stored = <String, MotionSessionRecord>{
  for (final Object? entry
      in jsonDecode(
            File(
              'test/fixtures/stored-motion-results.v1.json',
            ).readAsStringSync(),
          )
          as List<Object?>)
    if (MotionSessionRecord.fromJson(entry! as Map<String, Object?>)
        case final MotionSessionRecord record)
      record.id: record,
};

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

  Future<void> show(WidgetTester tester, String id, {double scale = 1}) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = Size(scale == 1 ? 402 : 320, 12000);
    addTearDown(tester.view.reset);
    final MotionSessionRecord record = _stored[id]!;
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

  for (final String id in _stored.keys) {
    for (final double scale in const <double>[1, 2.4]) {
      testWidgets('$id opens in the words of this version at $scale', (
        tester,
      ) async {
        await show(tester, id, scale: scale);
        expect(tester.takeException(), isNull);
        expect(find.textContaining('eference'), findsNothing);
        expect(find.textContaining('If comfortable, try'), findsNothing);
        // The video and the poses were never kept.
        expect(find.byType(MotionReportCompare), findsNothing);
        expect(find.byType(MotionPoseCompare), findsNothing);
      });
    }
  }

  testWidgets('an old report reads like a new one', (tester) async {
    await show(tester, 'arm-raises');
    for (final String text in const <String>[
      '4 repetitions completed',
      'In this session, your range of motion was smaller than in your last 2 '
          'sessions of arm raises.',
      "56% of the guide's",
      "Your arm raises covered about half of the guide's range. You don't need "
          "to match the guide's full range.",
      '4.9 seconds',
      '5.3 seconds',
      "Your pace was similar to the guide's.",
      'If comfortable, raise your arms slightly higher before lowering them.',
      "4 repetitions · 86% of the guide's range",
      "Your elbow position was similar to the guide's, and your upper body did "
          'not lean noticeably to either side.',
      '55/100',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    // The old suggestion repeated a number that now stands as a value.
    expect(find.textContaining('Your typical range of motion'), findsNothing);
  });

  testWidgets('one repetition is described as one', (tester) async {
    await show(tester, 'one-reach');
    expect(find.text('1 repetition completed'), findsOneWidget);
    expect(
      find.text(
        "Your repetition covered a little more than the guide's range.",
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Every repetition'), findsNothing);
    // The suggestion is about the two times above it.
    final double noticed = tester
        .getTopLeft(find.text('What Motion Coach noticed'))
        .dy;
    final double next = tester
        .getTopLeft(find.text('Try taking the same time for both.'))
        .dy;
    for (final String value in const <String>['1.0 seconds', '0.6 seconds']) {
      expect(
        tester.getTopLeft(find.text(value)).dy,
        inExclusiveRange(noticed, next),
      );
    }
    expect(find.textContaining('at least 3 repetitions'), findsOneWidget);
    expect(find.textContaining('/100'), findsNothing);
  });

  testWidgets('an estimated guide is called one', (tester) async {
    await show(tester, 'marching');
    expect(
      find.text('The guide for this exercise is an estimate.'),
      findsOneWidget,
    );
    expect(
      find.text("This exercise uses an estimated guide, so there's no score."),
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
      'Completed · 3 repetitions',
      '1 of 3 repetitions · Not measured',
      'Not started',
      'If it feels comfortable, try moving a little farther.',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(
      find.textContaining('Your left and right sides moved about the same'),
      findsOneWidget,
    );
    expect(find.textContaining('are saved on this device'), findsNothing);
  });
}
