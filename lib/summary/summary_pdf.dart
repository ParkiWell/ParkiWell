/// Draws a health summary as a PDF with text that can be selected and a
/// structure that a screen reader can follow.
library;

import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'foreign_text.dart';
import 'health_summary.dart';
import 'pdf_charts.dart';
import 'pdf_flow.dart';
import 'pdf_picture.dart';
import 'pdf_style.dart';
import 'pdf_tags.dart';
import 'pdf_text.dart';
import 'pdf_writer.dart';
import 'summary_document.dart';

/// The fonts of the document. They come from the app, because an isolate cannot
/// read assets.
typedef SummaryFonts = ({ByteData regular, ByteData semiBold, ByteData bold});

/// The finished file and how many pages it has.
typedef SummaryPdf = ({Uint8List bytes, int pages});

const double _margin = 48;
const double _topMargin = 42;
const double _bottomMargin = 30;
const double _footerHeight = 29;

/// Room for the page number.
const double _pageNumberWidth = 80;

/// Room for the labels of the facts at the start.
const double _factLabelWidth = 64;

/// Room between two plots beside each other.
const double _plotGap = 20;

/// Stands for a character that neither the font nor a picture has.
const int _unknownSign = 0xA4;

/// The countries that print on Letter, after the Unicode locale data. The others
/// use A4.
const Set<String> _letterCountries = {
  'BZ', 'CA', 'CL', 'CO', 'CR', 'GT', 'MX', //
  'NI', 'PA', 'PH', 'PR', 'SV', 'US', 'VE',
};

/// The paper of the region with this [countryCode]. ParkiWell is offered in the
/// United States, so a device without a region gets its paper.
PdfPageFormat paperOf(String? countryCode) =>
    countryCode == null || _letterCountries.contains(countryCode.toUpperCase())
    ? PdfPageFormat.letter
    : PdfPageFormat.a4;

double _widthOn(PdfPageFormat paper) => paper.width - 2 * _margin;

/// How many dose times fit beside a date, each with room for "Not recorded".
double doseColumnsOn(PdfPageFormat paper) =>
    (_widthOn(paper) - doseDateWidth) / 61;

/// A document that is ready to be drawn. All of it can go to another isolate.
class SummaryDrawing {
  const SummaryDrawing({
    required this.period,
    required this.name,
    required this.blocks,
    required this.paper,
    required this.fonts,
    this.pictures = const {},
  });

  /// The period in words, for the title of the file and for each page.
  final String period;

  /// The person's name, when they chose to include it.
  final String? name;
  final List<SummaryBlock> blocks;
  final PdfPageFormat paper;
  final SummaryFonts fonts;

  /// See [foreignTexts].
  final Map<ForeignKey, ForeignPicture> pictures;
}

/// Makes the file of [summary]. It runs beside the interface, and it throws a
/// [TimeoutException] after [limit].
Future<SummaryPdf> createSummaryPdf(
  HealthSummary summary, {
  required List<SummaryBlock> blocks,
  required PdfPageFormat paper,
  required SummaryFonts fonts,
  List<String> fallbackFonts = const [],
  Duration limit = const Duration(seconds: 30),
}) async {
  final drawing = SummaryDrawing(
    period: summary.period.label,
    name: summary.name,
    blocks: blocks,
    paper: paper,
    fonts: fonts,
  );
  final pictures = await drawForeignTexts(
    foreignTexts(drawing),
    fallback: fallbackFonts,
  );
  return _draw(
    SummaryDrawing(
      period: drawing.period,
      name: drawing.name,
      blocks: blocks,
      paper: paper,
      fonts: fonts,
      pictures: pictures,
    ),
    limit,
  );
}

// A function of its own, so that the isolate gets the drawing and nothing else
// of its caller.
Future<SummaryPdf> _draw(SummaryDrawing drawing, Duration limit) =>
    runWithLimit(() => buildSummaryPdf(drawing), limit);

