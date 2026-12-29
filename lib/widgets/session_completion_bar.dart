import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import 'liquid_glass.dart' show surfaceShadow;
import 'modern_button.dart';
import 'recovery_log_sheet.dart';

/// The completion action of a session player. It belongs in the dock of the
/// page.
///
/// One visit logs a session once. After a save the button gives way to a
/// confirmation, so a second tap cannot add a duplicate entry.
class SessionCompletionBar extends StatefulWidget {
  final String title;
  final RecoveryLogSave onLog;

  const SessionCompletionBar({
    super.key,
    required this.title,
    required this.onLog,
  });

  @override
  State<SessionCompletionBar> createState() => _SessionCompletionBarState();
}

class _SessionCompletionBarState extends State<SessionCompletionBar> {
  bool _isOpen = false;

  /// Times this session has been done, known after a save.
  int? _count;

  Future<void> _handleLog() async {
    if (_isOpen || _count != null) return;
    setState(() => _isOpen = true);
    // The sheet reports its own save errors and stays open for another try.
    final count = await showRecoveryLogSheet(
      context: context,
      title: widget.title,
      onSave: widget.onLog,
    );
    if (!mounted) return;
    if (count != null) HapticUtils.success();
    setState(() {
      _isOpen = false;
      _count = count;
    });
  }

  @override
  Widget build(BuildContext context) {
    final count = _count;
    return AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 220),
      child: count == null
          ? ModernButton(
              key: const ValueKey('log'),
              text: 'I finished this session',
              icon: AppIcons.check,
              width: double.infinity,
              onPressed: _handleLog,
            )
          : _DoneSurface(key: const ValueKey('logged'), count: count),
    );
  }
}

/// Confirms the save and leads back to where the session was opened.
class _DoneSurface extends StatelessWidget {
  final int count;

  const _DoneSurface({super.key, required this.count});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      constraints: const BoxConstraints(minHeight: 68),
      padding: const EdgeInsets.fromLTRB(20, 10, 8, 10),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppRadius.hero),
        border: Border.all(color: colors.hairline),
        boxShadow: surfaceShadow(context),
      ),
      child: Row(
        children: [
          _DrawnCheck(color: colors.success, size: 30),
          const SizedBox(width: 14),
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Added to History', style: textTheme.titleMedium),
                  Text(
                    count == 1 ? 'Your first time' : '$count times so far',
                    style: textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
          ),
          TextButton(
            onPressed: () {
              HapticUtils.lightImpact();
              Navigator.of(context).maybePop();
            },
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }
}

/// A check in a ring that draws itself once.
class _DrawnCheck extends StatelessWidget {
  final Color color;
  final double size;

  const _DrawnCheck({required this.color, required this.size});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 450),
      curve: Curves.easeInOutCubic,
      builder: (context, progress, _) => CustomPaint(
        size: Size.square(size),
        painter: _CheckPainter(progress: progress, color: color),
      ),
    );
  }
}

class _CheckPainter extends CustomPainter {
  final double progress;
  final Color color;

  const _CheckPainter({required this.progress, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.width;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = unit * 0.09
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    // The ring takes the first half of the time, and the check the second.
    canvas.drawArc(
      Rect.fromCircle(center: size.center(Offset.zero), radius: unit * 0.45),
      -1.57,
      6.2832 * (progress * 2).clamp(0.0, 1.0),
      false,
      paint,
    );
    final drawn = (progress * 2 - 1).clamp(0.0, 1.0);
    if (drawn == 0) return;
    final check = Path()
      ..moveTo(unit * 0.29, unit * 0.52)
      ..lineTo(unit * 0.44, unit * 0.67)
      ..lineTo(unit * 0.72, unit * 0.36);
    final metric = check.computeMetrics().first;
    canvas.drawPath(metric.extractPath(0, metric.length * drawn), paint);
  }

  @override
  bool shouldRepaint(_CheckPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}
