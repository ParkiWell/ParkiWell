/// The parts of a health summary: headings, sentences, tables, and charts.
///
/// They hold words and numbers and no layout. The PDF draws them for paper and
/// the preview draws them for a phone, so both say the same. They are plain
/// data, because the PDF is made in another isolate.
library;

import 'dart:math' show max;

sealed class SummaryBlock {
  const SummaryBlock();
}

class SummaryHeading extends SummaryBlock {
  const SummaryHeading(this.text, {this.level = 2});
  final String text;

  /// 1 to 3.
  final int level;
}

class SummaryText extends SummaryBlock {
  const SummaryText(this.text, {this.isAboutCells = false}) : isNote = false;

  /// A qualification of the table or the chart beside it. It stays on the page of
  /// what it explains.
  const SummaryText.note(this.text) : isNote = true, isAboutCells = false;

  final String text;
  final bool isNote;

  /// Whether it explains the cells of a table. A phone shows the table as a list
  /// without empty cells, so it leaves this out.
  final bool isAboutCells;
}

/// Facts about the summary itself, such as its period.
class SummaryFacts extends SummaryBlock {
  const SummaryFacts(this.facts);
  final List<SummaryFact> facts;
}

/// The key figures. Each inner list is one row, with at most [perRow] of them.
class SummaryFigures extends SummaryBlock {
  const SummaryFigures(this.rows);
  static const int perRow = 3;
  final List<List<SummaryFact>> rows;
}

typedef SummaryFact = ({String label, String value});

// Tables

/// A table whose first column names the row.
class SummaryTable extends SummaryBlock {
  const SummaryTable({
    required this.columns,
    required this.rows,
    this.title,
    this.isDense = false,
  });

  /// What the whole table is about, when one heading has several tables.
  final String? title;
  final List<SummaryColumn> columns;
  final List<SummaryRow> rows;

  /// Whether it has many columns with short values.
  final bool isDense;
}

/// The place of a column where the table becomes a list, with an entry for each
/// row.
enum SummaryPlace {
  /// The main words of the entry.
  title,

  /// Beside the title.
  value,

  /// Below the title. It is clear without a label, such as a date.
  detail,

  /// After its label.
  labeled,
}

class SummaryColumn {
  /// A column that takes [share] of the room that is left.
  const SummaryColumn(
    this.title, {
    this.share = 1,
    this.isNumber = false,
    this.group,
    this.place = SummaryPlace.labeled,
  }) : width = null;

  /// A column that is [width] points wide on paper.
  const SummaryColumn.fixed(
    this.title,
    double this.width, {
    this.isNumber = false,
    this.group,
    this.place = SummaryPlace.labeled,
  }) : share = null;

  final String title;

  /// A title that this column shares with the ones beside it.
  final String? group;
  final double? share;
  final double? width;
  final bool isNumber;
  final SummaryPlace place;

  /// The full title, for a place that shows the column on its own.
  String get label => group == null ? title : '$group, $title';
}

class SummaryRow {
  const SummaryRow(this.cells, {this.isJoined = false, this.counts});
  final List<SummaryCell> cells;

  /// Whether the next row belongs to the same moment.
  final bool isJoined;

  /// What the columns with a shared title say together, such as "2 mild, 1
  /// severe". A phone has no room for a column for each of them.
  final String? counts;
}

class SummaryCell {
  const SummaryCell(
    this.text, {
    this.isStrong = false,
    this.isSoft = false,
    String? full,
  }) : full = full ?? text;
  final String text;

  /// The same in more words, for a place with room for them.
  final String full;
  final bool isStrong;
  final bool isSoft;
}

// Charts

/// How the parts of a bar differ. They stay apart without color.
enum SummaryFill { solid, striped, empty }

/// Amounts as horizontal bars, with the numbers beside them. It is a table for a
/// screen reader.
class SummaryBars extends SummaryBlock {
  const SummaryBars({
    required this.rowTitle,
    required this.series,
    required this.rows,
  });

  /// What a row stands for, such as "Week".
  final String rowTitle;
  final List<({String label, SummaryFill fill})> series;
  final List<({String label, List<int> values})> rows;

  /// The longest bar.
  int get most => rows.fold(1, (most, row) {
    final total = row.values.fold(0, (sum, value) => sum + value);
    return total > most ? total : most;
  });
}

/// Marks on a level for each day, in one plot for each symptom or exercise.
class SummaryPlots extends SummaryBlock {
  const SummaryPlots(this.plots, {required this.days, required this.dates});
  final List<SummaryPlot> plots;

  /// How many days the plots are wide.
  final int days;

  /// The days with a label under the plot, counted from 0.
  final List<({int day, String label})> dates;

  /// Where the labels of [dates] stand below a plot from [left] to [right]. Where
  /// they would touch, only every second one is shown, or every third.
  List<({double center, double start, String label})> placeDates({
    required double left,
    required double right,
    required double Function(String label) widthOf,
    required double gap,
  }) {
    for (var stride = 1; ; stride++) {
      final placed = <({double center, double start, String label})>[];
      var free = double.negativeInfinity;
      var fits = true;
      for (var i = 0; i < dates.length; i += stride) {
        final (:day, :label) = dates[i];
        final center = left + (right - left) * (day + 0.5) / days;
        final width = widthOf(label);
        final start = (center - width / 2).clamp(
          left,
          max(left, right - width),
        );
        fits = fits && start >= free;
        free = start + width + gap;
        placed.add((center: center, start: start.toDouble(), label: label));
      }
      if (fits || placed.length == 1) return placed;
    }
  }

  /// Whether the plots have the same labels at the left, as symptoms do.
  bool get haveSameLevels =>
      plots.every((plot) => plot.levels.join() == plots.first.levels.join());
}

class SummaryPlot {
  const SummaryPlot({
    required this.title,
    required this.levels,
    required this.marks,
    required this.description,
  });

  final String title;

  /// The labels at the left, from the lowest to the highest.
  final List<String> levels;
  final List<SummaryMark> marks;

  /// The plot in words, for a screen reader.
  final String description;
}

/// One entry. Its [level] is 0 at the lowest label of the plot and 1 at the
/// highest. [index] tells the marks of one [day] and level apart, of which there
/// are [count].
typedef SummaryMark = ({int day, double level, int index, int count});
