import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../theme/app_theme.dart';
import 'app_page.dart' show scaledIconSize;

/// True when text is large enough that content placed side by side no longer
/// fits, from about 1.4 times the default.
///
/// Screens that use it change their layout: a row becomes a column, a grid
/// becomes a list, and an action moves below the text it belongs to.
bool usesLargeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(10) >= 14;

/// The largest scale, up to [scaler], at which every word of [texts] fits a
/// line [width] wide. A word that is wider than its line breaks in the middle,
/// and "medication" on one line with "s" on the next is hard to read.
///
/// The parts of a compound such as "Carbidopa-Levodopa" or "Carbidopa/levodopa"
/// are words. The hyphen or slash stays at the end of the first part.
TextScaler wholeWordScaler(
  BuildContext context, {
  required Iterable<String> texts,
  required TextStyle? style,
  required double width,
  TextScaler? scaler,
}) {
  final wanted = scaler ?? MediaQuery.textScalerOf(context);
  var merged = DefaultTextStyle.of(context).style.merge(style);
  // A Text draws this way when no AccessibilityScope handles Bold Text.
  if (MediaQuery.boldTextOf(context)) {
    merged = merged.copyWith(fontWeight: FontWeight.bold);
  }
  // Each word on a line of its own, so the widest line is the widest word.
  final lines = [for (final text in texts) text.replaceAll(_wordEnd, '\n')];
  double widestWord(TextScaler scaler) {
    var widest = 0.0;
    for (final line in lines) {
      final painter = TextPainter(
        text: TextSpan(text: line, style: merged),
        textDirection: Directionality.of(context),
        textScaler: scaler,
      )..layout();
      widest = math.max(widest, painter.width);
      painter.dispose();
    }
    return widest;
  }

  if (width <= 0) return wanted;
  final size = merged.fontSize ?? 14;
  var fitting = wanted;
  // The space between letters does not shrink with them, so a long word can need
  // a second step.
  for (var step = 0; step < 4; step++) {
    final widest = widestWord(fitting);
    if (widest <= width) break;
    // One percent of slack covers the rounding of glyph widths.
    fitting = TextScaler.linear(
      fitting.scale(size) / size * (width / widest) * 0.99,
    );
  }
  return fitting;
}

/// The places where a line may end: white space, a soft break, and after a hyphen
/// or a slash between letters. A line never ends at a no-break space, so the
/// words on both sides of one count as a single word.
final RegExp _wordEnd = RegExp(
  r'(?:[^\S\u00A0\u202F]|\u200B)+|(?<=\p{L}[-/])(?=\p{L})',
  unicode: true,
);

/// A title that wraps between words. It grows with the text size of the phone
/// and stops where its longest word fills the line.
class WholeWordText extends StatelessWidget {
  const WholeWordText(
    this.text, {
    super.key,
    this.style,
    this.maxHeight,
    this.semanticsLabel,
  });

  final String text;
  final TextStyle? style;

  /// Read in place of [text].
  final String? semanticsLabel;

  /// With large text, the title also stops growing at this height, so that the
  /// button under it stays in the first view. It keeps at least 1.6 times its
  /// ordinary size and is then taller if it has to be.
  final double? maxHeight;

  static const double _smallestGrowth = 1.6;

  @override
  Widget build(BuildContext context) {
    // Words are far narrower than the screen at ordinary sizes.
    if (!usesLargeText(context)) {
      return Text(text, style: style, semanticsLabel: semanticsLabel);
    }
    return LayoutBuilder(
      builder: (context, box) {
        final scaler = wholeWordScaler(
          context,
          texts: [text],
          style: style,
          width: box.maxWidth,
        );
        return Text(
          text,
          style: style,
          semanticsLabel: semanticsLabel,
          textScaler: maxHeight == null
              ? scaler
              : _within(context, scaler, box.maxWidth, maxHeight!),
        );
      },
    );
  }

  TextScaler _within(
    BuildContext context,
    TextScaler scaler,
    double width,
    double height,
  ) {
    final merged = DefaultTextStyle.of(context).style.merge(style);
    final size = merged.fontSize ?? 14;
    var growth = scaler.scale(size) / size;
    final painter = TextPainter(
      text: TextSpan(text: text, style: merged),
      textDirection: Directionality.of(context),
      textScaler: TextScaler.linear(growth),
    )..layout(maxWidth: width);
    while (painter.height > height && growth > _smallestGrowth) {
      growth = math.max(_smallestGrowth, growth - 0.1);
      painter
        ..textScaler = TextScaler.linear(growth)
        ..layout(maxWidth: width);
    }
    painter.dispose();
    return TextScaler.linear(growth);
  }
}

