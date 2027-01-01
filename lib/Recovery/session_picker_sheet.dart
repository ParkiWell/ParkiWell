import 'package:flutter/material.dart';

import '../motion_coach/motion_exercise_catalog.dart';
import '../motion_coach/motion_routine_save.dart' show logManualExercise;
import '../services/practice_week.dart' show motionVideoId;
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_modal.dart';
import '../widgets/canvas_rows.dart' show RowChevron;
import '../widgets/sheet_frame.dart';
import 'recovery_data.dart';
import 'recovery_library_screen.dart' show SessionGroup;
import '../motion_coach/motion_exercise_facts.dart';

/// The kinds of practice that a person can add to the history by hand.
enum LogKind {
  exercise(
    'Exercise without the camera',
    'Choose from the Motion Coach exercises',
  ),
  movementVideo('Movement video'),
  speechVideo('Speech video'),
  otherMovement(
    'Other physical activity',
    'For example, a walk or exercise class',
  );

  const LogKind(this.label, [this.detail]);

  final String label;
  final String? detail;
}

/// A practice to add to the history by hand.
class PracticeToLog {
  const PracticeToLog({
    required this.title,
    required this.videoId,
    required this.facts,
    required this.save,
  });

  factory PracticeToLog.video(Singleton singleton, GuidedSession session) =>
      PracticeToLog(
        title: session.title,
        videoId: session.videoId,
        facts: [
          if (session.lengthLabel case final length?) (AppIcons.clock, length),
        ],
        save: (at) async =>
            (await recordGuidedSession(singleton, session, at))?.id,
      );

  factory PracticeToLog.exercise(MotionExerciseDefinition exercise) =>
      PracticeToLog(
        title: exercise.shortTitle,
        videoId: motionVideoId(manualExerciseId(exercise)),
        facts: exerciseFacts(exercise, showsPosture: false),
        save: (at) => logManualExercise(exercise, completedAt: at),
      );

  final String title;

  /// The `video_id` of its records.
  final String videoId;
  final List<Fact> facts;

  /// Adds it, completed at the given time. Returns the id of the new record, or
  /// null when it was not saved.
  final Future<String?> Function(DateTime completedAt) save;
}

/// Asks what kind of practice to add to the history.
Future<LogKind?> showLogKindSheet(BuildContext context) =>
    showAppSheet<LogKind>(
      context: context,
      builder: (context) => SheetFrame(
        title: 'What would you like to log?',
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final kind in LogKind.values)
                _PickerRow(
                  title: kind.label,
                  facts: [if (kind.detail case final detail?) (null, detail)],
                  onTap: () => Navigator.pop(context, kind),
                ),
            ],
          ),
        ),
      ),
    );

/// Asks which exercise or video of [kind] it was. A talk has nothing to
/// complete, so the speech videos leave the talks out.
Future<PracticeToLog?> showSessionPickerSheet(
  BuildContext context, {
  required Singleton singleton,
  required LogKind kind,
}) {
  List<(String, List<PracticeToLog>)> videos(
    Map<String, List<String>> catalog,
    PracticeKind kind,
  ) => [
    for (final group in SessionGroup.byLength(
      [
        for (final MapEntry(:key, :value) in catalog.entries)
          GuidedSession.fromCatalog(key, kind, value),
      ].where((session) => !session.isTalk),
    ))
      (
        group.title,
        [
          for (final session in group.sessions)
            PracticeToLog.video(singleton, session),
        ],
      ),
  ];
  final isExercise = kind == LogKind.exercise;
  final groups = switch (kind) {
    LogKind.speechVideo => videos(singleton.speeches, PracticeKind.speech),
    LogKind.movementVideo => videos(singleton.exercises, PracticeKind.movement),
    LogKind.exercise || LogKind.otherMovement => [
      for (final (name, posture) in const [
        ('Seated', MotionExercisePosture.seated),
        ('Standing', MotionExercisePosture.standing),
      ])
        (
          name,
          [
            for (final exercise in motionExerciseCatalog)
              if (exercise.posture == posture) PracticeToLog.exercise(exercise),
          ],
        ),
    ],
  };
  return showAppSheet<PracticeToLog>(
    context: context,
    builder: (_) => _SessionPickerSheet(
      title: isExercise
          ? 'Which exercise did you do?'
          : 'Which video did you complete?',
      groups: groups,
    ),
  );
}

class _SessionPickerSheet extends StatelessWidget {
  final String title;
  final List<(String, List<PracticeToLog>)> groups;

  const _SessionPickerSheet({required this.title, required this.groups});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final items = <Object>[
      for (final (name, sessions) in groups) ...[name, ...sessions],
    ];
    return SheetFrame(
      title: title,
      child: ListView.builder(
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        itemCount: items.length,
        itemBuilder: (context, index) => switch (items[index]) {
          final PracticeToLog practice => _PickerRow(
            title: practice.title,
            facts: practice.facts,
            onTap: () => Navigator.pop(context, practice),
          ),
          final name => Padding(
            padding: EdgeInsets.only(
              top: index == 0 ? 0 : AppSpace.s6,
              bottom: AppSpace.s1,
            ),
            child: Semantics(
              header: true,
              child: WholeWordText('$name', style: textTheme.titleLarge),
            ),
          ),
        },
      ),
    );
  }
}

class _PickerRow extends StatelessWidget {
  final String title;
  final List<Fact> facts;
  final VoidCallback onTap;

  const _PickerRow({
    required this.title,
    required this.facts,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: [title, for (final (_, text) in facts) text].join(', '),
    excludeSemantics: true,
    onTap: onTap,
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.control),
        onTap: () {
          HapticUtils.selectionClick();
          onTap();
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSpace.row),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpace.s3),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      WholeWordText(
                        title,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      if (facts.isNotEmpty) ...[
                        const SizedBox(height: AppSpace.hair),
                        FactsLine(facts),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: AppSpace.s3),
                const RowChevron(),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
