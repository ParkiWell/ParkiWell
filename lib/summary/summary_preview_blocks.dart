/// Draws the parts of a health summary on a phone.
///
/// A table with a few numbers stays a table while its words fit. The other ones,
/// and all of them with large text, become a list with an entry for each row. It
/// reads in the same order as in the file.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/adaptive_layout.dart';
import 'summary_blocks.dart';
import 'summary_preview_charts.dart';

/// The lines of the preview. A year of records is long, so each of them is built
/// when it comes into view.
List<WidgetBuilder> previewLines(List<SummaryBlock> blocks) => [
  for (final block in blocks) ..._linesOf(block),
];

Iterable<WidgetBuilder> _linesOf(SummaryBlock block) sync* {
  switch (block) {
    case SummaryHeading():
      yield (_) => _Heading(block);
    case SummaryText(isAboutCells: true):
      break;
    case SummaryText(:final text, :final isNote):
      yield (context) {
        final textTheme = Theme.of(context).textTheme;
        return Padding(
          padding: const EdgeInsets.only(top: AppSpace.s2),
          child: WholeWordText(
            text,
            style: isNote
                ? textTheme.bodySmall?.copyWith(
                    color: context.colors.textSecondary,
                  )
                : textTheme.bodyMedium,
          ),
        );
      };
    case SummaryFacts(:final facts):
      for (final fact in facts) {
        yield (_) => _Pair(fact.label, fact.value, isWide: true);
      }
    case SummaryFigures(:final rows):
      for (final figure in rows.expand((row) => row)) {
        yield (_) => _Figure(figure);
      }
    case SummaryTable(:final title, :final rows):
      if (title != null) {
        yield (context) => Padding(
          padding: const EdgeInsets.only(top: AppSpace.s3),
          child: WholeWordText(
            title,
            style: Theme.of(context).textTheme.titleSmall,
          ),
        );
      }
      final layout = _TableLayout(block);
      yield (_) => _TableLine(layout, null);
      for (final row in rows) {
        yield (_) => _TableLine(layout, row);
      }
    case SummaryBars(:final series, :final rows):
      if (series.length > 1) {
        yield (_) => Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpace.s1),
          child: BarKey(block),
        );
      }
      for (final (index, _) in rows.indexed) {
        yield (_) => BarRow(block, index);
      }
    case SummaryPlots(:final plots):
      for (final plot in plots) {
        yield (_) => Padding(
          padding: const EdgeInsets.only(top: AppSpace.s3),
          child: PlotView(plot, block),
        );
      }
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.block);

  final SummaryHeading block;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final (style, top, bottom) = switch (block.level) {
      1 => (textTheme.headlineSmall, 0.0, AppSpace.s2),
      2 => (textTheme.titleLarge, AppSpace.section, AppSpace.s1),
      _ => (textTheme.titleMedium, AppSpace.s6, AppSpace.s1),
    };
    return Padding(
      padding: EdgeInsets.only(top: top, bottom: bottom),
      child: Semantics(
        header: true,
        child: WholeWordText(block.text, style: style),
      ),
    );
  }
}

/// A label with its value beside it.
class _Pair extends StatelessWidget {
  const _Pair(this.label, this.value, {this.isWide = false});

  final String label;
  final String value;

  /// Whether the values are much longer than the labels. With large text they
  /// then stand below them.
  final bool isWide;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final quiet = textTheme.bodyMedium?.copyWith(
      color: context.colors.textTertiary,
    );
    final strong = textTheme.bodyMedium?.copyWith(
      color: context.colors.textPrimary,
    );
    final large = usesLargeText(context);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.only(top: AppSpace.s1),
        child: switch (isWide) {
          true when large => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              WholeWordText(label, style: quiet),
              WholeWordText(value, style: strong),
            ],
          ),
          true => Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                // Large sizes can grow less than small ones, so the factor is
                // the one of text.
                width: MediaQuery.textScalerOf(context).scale(10) * 7.4,
                child: Text(label, style: quiet),
              ),
              const SizedBox(width: AppSpace.s3),
              Expanded(child: Text(value, style: strong)),
            ],
          ),
          false when large => WholeWordText('$label: $value', style: strong),
          false => AdaptiveRow(
            stackedGap: 0,
            crossAxisAlignment: CrossAxisAlignment.start,
            trailing: Text(value, style: strong),
            child: Text(label, style: quiet),
          ),
        },
      ),
    );
  }
}

