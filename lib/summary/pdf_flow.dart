/// Divides the parts of a document into pages.
library;

import 'package:pdf/widgets.dart' as pw;

/// Places widgets on pages and decides where each page ends.
///
/// The package fills a page and goes on with the next one. A heading could then
/// stand alone at the bottom, or the last row of a table alone at the top. So the
/// heights are measured here, and each page break is placed before the package
/// needs one.
class PdfFlow {
  PdfFlow(this._context, {required double width, required double height})
    : _constraints = pw.BoxConstraints(maxWidth: width),
      // The package adds the heights in another order, so a page keeps a little
      // room for the rounding.
      _full = height - 0.5;

  /// Rows that stay together at the start and at the end of a table.
  static const int _rowsAtStart = 3;
  static const int _rowsAtEnd = 3;
  static const double _beforeTable = 3;
  static const double _afterPart = 8;

  final pw.Context _context;
  final pw.BoxConstraints _constraints;
  final double _full;
  late double _left = _full;
  final List<pw.Widget> widgets = [];

  /// How much of the last page is used, from 0 to 1.
  double get lastPageFill => 1 - _left / _full;

  /// Headings and paragraphs that stay with what follows them.
  final List<({pw.Widget widget, double before, double height})> _held = [];

  double _heightOf(pw.Widget widget) {
    widget.layout(_context, _constraints);
    return widget.box!.height;
  }

  double _heightOfAll(Iterable<pw.Widget> widgets) =>
      widgets.fold(0, (sum, widget) => sum + _heightOf(widget));

  void _add(pw.Widget widget, double height) {
    // The package would add pages without end.
    if (height > _full) throw StateError('A row does not fit on a page');
    widgets.add(widget);
    _left -= height;
  }

  void _addSpace(double height) => _add(pw.SizedBox(height: height), height);

  /// The space after a table or a chart is not worth a page of its own.
  void _addSpaceAfter() {
    if (_left > _afterPart) _addSpace(_afterPart);
  }

  void _newPage() {
    widgets.add(pw.NewPage());
    _left = _full;
  }

  /// Adds [widget] below the one before it, on a new page when it has to be.
  void _addNext(pw.Widget widget) {
    final height = _heightOf(widget);
    if (height > _left && _left < _full) _newPage();
    _add(widget, height);
  }

  /// Keeps [widget] until it is known what follows it. [before] is the space
  /// above it, which it does not need at the top of a page. [measured] is as high
  /// as [widget].
  void hold(pw.Widget widget, {pw.Widget? measured, double before = 0}) {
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
  }

  /// Places [parts] below each other. The first one stays with the heading above
  /// it, and [notes] stay with the last one.
  void addParts(List<pw.Widget> parts, {List<pw.Widget> notes = const []}) {
    final noteHeight = _heightOfAll(notes);
    for (final (index, part) in parts.indexed) {
      final isLast = index == parts.length - 1;
      release(_heightOf(part) + (isLast ? noteHeight : 0));
      _addNext(part);
    }
    notes.forEach(_addNext);
    _addSpaceAfter();
  }

  /// Places a table. [head] makes the rows with the column titles, which every
  /// page of the table begins with. A table that [isWhole] stays on one page when
  /// it can. The [notes] below it stay with its last rows.
  void addTable(
    List<pw.Widget> Function() head,
    List<pw.Widget> rows, {
    List<pw.Widget> notes = const [],
    bool isWhole = false,
  }) {
    final heights = rows.map(_heightOf).toList();
    final headHeight = _heightOfAll(head());
    final noteHeight = _heightOfAll(notes);
    double heightOfRows(int from, int count) =>
        heights.skip(from).take(count).fold(0, (sum, height) => sum + height);
    void addHead() {
      for (final row in head()) {
        _add(row, _heightOf(row));
      }
    }

    final whole = headHeight + heightOfRows(0, rows.length) + noteHeight;
    // A short table stays whole as well.
    final atStart =
        rows.length <= _rowsAtStart + _rowsAtEnd ||
            isWhole && whole + _beforeTable <= _full
        ? _beforeTable + whole
        : _beforeTable + headHeight + heightOfRows(0, _rowsAtStart);
    release(atStart);
    _addSpace(_beforeTable);
    addHead();
    final firstOfLast = rows.length - _rowsAtEnd;
    for (final (index, row) in rows.indexed) {
      var needed = heightOfRows(index, index == firstOfLast ? _rowsAtEnd : 1);
      if (index >= firstOfLast) needed += noteHeight;
      // Rows that are too high to stay together only need their own room.
      if (needed + headHeight > _full) needed = heights[index];
      if (needed > _left && index > 0) {
        _newPage();
        addHead();
      }
      _add(row, heights[index]);
    }
    notes.forEach(_addNext);
    _addSpaceAfter();
  }
}