/// Runs [work] in an isolate of its own, and ends it when it takes longer than
/// [limit].
Future<R> runWithLimit<R>(Future<R> Function() work, Duration limit) async {
  final port = ReceivePort();
  Isolate? isolate;
  try {
    isolate = await Isolate.spawn(
      _answer<R>,
      (work, port.sendPort),
      onError: port.sendPort,
      onExit: port.sendPort,
    );
    return switch (await port.first.timeout(limit)) {
      (final R result,) => result,
      [final Object error, final Object? trace] => throw RemoteError(
        '$error',
        '$trace',
      ),
      _ => throw StateError('The work ended without a result'),
    };
  } finally {
    port.close();
    isolate?.kill(priority: Isolate.immediate);
  }
}

Future<void> _answer<R>((Future<R> Function(), SendPort) task) async {
  final result = await task.$1();
  Isolate.exit(task.$2, (result,));
}

/// The texts of [drawing] that its font cannot show. The interface draws them
/// before [buildSummaryPdf] runs.
Set<ForeignKey> foreignTexts(SummaryDrawing drawing) {
  final known = TtfParser(drawing.fonts.regular).charToGlyphIndexMap;
  return {
    for (final key in _personalTexts(drawing))
      if (key.text.runes.any(
        (rune) => rune != 0x0A && !known.containsKey(rune),
      ))
        key,
  };
}

/// Every text that can hold words of the person, as it is drawn.
Iterable<ForeignKey> _personalTexts(SummaryDrawing drawing) sync* {
  final width = _widthOn(drawing.paper);
  if (drawing.name case final name?) yield _footerKey(name);
  for (final block in drawing.blocks) {
    switch (block) {
      case SummaryHeading() || SummaryFigures() || SummaryBars():
        break;
      case SummaryText():
        yield _textKey(block, width);
      case SummaryFacts(:final facts):
        for (final fact in facts) {
          yield _factKey(fact, width);
        }
      case SummaryPlots(:final plots):
        for (final plot in plots) {
          yield _titleKey(plot.title, _plotWidth(block, width));
        }
      case SummaryTable(:final title):
        if (title != null) yield _titleKey(title, width);
        final layout = _TableLayout(block, width);
        for (final (index, column) in block.columns.indexed) {
          if (column.group case final group? when layout.startsGroup(index)) {
            yield layout.groupKey(index, group);
          }
        }
        for (final row in block.rows) {
          for (final (index, cell) in row.cells.indexed) {
            yield layout.cellKey(index, cell);
          }
        }
    }
  }
}

ForeignKey _key(
  String text, {
  required double width,
  required double size,
  bool isStrong = false,
  PdfColor color = ink,
}) => (
  text: text,
  width: width,
  size: size,
  isStrong: isStrong,
  color: color.toInt(),
);

ForeignKey _textKey(SummaryText block, double width) => _key(
  block.text,
  width: width,
  size: block.isNote ? noteSize : bodySize,
  color: block.isNote ? softInk : ink,
);

ForeignKey _factKey(SummaryFact fact, double width) =>
    _key(fact.value, width: width - _factLabelWidth, size: bodySize);

/// The name of a symptom or an exercise above its plot or its table.
ForeignKey _titleKey(String title, double width) =>
    _key(title, width: width, size: tableSize, isStrong: true);

/// The plots of a month stand beside each other. The days of a longer period need
/// the whole width.
int _plotsBeside(SummaryPlots block) =>
    block.days <= 45 ? block.plots.length : 1;

/// Room for the labels at the left of a plot.
double _levelWidth(SummaryPlots block) =>
    8 +
    5 *
        block.plots
            .expand((plot) => plot.levels)
            .fold(0, (most, label) => math.max(most, label.length))
            .toDouble();

double _plotWidth(SummaryPlots block, double width) {
  final beside = _plotsBeside(block);
  final labels = _levelWidth(block) * (block.haveSameLevels ? 1 : beside);
  return (width - labels - (beside - 1) * _plotGap) / beside;
}

/// The name at the foot of each page. A long one is cut, because the line also
/// holds the period and the page number.
ForeignKey _footerKey(String name) => _key(
  name.runes.length <= 28
      ? name
      : '${String.fromCharCodes(name.runes.take(26)).trim()}...',
  width: 150,
  size: footerSize,
  isStrong: true,
  color: softInk,
);