/// One of the key figures.
class _Figure extends StatelessWidget {
  const _Figure(this.figure);

  final SummaryFact figure;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return MergeSemantics(
      child: _Ruled(
        child: AdaptiveRow(
          stackedGap: 0,
          trailing: WholeWordText(
            figure.value,
            style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          child: WholeWordText(
            figure.label,
            style: textTheme.bodyMedium?.copyWith(
              color: context.colors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

/// A line below [child], as between the rows of a table.
class _Ruled extends StatelessWidget {
  const _Ruled({required this.child, this.isStrong = false});

  final Widget child;
  final bool isStrong;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: AppSpace.s2),
    decoration: BoxDecoration(
      border: Border(
        bottom: BorderSide(
          color: isStrong ? context.colors.border : context.colors.divider,
        ),
      ),
    ),
    child: child,
  );
}

TextStyle? _titleStyle(BuildContext context) =>
    Theme.of(context).textTheme.bodySmall?.copyWith(
      color: context.colors.textSecondary,
      fontWeight: FontWeight.w600,
    );

TextStyle? _numberStyle(BuildContext context) =>
    Theme.of(context).textTheme.bodyMedium?.copyWith(
      color: context.colors.textPrimary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

final RegExp _amount = RegExp(r'(\d) (?=(?:mg|mcg|g|IU|ml)\b)');

/// [text] with each amount and its unit on one line.
String _kept(String text) =>
    text.replaceAllMapped(_amount, (match) => '${match[1]}\u00A0');

/// Decides how a table looks at a width, once for all of its rows.
class _TableLayout {
  _TableLayout(this.table);

  final SummaryTable table;

  /// The columns that stand in a table. The ones with a shared title have a line
  /// of their own instead, because a phone has no room for them.
  late final List<int> columns = [
    for (final (index, column) in table.columns.indexed)
      if (column.group == null) index,
  ];

  /// Whether every column after the first one is a number.
  late final bool _hasNumbersOnly = columns
      .skip(1)
      .every((index) => table.columns[index].isNumber);

  static const double _gap = AppSpace.s3;

  /// The first column gets at least this share of the width.
  static const double _smallestName = 0.32;

  (double, TextScaler, bool)? _measuredFor;
  List<double>? _widths;

  /// The widths of the columns after the first one, with their gaps. Null when
  /// the rows are shown as a list.
  List<double>? widthsFor(BuildContext context, double width) {
    if (!_hasNumbersOnly || columns.length < 2 || usesLargeText(context)) {
      return null;
    }
    final key = (
      width,
      MediaQuery.textScalerOf(context),
      MediaQuery.boldTextOf(context),
    );
    if (key != _measuredFor) {
      _measuredFor = key;
      _widths = _measure(context, width);
    }
    return _widths;
  }

  List<double>? _measure(BuildContext context, double width) {
    final numbers = [
      for (final index in columns.skip(1))
        _gap +
            math.max(
              _widestWord(context, [
                table.columns[index].title,
              ], _titleStyle(context)),
              _widestWord(context, [
                for (final row in table.rows) row.cells[index].text,
              ], _numberStyle(context)),
            ),
    ];
    final left = width - numbers.reduce((a, b) => a + b);
    final names = _widestWord(context, [
      table.columns.first.title,
      for (final row in table.rows) row.cells.first.text,
    ], _numberStyle(context));
    return left < width * _smallestName || left < names ? null : numbers;
  }

  /// The width of the longest word. Only the ones with the most letters are
  /// measured, because a table can have hundreds of rows.
  static double _widestWord(
    BuildContext context,
    Iterable<String> texts,
    TextStyle? style,
  ) {
    final words = {
      for (final text in texts)
        ...text.split(RegExp(r'\s+|(?<=\p{L}[-/])(?=\p{L})', unicode: true)),
    }.toList()..sort((a, b) => b.length.compareTo(a.length));
    var widest = 0.0;
    for (final word in words.take(8)) {
      final painter = TextPainter(
        text: TextSpan(
          text: word,
          style: DefaultTextStyle.of(context).style.merge(style),
        ),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      widest = math.max(widest, painter.width);
      painter.dispose();
    }
    return widest.ceilToDouble() + 1;
  }
}

/// One row of a table, or its column titles when [row] is null.
class _TableLine extends StatelessWidget {
  const _TableLine(this.layout, this.row);

  final _TableLayout layout;
  final SummaryRow? row;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final widths = layout.widthsFor(context, box.maxWidth);
      final row = this.row;
      if (row == null) {
        return widths == null
            ? const SizedBox.shrink()
            // Each row says its titles for a screen reader.
            : ExcludeSemantics(
                child: _Ruled(isStrong: true, child: _cells(context, widths)),
              );
      }
      if (widths == null) return _Entry(layout.table, row);
      return Semantics(
        label: [
          row.cells.first.full,
          for (final index in layout.columns.skip(1))
            '${layout.table.columns[index].label}: ${row.cells[index].full}',
          ?row.counts,
        ].join('. '),
        excludeSemantics: true,
        child: _Ruled(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _cells(context, widths),
              if (row.counts case final counts?)
                Text(counts, style: Theme.of(context).textTheme.bodyMedium),
            ],
          ),
        ),
      );
    },
  );

  Widget _cells(BuildContext context, List<double> widths) {
    final row = this.row;
    final style = row == null ? _titleStyle(context) : _numberStyle(context);
    String textOf(int index) => row == null
        ? layout.table.columns[index].title
        : _kept(row.cells[index].text);
    return Row(
      crossAxisAlignment: row == null
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            textOf(layout.columns.first),
            style: row == null
                ? style
                : style?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        for (final (position, index) in layout.columns.skip(1).indexed)
          Container(
            width: widths[position],
            padding: const EdgeInsets.only(left: _TableLayout._gap),
            child: Text(
              textOf(index),
              textAlign: TextAlign.end,
              style: row != null && row.cells[index].isSoft
                  ? style?.copyWith(color: context.colors.textTertiary)
                  : style,
            ),
          ),
      ],
    );
  }
}

/// One row of a table as an entry of a list. The place of each column decides
/// where its cell stands.
class _Entry extends StatelessWidget {
  const _Entry(this.table, this.row);

  final SummaryTable table;
  final SummaryRow row;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final strong = textTheme.bodyMedium?.copyWith(
      color: context.colors.textPrimary,
    );
    var title = '';
    String? value;
    // The day and the time come before the title and share a line.
    final moment = <String>[];
    final details = <String>[];
    final pairs = <Widget>[];
    String? group;
    for (final (index, cell) in row.cells.indexed) {
      final column = table.columns[index];
      if (cell.text.isEmpty) continue;
      switch (column.place) {
        case SummaryPlace.title:
          title = _kept(cell.full);
        case SummaryPlace.value:
          value = cell.full;
        case SummaryPlace.detail:
          (title.isEmpty && index < 2 ? moment : details).add(_kept(cell.full));
        // The line with the counts says the same in fewer words.
        case SummaryPlace.labeled
            when row.counts != null && column.group != null:
          break;
        case SummaryPlace.labeled:
          if (column.group case final name? when name != group) {
            group = name;
            pairs.add(
              Padding(
                padding: const EdgeInsets.only(top: AppSpace.s2),
                child: WholeWordText(name, style: _titleStyle(context)),
              ),
            );
          }
          pairs.add(_Pair(column.title, cell.full));
      }
    }
    final name = WholeWordText(title, style: textTheme.titleSmall);
    return MergeSemantics(
      child: _Ruled(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (value != null)
              AdaptiveRow(
                stackedGap: 0,
                trailing: WholeWordText(value, style: strong),
                child: name,
              )
            else if (title.isNotEmpty)
              name,
            if (moment.isNotEmpty)
              WholeWordText(
                moment.join(', '),
                style: textTheme.bodySmall?.copyWith(
                  color: context.colors.textSecondary,
                ),
              ),
            for (final detail in details) WholeWordText(detail, style: strong),
            ...pairs,
            if (row.counts case final counts?)
              WholeWordText(counts, style: strong),
          ],
        ),
      ),
    );
  }
}
