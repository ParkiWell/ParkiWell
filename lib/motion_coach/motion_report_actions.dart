import 'dart:async';

import 'package:flutter/material.dart';

import '../Manage/confirm_delete.dart';
import '../services/app_logger.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/app_feedback.dart';
import '../widgets/modern_button.dart';
import '../widgets/status_card.dart';
import 'motion_exercise_catalog.dart';
import 'motion_exercise_page.dart';
import 'motion_manual_page.dart';
import 'motion_reference_library.dart';
import 'motion_report_controller.dart';
import 'motion_session_history.dart';
import 'motion_session_launcher.dart';

/// The buttons at the end of a report.
class MotionReportActions extends StatelessWidget {
  const MotionReportActions({
    super.key,
    this.onPractice,
    this.onDelete,
    this.onSave,
    this.caption,
  });

  /// Null for an exercise that the app no longer has.
  final VoidCallback? onPractice;

  final VoidCallback? onDelete;

  /// Set when the result could not be stored.
  final VoidCallback? onSave;

  /// Where the report is afterwards.
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (onSave case final VoidCallback onSave) ...<Widget>[
          StatusCard(
            title: 'Report not saved',
            lines: const <String>[
              "This report couldn't be saved on this device. You'll lose it "
                  'when you leave this page.',
            ],
            tone: StatusTone.attention,
            isLive: true,
            actions: <Widget>[
              ModernButton(
                text: 'Try saving again',
                isOutlined: true,
                onPressed: onSave,
              ),
            ],
          ),
          const SizedBox(height: AppSpace.s6),
        ],
        if (onPractice case final VoidCallback onPractice)
          ModernButton(text: 'Practice again', onPressed: onPractice),
        if (caption case final String caption
            when caption.isNotEmpty) ...<Widget>[
          const SizedBox(height: AppSpace.s4),
          Text(caption, style: text.bodyMedium),
        ],
        if (onDelete case final VoidCallback onDelete) ...<Widget>[
          const SizedBox(height: AppSpace.s6),
          TextActionButton(
            text: 'Delete this result',
            isDestructive: true,
            onPressed: onDelete,
          ),
        ],
      ],
    );
  }
}

/// Stands next to every offer to keep a recording.
const String motionVideoDeletion =
    'The video will be deleted when you leave this page.';

/// Keeps a recording that the app is about to delete.
class MotionShareVideoButton extends StatelessWidget {
  const MotionShareVideoButton({super.key, required this.onShare});

  /// Opens the share sheet from the button at this position.
  final ValueChanged<Rect?> onShare;

  @override
  Widget build(BuildContext context) => ModernButton(
    text: 'Save or share video',
    icon: AppIcons.share,
    isOutlined: true,
    onPressed: () {
      final RenderObject? box = context.findRenderObject();
      onShare(
        box is RenderBox && box.hasSize
            ? box.localToGlobal(Offset.zero) & box.size
            : null,
      );
    },
  );
}

/// Close the report, then start the exercise with the live coach.
void practiceAgain(
  BuildContext context,
  MotionExerciseDefinition exercise, {
  MotionReferenceLibrary? library,
  MotionSessionHistory? history,
}) {
  final NavigatorState navigator = Navigator.of(context)..pop();
  startMotionExercise(
    navigator.context,
    exercise,
    library: library,
    history: history,
  );
}

/// Open the page of an exercise from an earlier result. The camera starts only
/// from there, because the person has not just been in front of it.
void openExercise(
  BuildContext context,
  MotionExerciseDefinition exercise, {
  required MotionSessionHistory history,
}) => unawaited(
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => MotionExercisePage(exercise: exercise, history: history),
    ),
  ),
);

/// Close the report, then open the exercise with the figure and the voice.
void practiceWithoutCamera(
  BuildContext context,
  MotionExerciseDefinition exercise,
) {
  final NavigatorState navigator = Navigator.of(context)..pop();
  navigator.push(
    MaterialPageRoute<void>(
      builder: (_) => MotionManualPage(exercise: exercise),
    ),
  );
}

/// Ask, then remove [record]. Returns whether it is gone.
Future<bool> confirmDeleteReport(
  BuildContext context,
  MotionSessionRecord record,
  MotionSessionHistory history,
) async {
  final bool delete = await confirmDelete(
    context,
    title: 'Delete this result?',
    message:
        'The score, report, and repetition data will be permanently deleted '
        'from this device, and from your account if they were backed up. '
        "Your practice history won't change.",
    keepLabel: 'Keep result',
    deleteLabel: 'Delete result',
  );
  if (!delete) return false;
  try {
    await deleteStoredReport(record, history);
    return true;
  } on Object catch (error, stackTrace) {
    AppLogger().warning('Report could not be deleted', error, stackTrace);
    if (context.mounted) {
      showAppMessage(context, "Couldn't delete the result. Try again.");
    }
    return false;
  }
}