/// A main text with a value or an action beside it.
///
/// The two stack when text is large, and also when the row is too narrow for
/// them: when the longest word of [child] would break, or when [trailing]
/// leaves it less than half of the width. A long medication name on a
/// small phone therefore keeps whole words at every text size.
class AdaptiveRow extends StatelessWidget {
  const AdaptiveRow({
    super.key,
    required this.child,
    required this.trailing,
    this.gap = AppSpace.s3,
    this.stackedGap = AppSpace.s2,
    this.crossAxisAlignment = CrossAxisAlignment.center,
    this.stretchTrailing = false,
  });

  final Widget child;
  final Widget trailing;
  final double gap;
  final double stackedGap;

  /// Vertical place of the two when they are side by side: start, center, or
  /// end.
  final CrossAxisAlignment crossAxisAlignment;

  /// Gives [trailing] the full width when stacked, as a button wants.
  final bool stretchTrailing;

  @override
  Widget build(BuildContext context) =>
      _AdaptiveRowLayout(row: this, children: [child, trailing]);
}

class _AdaptiveRowLayout extends MultiChildRenderObjectWidget {
  final AdaptiveRow row;

  const _AdaptiveRowLayout({required this.row, required super.children});

  @override
  RenderObject createRenderObject(BuildContext context) {
    final render = _RenderAdaptiveRow();
    updateRenderObject(context, render);
    return render;
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderAdaptiveRow renderObject,
  ) => renderObject.configure(
    gap: row.gap,
    stackedGap: row.stackedGap,
    alignment: row.crossAxisAlignment,
    stretchTrailing: row.stretchTrailing,
    alwaysStacks: usesLargeText(context),
  );
}

class _AdaptiveRowParentData extends ContainerBoxParentData<RenderBox> {}

typedef _AdaptiveRowPlan = ({Size size, Offset child, Offset trailing});

class _RenderAdaptiveRow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _AdaptiveRowParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _AdaptiveRowParentData> {
  /// Smallest share of the width that the main text keeps in a row.
  static const double _smallestShare = 0.5;

  double _gap = 0;
  double _stackedGap = 0;
  CrossAxisAlignment _alignment = CrossAxisAlignment.center;
  bool _stretchTrailing = false;
  bool _alwaysStacks = false;

  void configure({
    required double gap,
    required double stackedGap,
    required CrossAxisAlignment alignment,
    required bool stretchTrailing,
    required bool alwaysStacks,
  }) {
    if (gap == _gap &&
        stackedGap == _stackedGap &&
        alignment == _alignment &&
        stretchTrailing == _stretchTrailing &&
        alwaysStacks == _alwaysStacks) {
      return;
    }
    _gap = gap;
    _stackedGap = stackedGap;
    _alignment = alignment;
    _stretchTrailing = stretchTrailing;
    _alwaysStacks = alwaysStacks;
    markNeedsLayout();
  }

