import 'package:flutter/material.dart';

import '../services/app_logger.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/modern_button.dart';
import 'motion_exercise_catalog.dart';
import 'motion_reference_library.dart';
import 'motion_report_controller.dart';
import 'motion_session_history.dart';
import 'motion_session_launcher.dart';

/// The buttons at the end of a report.
class MotionReportActions extends StatelessWidget {
  const MotionReportActions({
    super.key,
    this.onPractice,
    this.onShare,
    this.onDelete,
    this.onSave,
    this.caption,
  });

  /// Null for an exercise that the app no longer has.
  final VoidCallback? onPractice;

  /// Opens the share sheet from the button at this position.
  final ValueChanged<Rect?>? onShare;
  final VoidCallback? onDelete;

  /// Set when the result could not be stored.
  final VoidCallback? onSave;

  /// What happens to the video and the report afterwards.
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final AppColors colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (onSave case final VoidCallback onSave) ...<Widget>[
          Semantics(
            liveRegion: true,
            child: Text(
              'This report could not be saved on this phone.',
              style: text.bodyLarge,
            ),
          ),
          const SizedBox(height: 12),
          ModernButton(text: 'Save again', isOutlined: true, onPressed: onSave),
          const SizedBox(height: 24),
        ],
        if (onPractice case final VoidCallback onPractice)
          ModernButton(text: 'Practice again', onPressed: onPractice),
        if (onShare case final ValueChanged<Rect?> onShare) ...<Widget>[
          const SizedBox(height: 12),
          Builder(
            builder: (BuildContext context) => ModernButton(
              text: 'Save or share the video',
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
            ),
          ),
        ],
        if (caption case final String caption) ...<Widget>[
          const SizedBox(height: 16),
          Text(caption, textAlign: TextAlign.center, style: text.bodyMedium),
        ],
        if (onDelete case final VoidCallback onDelete) ...<Widget>[
          const SizedBox(height: 12),
          TextButton(
            style: TextButton.styleFrom(
              minimumSize: const Size.fromHeight(AppSpace.control),
              foregroundColor: colors.error,
            ),
            onPressed: onDelete,
            child: const Text('Delete this result'),
          ),
        ],
      ],
    );
  }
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

/// Ask, then remove [record]. Returns whether it is gone.
Future<bool> confirmDeleteReport(
  BuildContext context,
  MotionSessionRecord record,
  MotionSessionHistory history,
) async {
  final bool? delete = await showDialog<bool>(
    context: context,
    builder: (BuildContext context) => AlertDialog(
      title: const Text('Delete this result?'),
      content: const Text(
        'The score, the written report, and every repetition are removed '
        'from this phone, and from your account if you back up results. You '
        'cannot undo this.',
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Keep it'),
        ),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: context.colors.error),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  if (delete != true) return false;
  try {
    await deleteStoredReport(record, history);
    return true;
  } on Object catch (error, stackTrace) {
    AppLogger().warning('Report could not be deleted', error, stackTrace);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not delete it. Try again.')),
      );
    }
    return false;
  }
}
