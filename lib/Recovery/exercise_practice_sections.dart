import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../motion_coach/motion_exercise_catalog.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/words.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_modal.dart';
import '../widgets/liquid_glass.dart' show SectionHeading;
import '../widgets/modern_button.dart';

/// Offers Motion Coach for the exercise of this session.
class MotionCoachSection extends StatelessWidget {
  final MotionExerciseDefinition exercise;
  final MotionExerciseVideoSegment segment;
  final bool isOpening;
  final bool isShowingDemo;
  final VoidCallback onTry;
  final VoidCallback onWatchDemo;

  const MotionCoachSection({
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
    final seconds = segment.demoDurationSeconds;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.section),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeading(
            title: 'Practice with Motion Coach',
            description:
                'Try one exercise from this session with camera feedback. The '
                'recording stays on your device and is deleted when you close '
                'your report.',
          ),
          const SizedBox(height: AppSpace.s3),
          Text(
            exercise.shortTitle,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          Text(
            '${exercise.recordingRepetitionLabel} repetitions',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: AppSpace.s4),
          ModernButton(
            text: 'Start with the camera',
            icon: AppIcons.motionCoach,
            isOutlined: true,
            isLoading: isOpening,
            onPressed: onTry,
          ),
          const SizedBox(height: AppSpace.s2),
          TextActionButton(
            text: isShowingDemo
                ? 'Replay the $seconds-second demonstration'
                : 'Watch a $seconds-second demonstration',
            onPressed: onWatchDemo,
          ),
        ],
      ),
    );
  }
}

/// Says that the player shows the demonstration of one exercise, with the way
/// back to the full session.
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
    final repetitions = segment.demonstrationRepetitions;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.s3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Exercise demonstration',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          FactsLine([
            (AppIcons.clock, segment.demoTimeRangeLabel),
            (AppIcons.repetitions, counted(repetitions, 'repetition')),
          ]),
          const SizedBox(height: AppSpace.s3),
          ModernButton(
            text: 'Show full session',
            isOutlined: true,
            onPressed: onShowFull,
          ),
        ],
      ),
    );
  }
}

/// Records a practice video and plays it back.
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
    final recording = this.recording;
    final isPlaying = recording?.value.isPlaying ?? false;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppSpace.section),
        const SectionHeading(
          title: 'Record yourself (optional)',
          description:
              'You can record up to 3 minutes and watch your movements '
              'alongside the video. The recording stays on your device and is '
              'deleted when you leave this screen.',
        ),
        const SizedBox(height: AppSpace.s4),
        if (recording != null && recording.value.isInitialized) ...[
          // A portrait recording at full width would fill the screen.
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 420),
            child: Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.card),
                child: AspectRatio(
                  aspectRatio: recording.value.aspectRatio,
                  child: Semantics(
                    image: true,
                    label: 'Your recording',
                    child: VideoPlayer(recording),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpace.s3),
          ModernButton(
            text: isPlaying ? 'Pause playback' : 'Play recording',
            icon: isPlaying ? AppIcons.pause : AppIcons.play,
            isOutlined: true,
            onPressed: onTogglePlayback,
          ),
          const SizedBox(height: AppSpace.s3),
        ],
        ModernButton(
          text: hasRecording ? 'Record again' : 'Record a video',
          icon: AppIcons.video,
          isOutlined: true,
          isLoading: isRecording,
          onPressed: onRecord,
        ),
        if (hasRecording) ...[
          const SizedBox(height: AppSpace.s2),
          TextActionButton(
            text: 'What to look for',
            onPressed: () => showRecordingReview(context),
          ),
          const SizedBox(height: AppSpace.s4),
          TextActionButton(
            text: 'Delete recording',
            isDestructive: true,
            onPressed: onDelete,
          ),
        ],
      ],
    );
  }
}

/// Lists questions for a self-check of the recording.
Future<void> showRecordingReview(BuildContext context) => showAppDialog<void>(
  context: context,
  builder: (dialogContext) {
    final textTheme = Theme.of(dialogContext).textTheme;
    return AlertDialog(
      scrollable: true,
      title: const Text('What to look for'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final text in const [
            'Is your pace steady and comfortable?',
            'Are you staying within a comfortable range?',
            'If anything feels unsafe, stop and contact your care team.',
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.tight),
              child: Text(text, style: textTheme.bodyLarge),
            ),
          const Text("ParkiWell doesn't analyze or score this recording."),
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
