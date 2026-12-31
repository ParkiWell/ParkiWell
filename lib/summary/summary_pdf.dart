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
import 'pdf_picture.dart';
import 'pdf_tags.dart';
import 'pdf_text.dart';
import 'pdf_writer.dart';
import 'summary_document.dart';

/// The fonts of the document. They come from the app, because an isolate cannot
/// read assets.
typedef SummaryFonts = ({ByteData regular, ByteData semiBold, ByteData bold});

/// The finished file and how many pages it has.
typedef SummaryPdf = ({Uint8List bytes, int pages});

const PdfColor _ink = PdfColor.fromInt(0xFF0F172A);
const PdfColor _soft = PdfColor.fromInt(0xFF475569);
const PdfColor _blue = PdfColor.fromInt(0xFF1949B8);
const PdfColor _headFill = PdfColor.fromInt(0xFFEBF1FF);
const PdfColor _rule = PdfColor.fromInt(0xFFCBD5E1);

const double _margin = 48;
const double _topMargin = 44;
const double _bottomMargin = 34;
const double _footerHeight = 28;
const double _bodySize = 11;
const double _tableSize = 10;
const double _denseSize = 9;
const double _footerSize = 9;

/// Room for the page number.
const double _pageNumberWidth = 90;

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
int doseColumnsOn(PdfPageFormat paper) => (_widthOn(paper) - 72) ~/ 62;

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
  if (drawing.name case final name?) yield _footerKey(name, width);
  for (final block in drawing.blocks) {
    switch (block) {
      case SummaryHeading():
        break;
      case SummaryText():
        yield _textKey(block, width);
      case SummaryTable():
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
  PdfColor color = _ink,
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
  size: _bodySize,
  isStrong: block.isStrong,
  color: block.isSoft ? _soft : _ink,
);

/// The name at the foot of each page. A long one is cut, because the line also
/// holds the period and the page number.
ForeignKey _footerKey(String name, double width) => _key(
  name.runes.length <= 28
      ? name
      : '${String.fromCharCodes(name.runes.take(26)).trim()}...',
  width: 150,
  size: _footerSize,
  color: _soft,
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

  double get size => table.isDense ? _denseSize : _tableSize;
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
    color: cell.isSoft ? _soft : _ink,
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
Future<SummaryPdf> buildSummaryPdf(SummaryDrawing drawing) =>
    _Page(drawing).build();

class _Page {
  _Page(this.drawing)
    : regular = NamedFont(drawing.fonts.regular, 'NunitoSans-Regular'),
      semiBold = NamedFont(drawing.fonts.semiBold, 'NunitoSans-SemiBold'),
      bold = NamedFont(drawing.fonts.bold, 'NunitoSans-Bold'),
      _known = TtfParser(drawing.fonts.regular).charToGlyphIndexMap;

  final SummaryDrawing drawing;
  final pw.Font regular;
  final pw.Font semiBold;
  final pw.Font bold;
  final Map<int, int> _known;
  final PdfTags tags = PdfTags();
  final Map<ForeignPicture, StoredPicture> _images = Map.identity();
  int _headings = 0;

  double get _width => _widthOn(drawing.paper);

  Future<SummaryPdf> build() async {
    final document = pw.Document(
      title: 'Health summary, ${drawing.period}',
      creator: 'ParkiWell',
      producer: 'ParkiWell',
      theme: pw.ThemeData.withFont(base: regular, bold: bold),
      deflate: deflated,
    );
    final pages = [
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
    pages.forEach(document.addPage);
    for (final page in pages) {
      page.postProcess(document);
    }
    final bytes = writePdf(document.document);
    return (bytes: bytes, pages: document.document.pdfPageList.pages.length);
  }

  pw.Widget _footer(pw.Context context) => Artifact(
    child: pw.Container(
      height: _footerHeight,
      alignment: pw.Alignment.bottomLeft,
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          if (drawing.name case final name?) ...[
            _text(_footerKey(name, _width)),
            pw.SizedBox(width: 3),
          ],
          pw.Expanded(
            child: _text(
              _key(
                '${drawing.name == null ? '' : '\u00B7 '}ParkiWell health '
                'summary \u00B7 ${drawing.period}',
                width: _width,
                size: _footerSize,
                color: _soft,
              ),
            ),
          ),
          pw.SizedBox(
            width: _pageNumberWidth,
            child: _text(
              _key(
                'Page ${context.pageNumber} of ${context.pagesCount}',
                width: _pageNumberWidth,
                size: _footerSize,
                color: _soft,
              ),
              isAtEnd: true,
            ),
          ),
        ],
      ),
    ),
  );

  // Pages

  /// Divides the blocks into pages.
  ///
  /// The package fills a page and goes on with the next one. A heading could
  /// then stand alone at the bottom, or the last row of a table alone at the
  /// top. So the heights are measured here, and each page break is placed before
  /// the package needs one.
  List<pw.Widget> _body(pw.Context context) {
    final flow = _Flow(
      context,
      width: _width,
      height: drawing.paper.height - _topMargin - _bottomMargin - _footerHeight,
    );
    for (final block in drawing.blocks) {
      switch (block) {
        case SummaryHeading():
          _heading(flow, block);
        case SummaryText():
          flow.hold(_paragraph(block), isEnd: true);
        case SummaryTable():
          _table(flow, block);
      }
    }
    return (flow..release()).widgets;
  }

  pw.Widget _paragraph(SummaryText block) => pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 5),
    child: _marked(tags.root.add('P'), _textKey(block, _width)),
  );

  /// A heading, which is also a bookmark of the file.
  void _heading(_Flow flow, SummaryHeading block) {
    final text = pw.Padding(
      padding: pw.EdgeInsets.only(bottom: block.level == 3 ? 3 : 5),
      child: LineText(
        block.text,
        font: block.level == 3 ? semiBold : bold,
        size: switch (block.level) {
          1 => 20,
          2 => 14,
          _ => 11.5,
        },
        color: block.level == 2 ? _blue : _ink,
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
      before: block.level == 2 ? 14 : 6,
    );
  }

  // Tables

  void _table(_Flow flow, SummaryTable table) {
    final layout = _TableLayout(table, _width);
    final node = tags.root.add('Table');
    final head = _headOf(node, layout);
    flow.addTable(head, [
      for (final row in table.rows) _row(node, layout, row),
    ]);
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
    final decoration = RowDecoration(
      color: _headFill,
      columnLines: layout.groupLines,
      lineColor: _rule,
    );
    return () => [
      if (layout.hasGroups)
        pw.DecoratedBox(
          decoration: decoration,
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
                    ),
                  ),
            ],
          ),
        ),
      pw.DecoratedBox(
        decoration: decoration,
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
    return pw.DecoratedBox(
      decoration: RowDecoration(
        hasRule: !row.isJoined,
        columnLines: layout.groupLines,
        lineColor: _rule,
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
                top: 4,
                bottom: 4,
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
  }) {
    final (left, right) = layout.padding(column);
    return pw.Padding(
      padding: pw.EdgeInsets.fromLTRB(left, top, right, bottom),
      child: _marked(node, key, isAtEnd: layout.table.columns[column].isNumber),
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

/// Places widgets on pages and decides where each page ends.
class _Flow {
  _Flow(this._context, {required double width, required double height})
    : _constraints = pw.BoxConstraints(maxWidth: width),
      // The package adds the heights in another order, so a page keeps a little
      // room for the rounding.
      _full = height - 0.5;

  /// Rows that stay together at the start and at the end of a table.
  static const int _rowsAtStart = 3;
  static const int _rowsAtEnd = 2;
  static const double _beforeTable = 3;
  static const double _afterTable = 8;

  final pw.Context _context;
  final pw.BoxConstraints _constraints;
  final double _full;
  late double _left = _full;
  final List<pw.Widget> widgets = [];

  /// Headings and paragraphs that stay with what follows them.
  final List<({pw.Widget widget, double before, double height})> _held = [];
  bool _isEnd = false;

  double _heightOf(pw.Widget widget) {
    widget.layout(_context, _constraints);
    return widget.box!.height;
  }

  void _add(pw.Widget widget, double height) {
    // The package would add pages without end.
    if (height > _full) throw StateError('A row does not fit on a page');
    widgets.add(widget);
    _left -= height;
  }

  void _addSpace(double height) => _add(pw.SizedBox(height: height), height);

  void _newPage() {
    widgets.add(pw.NewPage());
    _left = _full;
  }

  /// Keeps [widget] until it is known what follows it. [before] is the space
  /// above it, which it does not need at the top of a page. A heading after an
  /// [isEnd] widget starts something new. [measured] is as high as [widget].
  void hold(
    pw.Widget widget, {
    pw.Widget? measured,
    double before = 0,
    bool isEnd = false,
  }) {
    if (_isEnd && !isEnd) release();
    _isEnd = isEnd;
    _held.add((
      widget: widget,
      before: before,
      height: _heightOf(measured ?? widget),
    ));
  }

  /// Places what is held on the page that also has room for [following].
  void release([double following = 0]) {
    final needed = _held.fold(
      following,
      (sum, item) => sum + item.before + item.height,
    );
    if (needed > _left && _left < _full) _newPage();
    for (final (:widget, :before, :height) in _held) {
      if (before > 0 && _left < _full) _addSpace(before);
      _add(widget, height);
    }
    _held.clear();
    _isEnd = false;
  }

  /// Places a table. [head] makes the rows with the column titles, which every
  /// page of the table begins with.
  void addTable(List<pw.Widget> Function() head, List<pw.Widget> rows) {
    final heights = rows.map(_heightOf).toList();
    double heightOfRows(int from, int count) =>
        heights.skip(from).take(count).fold(0, (sum, height) => sum + height);
    void addHead() {
      for (final row in head()) {
        _add(row, _heightOf(row));
      }
    }

    // A short table stays whole.
    final atStart = rows.length <= _rowsAtStart + _rowsAtEnd
        ? rows.length
        : _rowsAtStart;
    release(
      _beforeTable +
          head().fold(0.0, (sum, row) => sum + _heightOf(row)) +
          heightOfRows(0, atStart),
    );
    _addSpace(_beforeTable);
    addHead();
    for (final (index, row) in rows.indexed) {
      final needed = heightOfRows(
        index,
        index == rows.length - _rowsAtEnd ? _rowsAtEnd : 1,
      );
      if (needed > _left && index > 0) {
        _newPage();
        addHead();
      }
      _add(row, heights[index]);
    }
    // The space after a table is not worth a page of its own.
    if (_left > _afterTable) _addSpace(_afterTable);
  }
}
