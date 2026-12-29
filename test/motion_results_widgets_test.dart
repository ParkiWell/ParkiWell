import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/motion_coach/motion_routine_results_screen.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  Future<void> pump(WidgetTester tester, Widget home) =>
      tester.pumpWidget(MaterialApp(theme: AppTheme.lightTheme(), home: home));

  group('MotionRoutineResultsScreen', () {
    testWidgets('renders scores, evidence, and engine sentences', (
      WidgetTester tester,
    ) async {
      await pump(
        tester,
        MotionRoutineResultsScreen(
          title: 'Seated foundation',
          record: _record(),
        ),
      );

      expect(find.text('Seated foundation'), findsOneWidget);
      // Overall and step score are legitimately both 82 here.
      expect(find.text('82/100'), findsWidgets);
      expect(find.text('Movement match score'), findsOneWidget);
      expect(find.text('Both sides moved evenly.'), findsOneWidget);
      // Per-movement evidence chips and deterministic sentences.
      expect(find.text('3 repetitions · 1 exercise measured'), findsOneWidget);
      expect(find.text('Rep 1: 96%'), findsOneWidget);
      expect(find.text('Rep 3: 72%'), findsOneWidget);
      expect(
        find.textContaining('typical range of motion was 88%'),
        findsOneWidget,
      );
      expect(find.textContaining('the last reached 72%'), findsOneWidget);
      expect(find.textContaining('Saved on this device'), findsOneWidget);
      expect(find.textContaining('not a diagnosis'), findsOneWidget);
    });

    testWidgets('says clearly when nothing could be saved', (
      WidgetTester tester,
    ) async {
      await pump(
        tester,
        MotionRoutineResultsScreen(
          title: 'Seated foundation',
          record: _record(),
          saved: false,
        ),
      );

      expect(find.text('Results not saved'), findsOneWidget);
      expect(
        find.textContaining('will be lost when you leave'),
        findsOneWidget,
      );
    });

    testWidgets('shows the unscored state without inventing a number', (
      WidgetTester tester,
    ) async {
      await pump(
        tester,
        MotionRoutineResultsScreen(
          title: 'Seated foundation',
          record: _record(score: null),
        ),
      );

      expect(find.textContaining('enough movement data'), findsOneWidget);
      expect(find.text('Movement match score'), findsNothing);
    });

    testWidgets('states each result once and with its unit', (
      WidgetTester tester,
    ) async {
      await pump(
        tester,
        MotionRoutineResultsScreen(
          title: 'Seated foundation',
          record: _record(cues: 2),
        ),
      );
      // The one cue leads as the suggestion, and the list says how often.
      expect(
        find.text(
          'If comfortable, try to use a slightly larger range of motion.',
        ),
        findsOneWidget,
      );
      expect(
        find.text('Use a slightly larger range of motion, twice'),
        findsOneWidget,
      );
      expect(find.text('3 of 3 repetitions'), findsOneWidget);
      expect(find.text('78/100'), findsOneWidget);
    });

    testWidgets('compares with the recent average in points', (
      WidgetTester tester,
    ) async {
      final MotionSessionHistory history = MotionSessionHistory();
      await history.add(_record(score: 81, daysAgo: 1));
      await pump(
        tester,
        MotionRoutineResultsScreen(
          title: 'Seated foundation',
          record: _record(),
          history: history,
        ),
      );
      expect(
        find.textContaining('This is 1 point higher than your recent average'),
        findsOneWidget,
      );
    });

    testWidgets('describes an unscored motion check as measured evidence', (
      WidgetTester tester,
    ) async {
      // Motion checks report evidence without a score: assessed steps with
      // a null session score must not read as a setup failure.
      await pump(
        tester,
        MotionRoutineResultsScreen(
          title: 'Motion check',
          record: _record(score: null, assessedSteps: 1),
        ),
      );

      expect(find.textContaining('measured without a score'), findsOneWidget);
      expect(find.textContaining('enough movement data'), findsNothing);
    });
  });
}

MotionSessionRecord _record({
  double? score = 82,
  int? assessedSteps,
  int cues = 0,
  int daysAgo = 0,
}) => MotionSessionRecord.fromEvaluation(<String, Object?>{
  'schema_version': 'session-evaluation.v1',
  'engine_version': '0.3.0',
  'routine': <String, Object?>{
    'routine_id': 'seated_foundation',
    'routine_version': 1,
    'display_name': 'Seated foundation routine',
  },
  'steps': <Object?>[
    <String, Object?>{
      'step_index': 0,
      'exercise_id': 'seated_bilateral_lateral_arm_raise',
      'template_version': 1,
      'target_repetitions': 3,
      'completed_repetitions': 3,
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
  ],
  'overall': <String, Object?>{
    'score': score,
    'assessed_steps': assessedSteps ?? (score == null ? 0 : 1),
    'total_steps': 1,
    'reason_codes': <Object?>[],
  },
  'summary': <String, Object?>{
    'strengths': <Object?>['Both sides moved evenly.'],
    'focus_areas': <Object?>[],
  },
}, completedAt: DateTime.now().subtract(Duration(days: daysAgo)));