/// The widths of the columns of a table on a page.
class _TableLayout {
  _TableLayout(this.table, double width) {
    final columns = table.columns;
    final fixed = columns.fold(0.0, (sum, item) => sum + (item.width ?? 0));
    final shares = columns.fold(0.0, (sum, item) => sum + (item.share ?? 0));
    widths = [
      for (final column in columns)
        column.width ?? (width - fixed) * (column.share ?? 0) / shares,
    ];
  }

  final SummaryTable table;
  late final List<double> widths;

  double get size => table.isDense ? denseSize : tableSize;
  bool get hasGroups => table.columns.any((column) => column.group != null);

  bool startsGroup(int column) {
    final group = table.columns[column].group;
    return group != null &&
        (column == 0 || table.columns[column - 1].group != group);
  }

  /// How many columns share the group title of [column].
  int groupSpan(int column) => table.columns
      .skip(column)
      .takeWhile((other) => other.group == table.columns[column].group)
      .length;

  double groupWidth(int column) =>
      widths.skip(column).take(groupSpan(column)).fold(0, (a, b) => a + b);

  /// The room at the left and the right of the text in [column].
  (double, double) padding(int column) {
    final base = table.isDense ? 5.0 : 6.0;
    // A column of words keeps away from the numbers before it.
    final afterNumber =
        column > 0 &&
        table.columns[column - 1].isNumber &&
        !table.columns[column].isNumber;
    return (afterNumber ? base + 12 : base, table.isDense ? 3.0 : 6.0);
  }

  /// The places of the lines between two groups, from the left edge.
  late final List<double> groupLines = [
    for (final (index, _) in widths.indexed)
      if (startsGroup(index)) widths.take(index).fold(0, (a, b) => a + b),
  ];

  double _room(int column, double width) {
    final (left, right) = padding(column);
    return width - left - right;
  }

  ForeignKey cellKey(int column, SummaryCell cell) => _key(
    cell.text,
    width: _room(column, widths[column]),
    size: size,
    isStrong: cell.isStrong,
    color: cell.isSoft ? quietInk : ink,
  );

  ForeignKey groupKey(int column, String group) => _key(
    group,
    width: _room(column, groupWidth(column)),
    size: size,
    isStrong: true,
  );
}

/// Draws the file. It is fast enough only beside the interface, so call
/// [createSummaryPdf] in the app.
///
/// A short document moves its rows a little closer when that saves a page. It
/// moves them closer still when the last page would hold only a few lines, which
/// are easy to lose.
Future<SummaryPdf> buildSummaryPdf(SummaryDrawing drawing) async {
  var best = _Page(drawing);
  var document = best.build();
  for (final spacing in const [0.86, 0.72]) {
    if (best.pages == 1 || best.pages > _mostPagesToTighten) break;
    if (spacing < 0.8 && best.lastPageFill > 0.2) break;
    final closer = _Page(drawing, spacing: spacing);
    final tightened = closer.build();
    if (closer.pages < best.pages) (best, document) = (closer, tightened);
  }
  return (bytes: writePdf(document), pages: best.pages);
}

/// A longer document takes longer to build, and one page less hardly shows.
const int _mostPagesToTighten = 24;

class _Page {
  _Page(this.drawing, {this.spacing = 1})
    : regular = NamedFont(drawing.fonts.regular, 'NunitoSans-Regular'),
      semiBold = NamedFont(drawing.fonts.semiBold, 'NunitoSans-SemiBold'),
      bold = NamedFont(drawing.fonts.bold, 'NunitoSans-Bold'),
      _known = TtfParser(drawing.fonts.regular).charToGlyphIndexMap;

  final SummaryDrawing drawing;

  /// How much of the usual space there is between lines, rows, and parts.
  final double spacing;
  final pw.Font regular;
  final pw.Font semiBold;
  final pw.Font bold;
  final Map<int, int> _known;
  final PdfTags tags = PdfTags();

  /// The pictures belong to one document, and [build] makes it.
  final Map<ForeignPicture, StoredPicture> _images = Map.identity();
  int _headings = 0;
  int pages = 0;
  double lastPageFill = 0;

  double get _width => _widthOn(drawing.paper);

