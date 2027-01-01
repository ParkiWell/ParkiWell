/// Gives a PDF of the `pdf` package the structure that a screen reader needs.
///
/// The package draws text and has no tags. This library builds the tree of
/// headings, paragraphs, and tables, marks each piece of text on its page, and
/// writes the tree into the document.
library;

// The package exports its drawing classes only. The objects of the file format
// are in its `src` folder, so its version is pinned.
// ignore_for_file: implementation_imports
import 'package:pdf/pdf.dart';
import 'package:pdf/src/pdf/format/array.dart';
import 'package:pdf/src/pdf/format/base.dart';
import 'package:pdf/src/pdf/format/bool.dart';
import 'package:pdf/src/pdf/format/dict.dart';
import 'package:pdf/src/pdf/format/num.dart';
import 'package:pdf/src/pdf/format/string.dart';
import 'package:pdf/src/pdf/obj/object.dart';
import 'package:pdf/src/pdf/obj/object_stream.dart';
import 'package:pdf/widgets.dart' as pw;

/// One element of the tree, such as a table cell.
class StructNode {
  StructNode(this.type, {this.attributes});

  /// A standard type of PDF 1.7, such as `H1`, `P`, `TD`, or `Figure`.
  final String type;
  final Map<String, PdfDataType>? attributes;

  /// What a screen reader says in the place of the drawn content.
  String? actualText;

  /// What a screen reader says about a picture that has no words of its own.
  String? altText;
  final List<StructNode> children = [];
  final List<(PdfPage, int)> marks = [];
  late PdfObject<PdfDict> object;

  StructNode add(String type, {Map<String, PdfDataType>? attributes}) {
    final node = StructNode(type, attributes: attributes);
    children.add(node);
    return node;
  }

  /// A header cell for its `Column` or its `Row`. It can cover several columns.
  StructNode header(String scope, {int columns = 1}) => add(
    'TH',
    attributes: {
      '/Scope': PdfName('/$scope'),
      if (columns > 1) '/ColSpan': PdfNum(columns),
    },
  );
}

/// Adds [text], in the language of a PDF, to what the page draws.
void writeToPage(pw.Context context, String text) =>
    (context.page.contents.last as PdfObjectStream).buf.putString(text);

/// Everything that is drawn by [child] belongs to [node]. A header row that a
/// table repeats on its next page is decoration there.
class Marked extends pw.SingleChildWidget {
  Marked(this.tags, this.node, {required pw.Widget super.child});

  final PdfTags tags;
  final StructNode node;

  @override
  void paint(pw.Context context) {
    super.paint(context);
    if (node.marks.isEmpty) {
      final id = tags._mark(context.page, node);
      writeToPage(context, '/${node.type} <</MCID $id>> BDC\n');
    } else {
      writeToPage(context, '/Artifact BMC\n');
    }
    paintChild(context);
    writeToPage(context, 'EMC\n');
  }
}

/// [child] is decoration, such as a page number.
class Artifact extends pw.SingleChildWidget {
  Artifact({required pw.Widget super.child});

  @override
  void paint(pw.Context context) {
    super.paint(context);
    writeToPage(context, '/Artifact BMC\n');
    paintChild(context);
    writeToPage(context, 'EMC\n');
  }
}

/// The ground of a table row, all of it decoration: a fill, a rule under the
/// row, and lines between the columns.
class RowDecoration extends pw.BoxDecoration {
  const RowDecoration({
    super.color,
    this.hasRule = false,
    this.hasTopRule = false,
    this.columnLines = const [],
    required this.lineColor,
    this.ruleColor,
  });

  /// Whether there is a line below the row, and one above it.
  final bool hasRule;
  final bool hasTopRule;

  /// Where the lines between columns stand, from the left edge.
  final List<double> columnLines;
  final PdfColor lineColor;

  /// The color of the lines above and below the row, when it is another one.
  final PdfColor? ruleColor;

