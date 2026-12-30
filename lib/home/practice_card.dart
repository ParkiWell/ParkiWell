import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart' show scaledIconSize;
import '../widgets/liquid_glass.dart' show raisedDecoration;
import '../widgets/modern_button.dart';

/// One button of a [PracticeCard].
class PracticeAction {
  const PracticeAction(this.label, this.onPressed, {this.semanticLabel});

  final String label;
  final VoidCallback onPressed;

  /// Read in place of [label], when it needs the thing that it opens.
  final String? semanticLabel;
}

/// The frame of a card that offers practice: a picture, what comes next, and one
/// or two buttons. `MotionCoachCard` and `VideoCard` fill it.
///
/// The picture and the text open the same place as the main button, so a finger
/// that misses the button by a little still gets there.
class PracticeCard extends StatefulWidget {
  const PracticeCard({
    super.key,
    required this.picture,
    required this.title,
    required this.main,
    this.other,
    this.intro,
    this.next,
    this.facts = const [],
    this.doneToday,
    this.reason,
    this.progress,
    this.isFilled = false,
  });

  /// A square mark, left out with large text.
  final Widget picture;
  final String title;

  /// What the feature does, for someone who has not used it.
  final String? intro;

  /// Name of the exercise or the session that comes next.
  final String? next;

  /// Short facts about [next].
  final List<String> facts;

  /// Name of what was practiced today. It takes the place of [facts].
  final String? doneToday;

  /// Why [next] is worth doing now, as one short sentence.
  final String? reason;

  /// The state of the weekly goal.
  final Widget? progress;
  final PracticeAction main;
  final PracticeAction? other;

  /// Fills the main button, when nothing on the page is more important.
  final bool isFilled;

  static const double _pictureSize = 72;

  @override
  State<PracticeCard> createState() => _PracticeCardState();
}

class _PracticeCardState extends State<PracticeCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final large = usesLargeText(context);
    final still = MediaQuery.disableAnimationsOf(context);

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
          widget.main.onPressed();
        },
        child: DecoratedBox(
          decoration: raisedDecoration(context),
          child: Padding(
            padding: const EdgeInsets.all(AppSpace.s4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: large ? _stacked(context) : _sideBySide(context),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _sideBySide(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final doneToday = widget.doneToday;
    return [
      Row(
        children: [
          _Picture(child: widget.picture),
          const SizedBox(width: AppSpace.s4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(widget.title, style: textTheme.titleLarge),
                ),
                const SizedBox(height: AppSpace.hair),
                MergeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (doneToday != null)
                        Text(
                          'Done today: $doneToday',
                          style: textTheme.bodyMedium,
                        ),
                      if (widget.intro case final intro?)
                        Text(intro, style: textTheme.bodyMedium),
                      if (widget.next case final next?) ...[
                        Text('Next: $next', style: textTheme.titleSmall),
                        if (doneToday == null && widget.facts.isNotEmpty)
                          MetadataLine(widget.facts),
                      ],
                      if (widget.reason case final reason?)
                        Text(reason, style: textTheme.bodyMedium),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      if (widget.progress case final progress?) ...[
        const SizedBox(height: AppSpace.s4),
        progress,
      ],
      const SizedBox(height: AppSpace.s4),
      _buttons(context),
    ];
  }

  /// The card for large text. It starts with the name and the main button, so
  /// both are in the first view of a small phone.
  List<Widget> _stacked(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final next = widget.next;
    return [
      Semantics(
        header: true,
        child: WholeWordText(
          next ?? widget.title,
          style: textTheme.titleLarge,
          maxHeight: MediaQuery.sizeOf(context).height * 0.17,
        ),
      ),
      const SizedBox(height: AppSpace.s3),
      _mainButton(widget.main),
      const SizedBox(height: AppSpace.s4),
      MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (next != null)
              WholeWordText(widget.title, style: textTheme.titleSmall),
            if (widget.intro case final intro?)
              WholeWordText(intro, style: textTheme.bodyMedium),
            if (widget.doneToday case final done?)
              WholeWordText('Done today: $done', style: textTheme.bodyMedium),
            if (widget.reason case final reason?)
              WholeWordText(reason, style: textTheme.bodyMedium),
          ],
        ),
      ),
      if (widget.progress case final progress?) ...[
        const SizedBox(height: AppSpace.s4),
        progress,
      ],
      if (widget.other case final other?) ...[
        const SizedBox(height: AppSpace.s4),
        _otherButton(other),
      ],
    ];
  }

  Widget _buttons(BuildContext context) {
    final main = _mainButton(widget.main);
    final other = widget.other;
    if (other == null) return main;
    final outlined = _otherButton(other);
    return LayoutBuilder(
      builder: (context, box) => _labelFits(context, box.maxWidth)
          ? Row(
              children: [
                Expanded(child: main),
                const SizedBox(width: AppSpace.s3),
                Expanded(child: outlined),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                main,
                const SizedBox(height: AppSpace.s3),
                outlined,
              ],
            ),
    );
  }

  Widget _otherButton(PracticeAction action) => ModernButton(
    text: action.label,
    semanticLabel: action.semanticLabel,
    isOutlined: true,
    padding: _buttonPadding,
    onPressed: action.onPressed,
  );

  static const EdgeInsets _buttonPadding = EdgeInsets.symmetric(
    horizontal: AppSpace.s2,
    vertical: 15,
  );

  /// Whether the label of the main button, which is the longer one, and its
  /// chevron fit on one line in half of [width]. Text size, Bold Text, and high
  /// contrast all change the answer.
  bool _labelFits(BuildContext context, double width) {
    final label = TextPainter.computeMaxIntrinsicWidth(
      text: TextSpan(
        text: widget.main.label,
        style: Theme.of(context).textTheme.labelLarge,
      ),
      textDirection: Directionality.of(context),
      textScaler: buttonTextScaler(context),
    );
    final chevron = AppSpace.s2 + scaledIconSize(context, 16);
    return label + chevron + _buttonPadding.horizontal <=
        (width - AppSpace.s3) / 2;
  }

  Widget _mainButton(PracticeAction action) => widget.isFilled
      ? ModernButton(
          text: action.label,
          semanticLabel: action.semanticLabel,
          trailingIcon: AppIcons.forward,
          padding: _buttonPadding,
          onPressed: action.onPressed,
        )
      : ModernButton.tinted(
          text: action.label,
          semanticLabel: action.semanticLabel,
          trailingIcon: AppIcons.forward,
          padding: _buttonPadding,
          onPressed: action.onPressed,
        );
}

class _Picture extends StatelessWidget {
  const _Picture({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: context.colors.surfaceVariant,
        borderRadius: BorderRadius.circular(AppRadius.control),
      ),
      child: SizedBox.square(
        dimension: PracticeCard._pictureSize,
        child: child,
      ),
    ),
  );
}