  PdfDocument build() {
    final document = pw.Document(
      title: 'Health summary, ${drawing.period}',
      creator: 'ParkiWell',
      producer: 'ParkiWell',
      theme: pw.ThemeData.withFont(base: regular, bold: bold),
      deflate: deflated,
    );
    final parts = [
      pw.MultiPage(
        pageFormat: drawing.paper,
        margin: const pw.EdgeInsets.fromLTRB(
          _margin,
          _topMargin,
          _margin,
          _bottomMargin,
        ),
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        footer: _footer,
        build: _body,
      ),
      tags.writer(language: 'en-US'),
    ];
    parts.forEach(document.addPage);
    for (final part in parts) {
      part.postProcess(document);
    }
    pages = document.document.pdfPageList.pages.length;
    return document.document;
  }

  pw.Widget _footer(pw.Context context) => Artifact(
    child: pw.Container(
      height: _footerHeight,
      alignment: pw.Alignment.bottomLeft,
      child: pw.Container(
        padding: const pw.EdgeInsets.only(top: 6),
        decoration: const pw.BoxDecoration(
          border: pw.Border(top: pw.BorderSide(color: rule, width: 0.6)),
        ),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            if (drawing.name case final name?) ...[
              _text(_footerKey(name)),
              pw.SizedBox(width: 14),
            ],
            pw.Expanded(
              child: _text(
                _key(
                  'ParkiWell health summary, ${drawing.period}',
                  width: _width,
                  size: footerSize,
                  color: softInk,
                ),
              ),
            ),
            pw.SizedBox(
              width: _pageNumberWidth,
              child: _text(
                _key(
                  'Page ${context.pageNumber} of ${context.pagesCount}',
                  width: _pageNumberWidth,
                  size: footerSize,
                  color: softInk,
                ),
                isAtEnd: true,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  // Pages

  List<pw.Widget> _body(pw.Context context) {
    final flow = PdfFlow(
      context,
      width: _width,
      height: drawing.paper.height - _topMargin - _bottomMargin - _footerHeight,
    );
    final blocks = drawing.blocks;
    var next = 0;
    while (next < blocks.length) {
      // The notes that follow a table or a chart belong to it.
      List<pw.Widget> takeNotes() {
        final notes = <pw.Widget>[];
        while (next < blocks.length) {
          final block = blocks[next];
          if (block is! SummaryText || !block.isNote) break;
          notes.add(_paragraph(block, before: notes.isEmpty ? 5 : 1));
          next++;
        }
        return notes;
      }

      switch (blocks[next++]) {
        case final SummaryHeading block:
          _heading(flow, block);
        case final SummaryText block:
          flow.hold(_paragraph(block, after: 4));
        case final SummaryFacts block:
          final facts = _facts(block);
          flow.addParts([facts], notes: takeNotes());
        case final SummaryFigures block:
          final figures = _figures(block);
          flow.addParts([figures], notes: takeNotes());
        case final SummaryPlots block:
          final plots = _plots(block);
          flow.addParts(plots, notes: takeNotes());
        case final SummaryTable block:
          if (block.title case final title?) {
            flow.hold(
              pw.Padding(
                padding: const pw.EdgeInsets.only(top: 4, bottom: 1),
                child: _marked(tags.root.add('P'), _titleKey(title, _width)),
              ),
            );
          }
          final (:head, :rows) = _table(block);
          flow.addTable(head, rows, notes: takeNotes());
        case final SummaryBars block:
          final (:head, :rows) = _bars(block);
          flow.addTable(head, rows, notes: takeNotes(), isWhole: true);
      }
    }
    flow.release();
    lastPageFill = flow.lastPageFill;
    return flow.widgets;
  }

  pw.Widget _paragraph(
    SummaryText block, {
    double before = 0,
    double after = 0,
  }) => pw.Padding(
    padding: pw.EdgeInsets.only(top: before, bottom: after),
    child: _marked(tags.root.add('P'), _textKey(block, _width)),
  );

  /// A heading, which is also a bookmark of the file.
  void _heading(PdfFlow flow, SummaryHeading block) {
    final (size, font, before, after) = switch (block.level) {
      1 => (titleSize, bold, 0.0, 6.0),
      2 => (sectionSize, bold, 16.0, 4.0),
      _ => (partSize, semiBold, 11.0, 2.0),
    };
    final text = pw.Padding(
      padding: pw.EdgeInsets.only(bottom: after),
      child: LineText(
        block.text,
        font: font,
        size: size,
        color: block.level == 2 ? accent : ink,
      ),
    );
    flow.hold(
      Marked(
        tags,
        tags.root.add('H${block.level}'),
        child: pw.Outline(
          name: 'h${_headings++}',
          title: block.text,
          level: math.max(0, block.level - 1),
          child: text,
        ),
      ),
      // A bookmark needs a page, and the heading has none yet.
      measured: text,
      before: before * spacing,
    );
  }

  // Facts and figures

  /// A small table without lines between its rows. Its labels are its headers.
  pw.Widget _facts(SummaryFacts block) {
    final table = tags.root.add('Table');
    return pw.DecoratedBox(
      decoration: const RowDecoration(hasRule: true, lineColor: rule),
      child: pw.DecoratedBox(
        decoration: const RowDecoration(hasTopRule: true, lineColor: accent),
        child: pw.Padding(
          padding: pw.EdgeInsets.symmetric(vertical: 6 * spacing),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              for (final fact in block.facts)
                pw.Padding(
                  padding: pw.EdgeInsets.symmetric(vertical: 1.2 * spacing),
                  child: _fact(table.add('TR'), fact),
                ),
            ],
          ),
        ),
      ),
    );
  }

  pw.Widget _fact(StructNode row, SummaryFact fact) {
    final label = row.header('Row');
    final value = row.add('TD');
    final key = _factKey(fact, _width);
    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.SizedBox(
          width: _factLabelWidth,
          child: _marked(
            label,
            _key(
              fact.label,
              width: _factLabelWidth,
              size: bodySize,
              color: softInk,
            ),
          ),
        ),
        pw.SizedBox(width: key.width, child: _marked(value, key)),
      ],
    );
  }

  /// The key figures on a grid, so that those of all rows stand below each other.
  pw.Widget _figures(SummaryFigures block) {
    final table = tags.root.add('Table');
    final width = _width / SummaryFigures.perRow;
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        for (final row in block.rows)
          pw.DecoratedBox(
            decoration: const RowDecoration(hasRule: true, lineColor: rule),
            child: pw.Padding(
              padding: pw.EdgeInsets.symmetric(vertical: 5 * spacing),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  for (final figure in row)
                    pw.SizedBox(
                      width: width,
                      child: _figure(table.add('TR'), figure, width),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  pw.Widget _figure(StructNode row, SummaryFact figure, double width) {
    final label = row.header('Row');
    final value = row.add('TD');
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        _marked(
          label,
          _key(figure.label, width: width, size: noteSize, color: softInk),
        ),
        Marked(
          tags,
          value,
          child: LineText(
            figure.value,
            font: bold,
            size: figureSize,
            color: ink,
          ),
        ),
      ],
    );
  }

  // Charts

  /// The plots, each a picture with its description below its title. Plots with
  /// the same levels share the labels at the left.
  List<pw.Widget> _plots(SummaryPlots block) {
    final width = _plotWidth(block, _width);
    final beside = _plotsBeside(block);
    pw.Widget column(double width, pw.Widget title, pw.Widget drawing) =>
        pw.SizedBox(
          width: width,
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.SizedBox(height: 7 * spacing),
              title,
              drawing,
            ],
          ),
        );
    return [
      for (var i = 0; i < block.plots.length; i += beside)
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            for (final (index, plot)
                in block.plots.skip(i).take(beside).indexed) ...[
              if (index > 0) pw.SizedBox(width: _plotGap),
              if (index == 0 || !block.haveSameLevels)
                pw.SizedBox(
                  width: _levelWidth(block),
                  child: pw.Align(
                    alignment: pw.Alignment.bottomRight,
                    child: Artifact(
                      child: LevelLabels(plot.levels, font: regular),
                    ),
                  ),
                ),
              column(
                width,
                _marked(tags.root.add('P'), _titleKey(plot.title, width)),
                Marked(
                  tags,
                  tags.root.add('Figure')..altText = plot.description,
                  child: PlotShape(plot, block, font: regular),
                ),
              ),
            ],
          ],
        ),
    ];
  }

  static const double _barHeight = 8.5;

  /// The widest that one dose or one session is drawn. A few sessions would fill
  /// the page otherwise.
  static const double _widestUnit = 20;

  /// The bars with their numbers, as a table whose second column is a picture.
  ({List<pw.Widget> Function() head, List<pw.Widget> rows}) _bars(
    SummaryBars block,
  ) {
    // "Dec 31 to Jan 31, 2026" is the longest label.
    final labelWidth = block.rowTitle == 'Month' ? 122.0 : 92.0;
    final hasSigns = block.series.length > 1;
    // Room for the title on one line, with its sign.
    final widths = [
      for (final item in block.series) item.label.length * 5.4 + 28,
    ];
    final barWidth =
        _width - labelWidth - widths.fold(0.0, (sum, width) => sum + width);
    final unit = math.min(_widestUnit, barWidth / block.most);
    final table = tags.root.add('Table');
    final titles = table.add('TR');
    final rowTitle = titles.header('Column');
    final columnTitles = [
      for (final _ in block.series) titles.header('Column'),
    ];

    pw.Widget line(
      pw.Widget label,
      pw.Widget? bar,
      List<pw.Widget> numbers, {
      required RowDecoration decoration,
      required double space,
    }) => pw.DecoratedBox(
      decoration: decoration,
      child: pw.Padding(
        padding: pw.EdgeInsets.symmetric(vertical: space),
        child: pw.Row(
          children: [
            pw.SizedBox(
              width: labelWidth,
              child: pw.Padding(
                padding: const pw.EdgeInsets.only(left: 6),
                child: label,
              ),
            ),
            pw.SizedBox(width: barWidth, child: bar),
            for (final (index, number) in numbers.indexed)
              pw.SizedBox(
                width: widths[index],
                child: pw.Padding(
                  padding: const pw.EdgeInsets.only(left: 4, right: 6),
                  child: number,
                ),
              ),
          ],
        ),
      ),
    );
    ForeignKey words(String text, {bool isStrong = false}) =>
        _key(text, width: labelWidth, size: tableSize, isStrong: isStrong);

    return (
      head: () => [
        line(
          _marked(rowTitle, words(block.rowTitle, isStrong: true)),
          null,
          [
            for (final (index, item) in block.series.indexed)
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.end,
                children: [
                  if (hasSigns) ...[
                    Artifact(child: FillSign(item.fill)),
                    pw.SizedBox(width: 4),
                  ],
                  _marked(
                    columnTitles[index],
                    words(item.label, isStrong: true),
                  ),
                ],
              ),
          ],
          decoration: const RowDecoration(
            color: headFill,
            hasRule: true,
            lineColor: strongRule,
          ),
          space: 4,
        ),
      ],
      rows: [
        for (final row in block.rows)
          if (table.add('TR') case final node)
            line(
              _marked(node.header('Row'), words(row.label)),
              Artifact(
                child: BarShape(
                  values: row.values,
                  fills: [for (final item in block.series) item.fill],
                  unit: unit,
                  height: _barHeight,
                ),
              ),
              [
                for (final value in row.values)
                  _marked(
                    node.add('TD'),
                    _key(
                      '$value',
                      width: labelWidth,
                      size: tableSize,
                      color: value == 0 ? quietInk : ink,
                    ),
                    isAtEnd: true,
                  ),
              ],
              decoration: const RowDecoration(hasRule: true, lineColor: rule),
              space: 3 * spacing,
            ),
      ],
    );
  }

  // Tables

  ({List<pw.Widget> Function() head, List<pw.Widget> rows}) _table(
    SummaryTable table,
  ) {
    final layout = _TableLayout(table, _width);
    final node = tags.root.add('Table');
    return (
      head: _headOf(node, layout),
      rows: [for (final row in table.rows) _row(node, layout, row)],
    );
  }

  /// Makes the rows with the column titles. Each page of a table needs its own,
  /// and only the first ones belong to the structure of the document.
  List<pw.Widget> Function() _headOf(StructNode table, _TableLayout layout) {
    final columns = layout.table.columns;
    final groupRow = layout.hasGroups ? table.add('TR') : null;
    final groups = [
      for (final (index, _) in columns.indexed)
        if (columns[index].group == null)
          groupRow?.add('TD')
        else if (layout.startsGroup(index))
          groupRow?.header('Column', columns: layout.groupSpan(index))
        else
          null,
    ];
    final titleRow = table.add('TR');
    final titles = [for (final _ in columns) titleRow.header('Column')];
    final ground = RowDecoration(
      color: headFill,
      columnLines: layout.groupLines,
      lineColor: rule,
    );
    return () => [
      if (layout.hasGroups)
        pw.DecoratedBox(
          decoration: ground,
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              for (final (index, column) in columns.indexed)
                if (column.group == null)
                  pw.SizedBox(width: layout.widths[index])
                else if (layout.startsGroup(index))
                  pw.SizedBox(
                    width: layout.groupWidth(index),
                    child: _cell(
                      layout,
                      index,
                      groups[index]!,
                      layout.groupKey(index, column.group!),
                      top: 5,
                      bottom: 0,
                      isAtEnd: false,
                    ),
                  ),
            ],
          ),
        ),
      pw.DecoratedBox(
        decoration: RowDecoration(
          color: headFill,
          hasRule: true,
          columnLines: layout.groupLines,
          lineColor: rule,
          ruleColor: strongRule,
        ),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            for (final (index, column) in columns.indexed)
              pw.SizedBox(
                width: layout.widths[index],
                child: _cell(
                  layout,
                  index,
                  titles[index],
                  layout.cellKey(
                    index,
                    SummaryCell(column.title, isStrong: true),
                  ),
                  top: layout.hasGroups ? 2 : 5,
                  bottom: 5,
                ),
              ),
          ],
        ),
      ),
    ];
  }

  pw.Widget _row(StructNode table, _TableLayout layout, SummaryRow row) {
    final node = table.add('TR');
    final rowSpace = (layout.table.isDense ? 3 : 3.6) * spacing;
    return pw.DecoratedBox(
      decoration: RowDecoration(
        hasRule: !row.isJoined,
        columnLines: layout.groupLines,
        lineColor: rule,
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          for (final (index, cell) in row.cells.indexed)
            pw.SizedBox(
              width: layout.widths[index],
              child: _cell(
                layout,
                index,
                index == 0 ? node.header('Row') : node.add('TD'),
                layout.cellKey(index, cell),
                top: rowSpace,
                bottom: rowSpace,
              ),
            ),
        ],
      ),
    );
  }

  pw.Widget _cell(
    _TableLayout layout,
    int column,
    StructNode node,
    ForeignKey key, {
    required double top,
    required double bottom,
    bool? isAtEnd,
  }) {
    final (left, right) = layout.padding(column);
    return pw.Padding(
      padding: pw.EdgeInsets.fromLTRB(left, top, right, bottom),
      child: _marked(
        node,
        key,
        isAtEnd: isAtEnd ?? layout.table.columns[column].isNumber,
      ),
    );
  }

  // Texts

  pw.Widget _marked(StructNode node, ForeignKey key, {bool isAtEnd = false}) {
    if (drawing.pictures.containsKey(key)) node.actualText = key.text;
    return Marked(tags, node, child: _text(key, isAtEnd: isAtEnd));
  }

  pw.Widget _text(ForeignKey key, {bool isAtEnd = false}) {
    final font = key.isStrong ? semiBold : regular;
    if (drawing.pictures[key] case final picture?) {
      return PictureText(
        key.text,
        picture,
        images: _images,
        font: font,
        size: key.size,
      );
    }
    return LineText(
      _drawable(key.text),
      font: font,
      size: key.size,
      color: PdfColor.fromInt(key.color),
      isAtEnd: isAtEnd,
    );
  }

  /// [text] without the characters that the font lacks. The package would stop
  /// or draw an empty box for them.
  String _drawable(String text) => String.fromCharCodes([
    for (final rune in text.runes)
      if (rune == 0x0A || _known.containsKey(rune)) rune else _unknownSign,
  ]);
}