  @override
  void paint(
    pw.Context context,
    PdfRect box, [
    pw.PaintPhase phase = pw.PaintPhase.all,
  ]) {
    if (phase == pw.PaintPhase.foreground) return;
    writeToPage(context, '/Artifact BMC\n');
    super.paint(context, box, phase);
    if (hasRule || hasTopRule || columnLines.isNotEmpty) {
      final canvas = context.canvas
        ..setLineWidth(0.6)
        ..setStrokeColor(lineColor);
      for (final x in columnLines) {
        canvas.drawLine(box.left + x, box.bottom, box.left + x, box.top);
      }
      canvas
        ..strokePath()
        ..setStrokeColor(ruleColor ?? lineColor);
      if (hasRule) {
        canvas.drawLine(box.left, box.bottom, box.right, box.bottom);
      }
      if (hasTopRule) {
        canvas.drawLine(box.left, box.top, box.right, box.top);
      }
      canvas.strokePath();
    }
    writeToPage(context, 'EMC\n');
  }
}

class PdfTags {
  final StructNode root = StructNode('Document');
  final Map<PdfPage, List<StructNode>> _pages = {};

  int _mark(PdfPage page, StructNode node) {
    final onPage = _pages[page] ??= [];
    node.marks.add((page, onPage.length));
    onPage.add(node);
    return onPage.length - 1;
  }

  /// A page without content that writes the tree. It has to be the last one,
  /// because the tree needs the marks of all others.
  pw.Page writer({required String language}) => _TagWriter(this, language);

  void _writeTree(PdfDocument document, String language) {
    PdfObject<PdfDict> make(Map<String, PdfDataType> values) =>
        PdfObject<PdfDict>(document, params: PdfDict.values(values));
    final tree = make({'/Type': const PdfName('/StructTreeRoot')});

    void build(StructNode node, PdfObject<PdfDict> parent) {
      final object = node.object = make({
        '/Type': const PdfName('/StructElem'),
        '/S': PdfName('/${node.type}'),
        '/P': parent.ref(),
      });
      if (node.attributes case final attributes?) {
        object.params['/A'] = PdfDict.values({
          '/O': const PdfName('/Table'),
          ...attributes,
        });
      }
      if (node.actualText case final text?) {
        object.params['/ActualText'] = PdfString.fromString(text);
      }
      if (node.altText case final text?) {
        object.params['/Alt'] = PdfString.fromString(text);
      }
      for (final child in node.children) {
        build(child, object);
      }
      if (node.marks.isNotEmpty) {
        object.params['/Pg'] = node.marks.first.$1.ref();
      }
      object.params['/K'] = PdfArray([
        for (final (_, id) in node.marks) PdfNum(id),
        for (final child in node.children) child.object.ref(),
      ]);
    }

    build(root, tree);
    final numbers = <PdfDataType>[];
    for (final (index, MapEntry(key: page, value: nodes))
        in _pages.entries.indexed) {
      page.params['/StructParents'] = PdfNum(index);
      page.params['/Tabs'] = const PdfName('/S');
      numbers
        ..add(PdfNum(index))
        ..add(
          PdfObject<PdfArray>(
            document,
            params: PdfArray([for (final node in nodes) node.object.ref()]),
          ).ref(),
        );
    }
    tree.params['/K'] = root.object.ref();
    tree.params['/ParentTree'] = make({'/Nums': PdfArray(numbers)}).ref();
    tree.params['/ParentTreeNextKey'] = PdfNum(_pages.length);
    document.catalog.params
      ..['/StructTreeRoot'] = tree.ref()
      ..['/MarkInfo'] = PdfDict.values({'/Marked': const PdfBool(true)})
      ..['/Lang'] = PdfString.fromString(language)
      ..['/ViewerPreferences'] = PdfDict.values({
        '/DisplayDocTitle': const PdfBool(true),
      });
  }
}

class _TagWriter extends pw.Page {
  _TagWriter(this.tags, this.language) : super(build: (_) => pw.SizedBox());

  final PdfTags tags;
  final String language;

  @override
  void generate(pw.Document document, {bool insert = true, int? index}) {}

  @override
  void postProcess(pw.Document document) =>
      tags._writeTree(document.document, language);
}
