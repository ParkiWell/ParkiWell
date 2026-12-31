import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motion_engine/motion_engine.dart' show strengthTexts;
import 'package:parkiwell/motion_coach/motion_report_figures.dart';
import 'package:parkiwell/motion_coach/motion_routine_results_screen.dart';
import 'package:parkiwell/motion_coach/motion_routine_save.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'motion_report_fixtures.dart';
import 'phone.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  Future<void> pump(WidgetTester tester, Widget home) =>
      tester.pumpWidget(MaterialApp(theme: AppTheme.lightTheme(), home: home));

  Future<void> show(
    WidgetTester tester,
    MotionSessionRecord record, {
    MotionSessionHistory? history,
    bool saved = true,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(402, 2600);
    addTearDown(tester.view.reset);
    await pump(
      tester,
      MotionRoutineResultsScreen(
        title: 'Seated foundation',
        record: record,
        history: history ?? MotionSessionHistory(),
        saved: saved,
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('leads with what was done and keeps the score in the details', (
    tester,
  ) async {
    await show(tester, _record());
    expect(find.text('Seated foundation'), findsOneWidget);
    expect(find.text('Routine completed'), findsOneWidget);
    expect(
      find.text(
        '1 exercise, 3 repetitions. Your results are saved on this device.',
      ),
      findsOneWidget,
    );
    expect(
      findFacts(['Completed', '3 repetitions', 'Range 62°']),
      findsOneWidget,
    );
    expect(
      find.text('Both sides moved through a similar range.'),
      findsOneWidget,
    );
    expect(find.textContaining('/100'), findsNothing);
    expect(find.textContaining('not a diagnosis'), findsOneWidget);

    // The evidence of one exercise.
    await openRow(tester, 'Arm raises');
    expect(find.text('67°'), findsOneWidget);
    expect(find.text('50°'), findsOneWidget);
    expect(find.text('70°'), findsOneWidget);
    expect(find.text('78/100'), findsOneWidget);
    expect(find.text('3.1 seconds'), findsOneWidget);
    expect(find.text('97% of the time'), findsOneWidget);
    await openRow(tester, 'Arm raises');

    // The score is the mean of the repetitions, whatever the file says.
    await openRow(tester, 'Match score');
    expect(find.text('84/100'), findsOneWidget);
    expect(find.text('82/100'), findsNothing);
  });

  testWidgets('says which repetitions could not be compared', (tester) async {
    await show(tester, _record(completed: 5));
    expect(
      findFacts(['Completed', '5 repetitions', 'Range 62°']),
      findsOneWidget,
    );
    await openRow(tester, 'Arm raises');
    expect(
      tester.widget<MeasureColumns>(find.byType(MeasureColumns)).columns,
      hasLength(3),
    );
    expect(
      find.text(
        "All 5 repetitions were counted, but the camera couldn't see you well "
        'enough to measure 2 of them.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('names the exercise that the person stopped in, and no earlier '
      'one', (tester) async {
    const String reach = 'seated_bilateral_forward_reach';
    const String bend = 'seated_bilateral_elbow_flexion';
    await show(
      tester,
      _record(
        endedEarly: true,
        others: <Map<String, Object?>>[
          _emptyStep(reach, 'ended_early', repetitions: 1),
          _emptyStep(bend, 'ended_early', repetitions: 2),
        ],
      ),
    );
    expect(
      find.textContaining('You stopped during elbow bends.'),
      findsOneWidget,
    );

    await show(
      tester,
      _record(
        endedEarly: true,
        others: <Map<String, Object?>>[
          _emptyStep(reach, 'ended_early', repetitions: 1),
          _emptyStep(bend, 'time_limit', repetitions: 2),
        ],
      ),
    );
    expect(find.textContaining('You stopped during'), findsNothing);
  });

  testWidgets('tells planned exercises apart by how they ended', (
    tester,
  ) async {
    await show(
      tester,
      _record(
        endedEarly: true,
        others: <Map<String, Object?>>[
          _emptyStep('seated_bilateral_forward_reach', 'skipped'),
          _emptyStep('seated_alternating_march', 'time_limit', repetitions: 2),
          _emptyStep(
            'seated_bilateral_elbow_flexion',
            'ended_early',
            repetitions: 1,
          ),
          _emptyStep('seated_lateral_trunk_lean', 'not_started'),
        ],
      ),
    );
    // The page opens with what was done.
    expect(find.text('6 repetitions completed'), findsOneWidget);
    expect(
      find.text(
        '1 of 5 exercises fully completed. You stopped during elbow bends. '
        'Your results are saved on this device.',
      ),
      findsOneWidget,
    );
    expect(find.text('Skipped'), findsOneWidget);
    expect(findFacts(['1 of 3 repetitions', 'Not measured']), findsOneWidget);
    expect(
      findFacts(['Time limit reached', '2 of 3 repetitions', 'Not measured']),
      findsOneWidget,
    );
    expect(find.text('Not started'), findsOneWidget);
    // The view is named only for the exercises that were tried.
    expect(
      find.textContaining("couldn't see enough of your body"),
      findsNWidgets(2),
    );
  });

  testWidgets('offers to save again, and the practice is logged once', (
    tester,
  ) async {
    final singleton = Singleton()..recoverySessions.clear();
    final _FlakyHistory history = _FlakyHistory();
    await show(tester, _record(), history: history, saved: false);
    expect(find.text('Results not saved'), findsOneWidget);
    expect(find.textContaining("You'll lose them when you leave"), findsOne);
    expect(find.textContaining('are saved on this device'), findsNothing);

    await tester.tap(find.text('Try saving again'));
    await tester.pumpAndSettle();
    expect(find.text('Results not saved'), findsOneWidget);

    history.works = true;
    await tester.tap(find.text('Try saving again'));
    await tester.pumpAndSettle();
    expect(find.text('Results not saved'), findsNothing);
    expect(find.textContaining('are saved on this device'), findsOneWidget);
    expect(history.entries, hasLength(1));
    expect(singleton.recoverySessions, hasLength(1));
    singleton.recoverySessions.clear();
  });

  testWidgets('says that a session without a repetition was not saved', (
    tester,
  ) async {
    final MotionSessionRecord empty = MotionSessionRecord.fromEvaluation(
      _evaluation(<Map<String, Object?>>[
        _emptyStep('seated_bilateral_forward_reach', 'skipped'),
      ]),
      completedAt: DateTime.now(),
    );
    final MotionSessionHistory history = MotionSessionHistory();
    expect(
      await saveMotionRoutine(
        empty,
        const <String, Object?>{},
        history: history,
        onLogged: (_) async => fail('There is no practice to log.'),
      ),
      isFalse,
    );
    expect(history.entries, isEmpty);
    await show(tester, empty, history: history, saved: false);
    expect(find.text('Routine ended'), findsOneWidget);
    expect(
      find.text(
        "Motion Coach didn't count any repetitions, so this session wasn't "
        'saved.',
      ),
      findsOneWidget,
    );
    expect(find.text('Try saving again'), findsNothing);
    expect(find.text('Match score'), findsNothing);
  });

  testWidgets('keeps a practice that could not be measured', (tester) async {
    final MotionSessionRecord record = MotionSessionRecord.fromEvaluation(
      _evaluation(<Map<String, Object?>>[
        _emptyStep(
          'seated_bilateral_forward_reach',
          'completed',
          repetitions: 3,
        ),
      ]),
      completedAt: DateTime.now(),
    );
    final MotionSessionHistory history = MotionSessionHistory();
    final List<MotionSessionRecord> logged = <MotionSessionRecord>[];
    expect(
      await saveMotionRoutine(
        record,
        const <String, Object?>{},
        history: history,
        onLogged: (MotionSessionRecord entry) async => logged.add(entry),
      ),
      isTrue,
    );
    expect(history.entries.single.completedRepetitions, 3);
    expect(logged, hasLength(1));
    await show(tester, record, history: history);
    expect(
      findFacts(['Completed', '3 repetitions', 'Not measured']),
      findsOneWidget,
    );
    expect(find.textContaining('/100'), findsNothing);
  });

  testWidgets('suggests one thing and says how often it came up', (
    tester,
  ) async {
    await show(tester, _record(cues: 2));
    expect(
      find.text(
        'If it feels comfortable, try to make the movement a little larger.',
      ),
      findsOneWidget,
    );
    await openRow(tester, 'More about this session');
    expect(
      find.text('Make the movement a little larger (suggested twice)'),
      findsOneWidget,
    );
  });

  testWidgets(
    'compares with earlier sessions and asks for no more than usual',
    (tester) async {
      final MotionSessionHistory history = MotionSessionHistory();
      for (int day = 1; day <= 3; day += 1) {
        await history.add(_record(daysAgo: day));
      }
      await show(tester, _record(cues: 2), history: history);
      expect(find.text('How it went'), findsOneWidget);
      expect(
        find.text(
          'Your range of motion was about the same as in your last 3 sessions '
          'of arm raises.',
        ),
        findsOneWidget,
      );
      expect(find.text('For next time'), findsNothing);
      await openRow(tester, 'Match score');
      expect(find.textContaining('Previous session: 84/100'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('^Previous session: 84 out of 100 ')),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel(RegExp('/100')), findsNothing);
    },
  );
}

class _FlakyHistory extends MotionSessionHistory {
  bool works = false;

  @override
  Future<void> put(MotionSessionRecord entry) async {
    if (!works) throw StateError('disk full');
    return super.put(entry);
  }
}

/// An exercise without measurements.
Map<String, Object?> _emptyStep(
  String exerciseId,
  String status, {
  int repetitions = 0,
}) => <String, Object?>{
  'step_index': 0,
  'exercise_id': exerciseId,
  'template_version': 1,
  'target_repetitions': 3,
  'completed_repetitions': repetitions,
  'status': status,
  'assessed': false,
  'coverage': 0.4,
  'reason_codes': <Object?>['low_coverage'],
  'score': null,
  'repetitions': <Object?>[],
  'cues': <Object?>[],
};

Map<String, Object?> _evaluation(
  List<Map<String, Object?>> steps,
) => <String, Object?>{
  'schema_version': 'session-evaluation.v1',
  'engine_version': '0.5.0',
  'routine': <String, Object?>{
    'routine_id': 'seated_foundation',
    'routine_version': 1,
    'display_name': 'Seated foundation routine',
  },
  'steps': steps,
  'overall': <String, Object?>{
    'score': null,
    'assessed_steps': steps.where((step) => step['assessed'] == true).length,
    'total_steps': steps.length,
    'reason_codes': <Object?>[],
  },
  'summary': <String, Object?>{
    'strengths': <Object?>[strengthTexts['symmetry']],
    'focus_areas': <Object?>[],
  },
};

MotionSessionRecord _record({
  int completed = 3,
  int cues = 0,
  int daysAgo = 0,
  bool endedEarly = false,
  List<Map<String, Object?>> others = const <Map<String, Object?>>[],
}) => MotionSessionRecord.fromEvaluation(
  _evaluation(<Map<String, Object?>>[
    <String, Object?>{
      'step_index': 0,
      'status': 'completed',
      'exercise_id': 'seated_bilateral_lateral_arm_raise',
      'template_version': 1,
      'target_repetitions': 3,
      'completed_repetitions': completed,
      'assessed': true,
      'coverage': 0.97,
      'reason_codes': <Object?>[],
      'score': <String, Object?>{
        'overall': 82.0,
        'range': 78.0,
        'tempo': 91.0,
        'smoothness': 100.0,
        'symmetry': 94.0,
      },
      'repetitions': <Object?>[
        for (final (int index, double rom) in <(int, double)>[
          (1, 96.0),
          (2, 88.0),
          (3, 72.0),
        ])
          <String, Object?>{
            'index': index,
            'side': 'both',
            'rom_deg': rom * 0.7,
            'rom_pct_of_reference': rom,
            'tempo_s': 3.1,
            'extra_reversals': 0,
            'left_rom_deg': rom * 0.7,
            'right_rom_deg': rom * 0.68,
            'score': <String, Object?>{
              'overall': 84.0,
              'range': 80.0,
              'tempo': 95.0,
              'smoothness': 100.0,
              'symmetry': 92.0,
            },
          },
      ],
      'cues': <Object?>[
        if (cues > 0) <String, Object?>{'code': 'amplitude', 'count': cues},
      ],
    },
    ...others,
  ]),
  endedEarly: endedEarly,
  completedAt: DateTime.now().subtract(Duration(days: daysAgo)),
);
