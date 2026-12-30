import 'package:flutter/material.dart';

import '../motion_coach/motion_analysis.dart' show motionCoachAvailable;
import '../services/feature_flags.dart';
import '../services/today_plan.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart' show scaledIconSize;
import '../widgets/liquid_glass.dart' show raisedDecoration;
import '../widgets/motion_coach_entry.dart';
import 'motion_coach_card.dart';

/// What Home can open.
class HomeActions {
  final VoidCallback addMedication;
  final VoidCallback logSymptom;

  /// The guided movement videos. Motion Coach has its own card.
  final VoidCallback openMovement;
  final VoidCallback openSpeech;

  const HomeActions({
    required this.addMedication,
    required this.logSymptom,
    required this.openMovement,
    required this.openSpeech,
  });
}

/// The things a person can start at any time: log a symptom, open the guided
/// movement or speech videos, and practice with Motion Coach.
///
/// Every action is always here, whatever the health priorities are. The tiles
/// keep their order, so each one stays where the hand expects it. A suggestion
/// for the day fills its tile. The tiles come first, which keeps symptom
/// logging in view on a small phone, except when the day suggests movement and
/// Motion Coach can answer that.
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
    builder: (context, _) =>
        LayoutBuilder(builder: (context, box) => _build(context, box.maxWidth)),
  );

  Widget _build(BuildContext context, double width) {
    final colors = context.colors;
    final step = this.step;
    final suggestsSymptom = step is LogSymptomStep;
    final suggestsSpeech = step is PracticeStep && step.isSpeech;
    final suggestsMovement = step is PracticeStep && !step.isSpeech;

    // Five times the font size is the width of "Movement". When a third of the
    // row cannot hold it, the tiles become a list.
    final fontSize = Theme.of(context).textTheme.titleSmall?.fontSize ?? 16;
    final tileWidth = (width - AppSpace.s3 * 2) / 3;
    final sideBySide =
        tileWidth - AppSpace.s2 * 2 >=
        MediaQuery.textScalerOf(context).scale(fontSize) * 5;

    final actionTiles = [
      _ActionTile(
        key: logSymptomKey,
        icon: AppIcons.symptom,
        label: 'Log a symptom',
        tint: colors.symptom,
        isSuggested: suggestsSymptom,
        isUpright: sideBySide,
        onPressed: actions.logSymptom,
      ),
      _ActionTile(
        icon: AppIcons.movement,
        label: 'Movement sessions',
        hint: 'Opens guided videos',
        tint: colors.movement,
        isSuggested: suggestsMovement && !motionCoachAvailable,
        isUpright: sideBySide,
        onPressed: actions.openMovement,
      ),
      _ActionTile(
        icon: AppIcons.speech,
        label: 'Speech sessions',
        hint: 'Opens guided videos',
        tint: colors.speech,
        isSuggested: suggestsSpeech,
        isUpright: sideBySide,
        onPressed: actions.openSpeech,
      ),
    ];
    final tiles = sideBySide
        ? IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, tile) in actionTiles.indexed) ...[
                  if (index > 0) const SizedBox(width: AppSpace.s3),
                  Expanded(child: tile),
                ],
              ],
            ),
          )
        : Column(
            children: [
              for (final (index, tile) in actionTiles.indexed) ...[
                if (index > 0) const SizedBox(height: AppSpace.s2),
                tile,
              ],
            ],
          );
    if (!motionCoachAvailable) return tiles;

    final coach = MotionCoachCard(
      key: motionCoachKey,
      isFilled: suggestsMovement,
      onOpenAll: () => openMotionCoach(context),
    );
    return Column(
      children: [
        suggestsMovement ? coach : tiles,
        const SizedBox(height: AppSpace.s3),
        suggestsMovement ? tiles : coach,
      ],
    );
  }
}

class _ActionTile extends StatefulWidget {
  final IconData icon;
  final String label;

  /// Says more to a screen reader than the label.
  final String? hint;
  final Color tint;

  /// True for the action that the day suggests, which is filled.
  final bool isSuggested;

  /// True when the icon sits above the label.
  final bool isUpright;
  final VoidCallback onPressed;

  const _ActionTile({
    super.key,
    required this.icon,
    required this.label,
    required this.tint,
    required this.isSuggested,
    required this.isUpright,
    required this.onPressed,
    this.hint,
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
    final suggested = widget.isSuggested;
    final upright = widget.isUpright;
    final icon = Icon(
      widget.icon,
      size: scaledIconSize(context, 28),
      color: suggested ? colors.textOnPrimary : widget.tint,
    );
    final label = Text(
      widget.label,
      textAlign: upright ? TextAlign.center : TextAlign.start,
      style: Theme.of(context).textTheme.titleSmall?.copyWith(
        color: suggested ? colors.textOnPrimary : null,
      ),
    );

    return AnimatedScale(
      scale: _pressed && !still ? AppMotion.pressScale : 1,
      duration: AppMotion.press,
      curve: AppMotion.curve,
      child: Semantics(
        button: true,
        hint: widget.hint,
        child: DecoratedBox(
          decoration: raisedDecoration(
            context,
            color: suggested ? context.filledButtonColor : null,
          ),
          child: Material(
            type: MaterialType.transparency,
            borderRadius: BorderRadius.circular(AppRadius.card),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onHighlightChanged: (value) => setState(() => _pressed = value),
              onTap: widget.onPressed,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: 64,
                  minWidth: double.infinity,
                ),
                child: upright
                    ? Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpace.s2,
                          vertical: AppSpace.s4,
                        ),
                        child: Column(
                          children: [
                            icon,
                            const SizedBox(height: AppSpace.s2),
                            label,
                          ],
                        ),
                      )
                    : Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpace.card,
                          vertical: AppSpace.s4,
                        ),
                        child: Row(
                          children: [
                            // Large text needs the width of the icon.
                            if (!usesLargeText(context)) ...[
                              icon,
                              const SizedBox(width: AppSpace.s4),
                            ],
                            Expanded(child: label),
                          ],
                        ),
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
