import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/modern_button.dart' show buttonTextScaler;
import 'motion_coach_layout.dart';
import 'motion_report_compare.dart';
import 'motion_report_player.dart';

/// Shown while a video is analyzed. The number is the share of the video that
/// has been read, and the still picture follows it.
class MotionReportAnalyzing extends StatelessWidget {
  const MotionReportAnalyzing({
    super.key,
    required this.progress,
    required this.comparing,
    required this.player,
    required this.onCancel,
  });

  final ValueListenable<double> progress;

  /// Whether the video has been read and the movement is being compared.
  final bool comparing;

  /// The video once it can show a picture, or null.
  final MotionReportPlayer? player;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final Size screen = MediaQuery.sizeOf(context);
    const Color quiet = Color(0xFFB8C4DA);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: reportVideoGround,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpace.gutter),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: motionContentMaxWidth,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    SizedBox(
                      height:
                          (screen.height *
                                  (usesLargeText(context) ? 0.28 : 0.48))
                              .clamp(200.0, 620.0),
                      child: _Still(player: player),
                    ),
                    const SizedBox(height: AppSpace.s6),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        comparing
                            ? 'Comparing with the demonstration…'
                            : 'Analyzing your movement…',
                        style: text.titleLarge?.copyWith(color: Colors.white),
                      ),
                    ),
                    const SizedBox(height: AppSpace.s1),
                    Text(
                      'The video is analyzed on your device.',
                      style: text.bodyMedium?.copyWith(color: quiet),
                    ),
                    const SizedBox(height: AppSpace.s4),
                    ValueListenableBuilder<double>(
                      valueListenable: progress,
                      builder: (_, double value, _) =>
                          _Reading(value: comparing ? 1 : value),
                    ),
                    const SizedBox(height: AppSpace.section),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(AppSpace.control),
                        foregroundColor: Colors.white,
                        backgroundColor: Colors.transparent,
                        side: const BorderSide(color: Color(0xFF6E7F9F)),
                        shape: const StadiumBorder(),
                      ),
                      onPressed: () {
                        HapticUtils.lightImpact();
                        onCancel();
                      },
                      child: Text(
                        'Cancel analysis',
                        textAlign: TextAlign.center,
                        textScaler: buttonTextScaler(context),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The frame that is being read, in the shape of the video.
class _Still extends StatelessWidget {
  const _Still({required this.player});

  final MotionReportPlayer? player;

  @override
  Widget build(BuildContext context) {
    final MotionReportPlayer? player = this.player;
    return ExcludeSemantics(
      child: Center(
        child: AspectRatio(
          aspectRatio: (player?.aspectRatio ?? 3 / 4).clamp(0.45, 1.8),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.sheet),
            child: ColoredBox(
              color: const Color(0xFF111B31),
              child: player?.buildPicture(),
            ),
          ),
        ),
      ),
    );
  }
}

class _Reading extends StatelessWidget {
  const _Reading({required this.value});

  final double value;

  @override
  Widget build(BuildContext context) {
    final int percent = (value * 100).floor().clamp(0, 100);
    return Semantics(
      label: 'Analysis progress',
      value: '$percent percent',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            '$percent%',
            style: Theme.of(context).textTheme.displaySmall?.copyWith(
              color: Colors.white,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: AppSpace.s2),
          TweenAnimationBuilder<double>(
            tween: Tween<double>(end: value),
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 260),
            builder: (_, double shown, _) => LinearProgressIndicator(
              value: shown,
              minHeight: 8,
              borderRadius: BorderRadius.circular(4),
              color: reportTeal,
              backgroundColor: const Color(0xFF1F2D4D),
            ),
          ),
        ],
      ),
    );
  }
}
