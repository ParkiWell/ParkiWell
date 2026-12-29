import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../motion_coach/motion_exercise_catalog.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';

/// Offers the camera check for the exercise of this session.
class MotionCheckSection extends StatelessWidget {
  final MotionExerciseDefinition exercise;
  final MotionExerciseVideoSegment segment;
  final bool isOpening;
  final bool isShowingDemo;
  final VoidCallback onTry;
  final VoidCallback onWatchDemo;

  const MotionCheckSection({
    super.key,
    required this.exercise,
    required this.segment,
    required this.isOpening,
    required this.isShowingDemo,
    required this.onTry,
    required this.onWatchDemo,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.section),
      child: GlassSurface(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SectionHeading(title: 'Check your movement'),
            const SizedBox(height: 10),
            Text(exercise.title, style: textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              'Record ${exercise.recordingRepetitionLabel} comfortable raises '
              'and get private, on-device observations. The video stays on '
              'this device.',
              style: textTheme.bodyMedium,
            ),
            const SizedBox(height: 20),
            ModernButton(
              text: 'Try motion check',
              icon: AppIcons.motionCoach,
              isOutlined: true,
              isLoading: isOpening,
              onPressed: onTry,
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: onWatchDemo,
              style: TextButton.styleFrom(
                minimumSize: const Size.fromHeight(AppSpace.control),
              ),
              child: Text(
                isShowingDemo
                    ? 'Replay the ${segment.demoDurationSeconds}-second demo'
                    : 'Watch the ${segment.demoDurationSeconds}-second demo',
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Says that the player shows the short demo, with the way back to the full
/// session.
class DemoNotice extends StatelessWidget {
  final MotionExerciseVideoSegment segment;
  final VoidCallback onShowFull;

  const DemoNotice({
    super.key,
    required this.segment,
    required this.onShowFull,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      // The note and the button share a line when they fit.
      child: OverflowBar(
        alignment: MainAxisAlignment.spaceBetween,
        overflowAlignment: OverflowBarAlignment.start,
        spacing: 12,
        overflowSpacing: 4,
        children: [
          Text(
            'Short demo, ${segment.demoTimeRangeLabel}, with '
            '${segment.demonstrationRepetitions} guided repetitions',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          TextButton.icon(
            onPressed: onShowFull,
            icon: const Icon(AppIcons.refresh, size: 18),
            label: const Text('Full session'),
          ),
        ],
      ),
    );
  }
}

/// Records and plays back a private practice video.
class PracticeRecordingSection extends StatelessWidget {
  /// The recording, or null when there is none to show.
  final VideoPlayerController? recording;
  final bool hasRecording;
  final bool isRecording;
  final VoidCallback onRecord;
  final VoidCallback onDelete;
  final VoidCallback onTogglePlayback;

  const PracticeRecordingSection({
    super.key,
    required this.recording,
    required this.hasRecording,
    required this.isRecording,
    required this.onRecord,
    required this.onDelete,
    required this.onTogglePlayback,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final recording = this.recording;
    final isPlaying = recording?.value.isPlaying ?? false;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppSpace.section),
        const SectionHeading(
          title: 'Record yourself',
          description:
              'Compare your movement with the session. The recording is '
              'private, and it is deleted when you leave this page.',
        ),
        const SizedBox(height: AppSpace.tight),
        if (recording != null && recording.value.isInitialized) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.card),
            child: AspectRatio(
              aspectRatio: recording.value.aspectRatio,
              child: VideoPlayer(recording),
            ),
          ),
          const SizedBox(height: 12),
          ModernButton(
            text: isPlaying ? 'Pause preview' : 'Play preview',
            icon: isPlaying ? AppIcons.pause : AppIcons.play,
            isOutlined: true,
            onPressed: onTogglePlayback,
          ),
          const SizedBox(height: 12),
        ],
        ModernButton(
          text: hasRecording ? 'Record again' : 'Record a video',
          icon: AppIcons.video,
          isOutlined: true,
          isLoading: isRecording,
          onPressed: onRecord,
        ),
        if (hasRecording) ...[
          const SizedBox(height: 4),
          OverflowBar(
            alignment: MainAxisAlignment.spaceBetween,
            overflowAlignment: OverflowBarAlignment.start,
            spacing: 12,
            children: [
              TextButton(
                onPressed: () => showRecordingReview(context),
                child: const Text('What to look for'),
              ),
              TextButton(
                onPressed: onDelete,
                style: TextButton.styleFrom(foregroundColor: colors.error),
                child: const Text('Delete recording'),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Lists questions for a private self-check of the recording.
Future<void> showRecordingReview(BuildContext context) => showDialog<void>(
  context: context,
  builder: (dialogContext) {
    final textTheme = Theme.of(dialogContext).textTheme;
    return AlertDialog(
      scrollable: true,
      title: const Text('Review your recording'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final question in const [
            'Did the pace feel controlled and comfortable?',
            'Could you move through a comfortable range?',
            'Stop and contact your care team if anything felt unsafe.',
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.tight),
              child: Text(question, style: textTheme.bodyLarge),
            ),
          const Text('ParkiWell does not score or diagnose this recording.'),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Close'),
        ),
      ],
    );
  },
);
