import 'package:flutter/material.dart';

import '../motion_coach/guide_pose_picture.dart';
import '../motion_coach/motion_exercise_catalog.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart' show scaledIconSize;
import '../widgets/liquid_glass.dart' show raisedDecoration;
import '../widgets/modern_button.dart';

/// The way into Motion Coach from Home and Practice.
///
/// The card shows what it is given and loads nothing. For someone who has not
/// used Motion Coach, leave [next] out: the card says what the feature does and
/// offers "Choose an exercise". Afterward it names the [next] exercise, with a
/// button for that exercise and one for all of them.
///
/// The picture and the text open the same place as the main button, so a finger
/// that misses the button by a little still gets there. No tap on this card
/// starts the camera.
class MotionCoachCard extends StatefulWidget {
  const MotionCoachCard({
    super.key,
    required this.onOpenAll,
    this.next,
    this.onOpenNext,
    this.doneToday,
    this.isFilled = false,
  }) : assert(
         next == null || onOpenNext != null,
         'A next exercise needs a way to open it.',
       );

  /// Opens the Motion Coach home.
  final VoidCallback onOpenAll;

  /// The exercise to name, which is the one that Motion Coach suggests.
  final MotionExerciseDefinition? next;

  /// Opens the page of [next].
  final VoidCallback? onOpenNext;

  /// Short name of the exercise or the routine practiced today.
  final String? doneToday;

  /// Fills the main button, for a day that suggests movement.
  final bool isFilled;

  @override
  State<MotionCoachCard> createState() => _MotionCoachCardState();
}

class _MotionCoachCardState extends State<MotionCoachCard> {
  static const double _pictureSize = 72;

  bool _pressed = false;

  VoidCallback get _open =>
      widget.next == null ? widget.onOpenAll : widget.onOpenNext!;

  @override
  Widget build(BuildContext context) {
    final large = usesLargeText(context);
    final still = MediaQuery.disableAnimationsOf(context);
    final next = widget.next;

    return AnimatedScale(
      scale: _pressed && !still ? AppMotion.pressScale : 1,
      duration: AppMotion.press,
      curve: AppMotion.curve,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // The main button is the same action for a screen reader.
        excludeFromSemantics: true,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: () {
          HapticUtils.lightImpact();
          _open();
        },
        child: DecoratedBox(
          decoration: raisedDecoration(context),
          child: Padding(
            padding: const EdgeInsets.all(AppSpace.s4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    // Large text needs the width of the picture.
                    if (!large) ...[
                      _Picture(
                        exercise: next ?? seatedArmRaiseExercise,
                        size: _pictureSize,
                      ),
                      const SizedBox(width: AppSpace.s4),
                    ],
                    Expanded(child: _words(context, showsFacts: !large)),
                  ],
                ),
                const SizedBox(height: AppSpace.s4),
                _buttons(context),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _words(BuildContext context, {required bool showsFacts}) {
    final textTheme = Theme.of(context).textTheme;
    final next = widget.next;
    final doneToday = widget.doneToday;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: WholeWordText('Motion Coach', style: textTheme.titleLarge),
        ),
        const SizedBox(height: AppSpace.hair),
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (doneToday != null)
                WholeWordText(
                  'Done today: $doneToday',
                  style: textTheme.bodyMedium,
                ),
              if (next == null)
                WholeWordText(
                  'Exercise with feedback from your camera.',
                  style: textTheme.bodyMedium,
                )
              else ...[
                WholeWordText(
                  'Next: ${next.shortTitle}',
                  style: textTheme.titleSmall,
                ),
                if (doneToday == null && showsFacts) MetadataLine(next.facts),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buttons(BuildContext context) {
    final next = widget.next;
    if (next == null) {
      return _mainButton('Choose an exercise', onPressed: widget.onOpenAll);
    }
    final view = _mainButton(
      _viewLabel,
      semanticLabel: 'View exercise, ${next.shortTitle}',
      onPressed: widget.onOpenNext!,
    );
    final all = ModernButton(
      text: 'All exercises',
      isOutlined: true,
      padding: _buttonPadding,
      onPressed: widget.onOpenAll,
    );
    return LayoutBuilder(
      builder: (context, box) => _labelsFit(context, box.maxWidth)
          ? Row(
              children: [
                Expanded(child: view),
                const SizedBox(width: AppSpace.s3),
                Expanded(child: all),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                view,
                const SizedBox(height: AppSpace.s3),
                all,
              ],
            ),
    );
  }

  static const EdgeInsets _buttonPadding = EdgeInsets.symmetric(
    horizontal: AppSpace.s2,
    vertical: 15,
  );

  /// Whether the longer label and its chevron fit on one line in half of
  /// [width]. Text size, Bold Text, and high contrast all change the answer.
  static bool _labelsFit(BuildContext context, double width) {
    final label = TextPainter.computeMaxIntrinsicWidth(
      text: TextSpan(
        text: _viewLabel,
        style: Theme.of(context).textTheme.labelLarge,
      ),
      textDirection: Directionality.of(context),
      textScaler: buttonTextScaler(context),
    );
    final chevron = AppSpace.s2 + scaledIconSize(context, 16);
    return label + chevron + _buttonPadding.horizontal <=
        (width - AppSpace.s3) / 2;
  }

  static const String _viewLabel = 'View exercise';

  Widget _mainButton(
    String text, {
    required VoidCallback onPressed,
    String? semanticLabel,
  }) => widget.isFilled
      ? ModernButton(
          text: text,
          semanticLabel: semanticLabel,
          trailingIcon: AppIcons.forward,
          padding: _buttonPadding,
          onPressed: onPressed,
        )
      : ModernButton.tinted(
          text: text,
          semanticLabel: semanticLabel,
          trailingIcon: AppIcons.forward,
          padding: _buttonPadding,
          onPressed: onPressed,
        );
}

/// The figure of an exercise at its most telling moment.
class _Picture extends StatelessWidget {
  const _Picture({required this.exercise, required this.size});

  final MotionExerciseDefinition exercise;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: context.colors.surfaceVariant,
        borderRadius: BorderRadius.circular(AppRadius.control),
      ),
      child: SizedBox.square(
        dimension: size,
        child: GuidePosePicture(exercise: exercise),
      ),
    ),
  );
}
