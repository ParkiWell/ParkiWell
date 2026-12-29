import 'package:flutter/material.dart';

import '../motion_coach/motion_analysis.dart' show motionCoachAvailable;
import '../services/feature_flags.dart';
import '../services/today_plan.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart' show scaledIconSize;
import 'motion_coach_card.dart';

/// What Home can open.
class HomeActions {
  final VoidCallback addMedication;
  final VoidCallback logSymptom;
  final VoidCallback openMovement;
  final VoidCallback openSpeech;

  const HomeActions({
    required this.addMedication,
    required this.logSymptom,
    required this.openMovement,
    required this.openSpeech,
  });
}

/// The things a person can start at any time: practice with Motion Coach, and
/// log a symptom. The one that [step] suggests comes first.
class QuickActions extends StatelessWidget {
  final HomeActions actions;
  final NextStep step;

  /// Tour targets.
  final GlobalKey? logSymptomKey;
  final GlobalKey? motionCoachKey;

  const QuickActions({
    super.key,
    required this.actions,
    required this.step,
    this.logSymptomKey,
    this.motionCoachKey,
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: FeatureFlags.shared,
    builder: (context, _) {
      final colors = context.colors;
      final step = this.step;
      final suggestsSymptom = step is LogSymptomStep;
      final logSymptom = _ActionTile(
        key: logSymptomKey,
        icon: AppIcons.symptom,
        label: 'Log a symptom',
        tint: colors.symptom,
        onPressed: actions.logSymptom,
      );
      final tiles = <Widget>[
        if (step is PracticeStep && step.isSpeech)
          _ActionTile(
            icon: AppIcons.speech,
            label: 'Browse speech sessions',
            tint: colors.speech,
            onPressed: actions.openSpeech,
          ),
        if (step is PracticeStep && !step.isSpeech && !motionCoachAvailable)
          _ActionTile(
            icon: AppIcons.movement,
            label: 'Browse movement sessions',
            tint: colors.movement,
            onPressed: actions.openMovement,
          ),
        if (suggestsSymptom) logSymptom,
        if (motionCoachAvailable) MotionCoachCard(key: motionCoachKey),
        if (!suggestsSymptom) logSymptom,
      ];
      return Column(
        children: [
          for (final (index, tile) in tiles.indexed) ...[
            if (index > 0) const SizedBox(height: AppSpace.s3),
            tile,
          ],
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

    return AnimatedScale(
      scale: _pressed && !still ? 0.97 : 1,
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOut,
      child: Semantics(
        button: true,
        child: Material(
          color: colors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.card),
            side: BorderSide(color: colors.hairline),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onHighlightChanged: (value) => setState(() => _pressed = value),
            onTap: widget.onPressed,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: 64,
                minWidth: double.infinity,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpace.card,
                  vertical: AppSpace.s4,
                ),
                child: Row(
                  children: [
                    // Large text needs the width of the icon.
                    if (!usesLargeText(context)) ...[
                      Icon(
                        widget.icon,
                        size: scaledIconSize(context, 28),
                        color: widget.tint,
                      ),
                      const SizedBox(width: AppSpace.s4),
                    ],
                    Expanded(
                      child: Text(
                        widget.label,
                        style: Theme.of(context).textTheme.titleMedium,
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

/// Opens the symptom form with a light press haptic.
void openSymptomForm(BuildContext context) {
  HapticUtils.lightImpact();
  // The form returns to the screen that opened it when it gets this
  // argument. Home then shows the new entry in the day.
  Navigator.pushNamed(context, '/editLogScreen', arguments: 'fromList');
}
