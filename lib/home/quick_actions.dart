import 'package:flutter/material.dart';

import '../motion_coach/motion_analysis.dart' show motionCoachAvailable;
import '../services/feature_flags.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_page.dart' show scaledIconSize;
import 'motion_coach_card.dart';

/// The two things a person can start at any time: practice with the motion
/// coach, and log a symptom.
class QuickActions extends StatelessWidget {
  final VoidCallback onLogSymptom;

  /// Tour targets.
  final GlobalKey? logSymptomKey;
  final GlobalKey? motionCoachKey;

  const QuickActions({
    super.key,
    required this.onLogSymptom,
    this.logSymptomKey,
    this.motionCoachKey,
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: FeatureFlags.shared,
    builder: (context, _) {
      final colors = context.colors;
      final logSymptom = _ActionTile(
        key: logSymptomKey,
        icon: AppIcons.symptom,
        label: 'Log a symptom',
        tint: colors.symptom,
        onPressed: onLogSymptom,
      );
      if (!motionCoachAvailable) return logSymptom;

      return Column(
        children: [
          MotionCoachCard(key: motionCoachKey),
          const SizedBox(height: 14),
          logSymptom,
        ],
      );
    },
  );
}

class _ActionTile extends StatefulWidget {
  final IconData icon;
  final String label;
  final Color tint;
  final VoidCallback onPressed;

  const _ActionTile({
    super.key,
    required this.icon,
    required this.label,
    required this.tint,
    required this.onPressed,
  });

  @override
  State<_ActionTile> createState() => _ActionTileState();
}

class _ActionTileState extends State<_ActionTile> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final still = MediaQuery.disableAnimationsOf(context);
    final icon = Icon(
      widget.icon,
      size: scaledIconSize(context, 30),
      color: widget.tint,
    );
    final label = Text(
      widget.label,
      style: Theme.of(context).textTheme.titleMedium,
    );

    return AnimatedScale(
      scale: _pressed && !still ? 0.97 : 1,
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOut,
      child: Semantics(
        button: true,
        child: Material(
          color: colors.surface,
          borderRadius: BorderRadius.circular(AppRadius.card),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onHighlightChanged: (value) => setState(() => _pressed = value),
            onTap: widget.onPressed,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: 72,
                minWidth: double.infinity,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 20,
                ),
                child: Row(
                  children: [
                    icon,
                    const SizedBox(width: 16),
                    Expanded(child: label),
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

/// Opens the symptom form with a light press haptic.
void openSymptomForm(BuildContext context) {
  HapticUtils.lightImpact();
  // The form returns to the screen that opened it when it gets this
  // argument. Home then shows the new entry in the day.
  Navigator.pushNamed(context, '/editLogScreen', arguments: 'fromList');
}