  RenderBox get _main => firstChild!;
  RenderBox get _trailing => lastChild!;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _AdaptiveRowParentData) {
      child.parentData = _AdaptiveRowParentData();
    }
  }

  bool _stacks(double width, double trailingWidth) {
    if (_alwaysStacks) return true;
    final rest = width - _gap - trailingWidth;
    return rest < width * _smallestShare ||
        rest < _main.getMinIntrinsicWidth(double.infinity);
  }

  _AdaptiveRowPlan _plan(
    BoxConstraints constraints,
    Size Function(RenderBox child, BoxConstraints constraints) measure,
  ) {
    final width = constraints.maxWidth;
    final loose = BoxConstraints(maxWidth: width);
    // A large text size decides the layout without a measurement, so each part
    // is laid out once.
    final beside = _alwaysStacks ? null : measure(_trailing, loose);
    if (beside == null || _stacks(width, beside.width)) {
      final main = measure(_main, loose);
      final below = _stretchTrailing && width.isFinite
          ? measure(_trailing, BoxConstraints.tightFor(width: width))
          : beside ?? measure(_trailing, loose);
      return (
        size: constraints.constrain(
          Size(
            width.isFinite ? width : math.max(main.width, below.width),
            main.height + _stackedGap + below.height,
          ),
        ),
        child: Offset.zero,
        trailing: Offset(0, main.height + _stackedGap),
      );
    }
    final main = measure(
      _main,
      width.isFinite
          ? BoxConstraints.tightFor(width: width - _gap - beside.width)
          : const BoxConstraints(),
    );
    final height = math.max(main.height, beside.height);
    double top(double own) => switch (_alignment) {
      CrossAxisAlignment.start => 0,
      CrossAxisAlignment.end => height - own,
      _ => (height - own) / 2,
    };
    return (
      size: constraints.constrain(
        Size(main.width + _gap + beside.width, height),
      ),
      child: Offset(0, top(main.height)),
      trailing: Offset(main.width + _gap, top(beside.height)),
    );
  }

  @override
  void performLayout() {
    final plan = _plan(constraints, (child, constraints) {
      child.layout(constraints, parentUsesSize: true);
      return child.size;
    });
    size = plan.size;
    (_main.parentData! as _AdaptiveRowParentData).offset = plan.child;
    (_trailing.parentData! as _AdaptiveRowParentData).offset = plan.trailing;
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => _plan(
    constraints,
    (child, constraints) => child.getDryLayout(constraints),
  ).size;

  @override
  double computeMinIntrinsicWidth(double height) => math.max(
    _main.getMinIntrinsicWidth(height),
    _trailing.getMinIntrinsicWidth(height),
  );

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _main.getMaxIntrinsicWidth(height) +
      _gap +
      _trailing.getMaxIntrinsicWidth(height);

  @override
  double computeMinIntrinsicHeight(double width) =>
      computeMaxIntrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) {
    final beside = _trailing.getMaxIntrinsicWidth(double.infinity);
    if (_stacks(width, beside)) {
      return _main.getMaxIntrinsicHeight(width) +
          _stackedGap +
          _trailing.getMaxIntrinsicHeight(width);
    }
    return math.max(
      _main.getMaxIntrinsicHeight(math.max(0, width - _gap - beside)),
      _trailing.getMaxIntrinsicHeight(beside),
    );
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      defaultComputeDistanceToFirstActualBaseline(baseline);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}

/// One short fact, such as "Seated", and the picture that stands for it.
typedef Fact = (IconData? icon, String text);

/// Short facts about one thing, such as "Seated" and "3 to 5 repetitions".
///
/// Each fact has an icon of its own, which sets it apart from the next one, and
/// wraps as a whole. Without icons, each fact takes a line of its own.
class FactsLine extends StatelessWidget {
  const FactsLine(this.facts, {super.key, this.style, this.color});

  /// Facts that need no picture, one below the other.
  FactsLine.lines(Iterable<String> lines, {super.key, this.style, this.color})
    : facts = [for (final line in lines) (null, line)];

  final List<Fact> facts;
  final TextStyle? style;

  /// The color of the icons. They only support the words.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final style = (this.style ?? Theme.of(context).textTheme.bodyMedium)!;
    // The icon is as tall as the first line, so it stands on its middle.
    final line =
        MediaQuery.textScalerOf(context).scale(style.fontSize ?? 16) *
        (style.height ?? 1.4);
    final children = [
      for (final (icon, text) in facts)
        if (icon == null)
          WholeWordText(text, style: style)
        else
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: line,
                child: Icon(
                  icon,
                  size: scaledIconSize(context, 20),
                  color: color ?? context.colors.textTertiary,
                ),
              ),
              const SizedBox(width: 6),
              Flexible(child: WholeWordText(text, style: style)),
            ],
          ),
    ];
    if (facts.every((fact) => fact.$1 == null)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: children,
      );
    }
    return Wrap(
      spacing: AppSpace.s4,
      runSpacing: AppSpace.s1,
      children: children,
    );
  }
}

/// Credit for a video or a picture. It stays small next to the content it
/// belongs to, and it wraps in full.
class SourceCredit extends StatelessWidget {
  const SourceCredit(this.source, {super.key, this.color});

  /// The name of the source, without a "Source:" prefix.
  final String source;
  final Color? color;

  @override
  Widget build(BuildContext context) => Text(
    'Source: $source',
    style: Theme.of(context).textTheme.bodySmall?.copyWith(
      color: color ?? context.colors.textTertiary,
    ),
  );
}
