/// Text for a tagged PDF.
///
/// `Text` of the `pdf` package draws each word on its own and leaves out the
/// spaces. A program that reads the text of an element, such as a screen reader,
/// then gets "Daysrecorded". This widget draws whole lines with their spaces.
library;

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'foreign_text.dart';

/// A font under its own name. The files of the app are cuts of one variable font
/// and all carry the same name inside, which can mix up the weights on a printer.
class NamedFont extends pw.TtfFont {
  NamedFont(super.data, this.name);

  final String name;

  @override
  PdfFont buildFont(PdfDocument pdfDocument) =>
      _NamedPdfFont(pdfDocument, this);
}

class _NamedPdfFont extends PdfTtfFont {
  _NamedPdfFont(PdfDocument document, this._source)
    : super(document, _source.data);

  final NamedFont _source;

  @override
  String get fontName => _source.name;

  /// Adds a character that nobody draws to the end of the list.
  ///
  /// [PictureText] writes characters that the font lacks. The package puts the
  /// next unused glyph in the place of each one and fails when none follows.
  @override
  void prepare() {
    final characters = unicodeCMap.cmap;
    final glyphs = font.charToGlyphIndexMap;
    final used = {for (final rune in characters) glyphs[rune]};
    characters.add(
      glyphs.entries.firstWhere((entry) => !used.contains(entry.value)).key,
    );
    super.prepare();
  }
}

class LineText extends pw.Widget {
  LineText(
    this.text, {
    required this.font,
    required this.size,
    required this.color,
    this.isAtEnd = false,
  });

  /// It must not hold a character that [font] lacks.
  final String text;
  final pw.Font font;
  final double size;
  final PdfColor color;

  /// Whether the lines end at the right edge.
  final bool isAtEnd;

  final List<({String text, double width})> _lines = [];

  static final Expando<Map<int, double>> _advancesOf = Expando();

  double get _lineHeight => size * 1.38;

  @override
  void layout(
    pw.Context context,
    pw.BoxConstraints constraints, {
    bool parentUsesSize = false,
  }) {
    if (_lines.isEmpty) {
      _break(font.getFont(context), constraints.maxWidth);
    }
    final widest = _lines.fold(
      0.0,
      (most, line) => line.width > most ? line.width : most,
    );
    box = PdfRect.fromPoints(
      PdfPoint.zero,
      constraints.constrain(
        PdfPoint(
          isAtEnd && constraints.hasBoundedWidth
              ? constraints.maxWidth
              : widest,
          _lines.length * _lineHeight,
        ),
      ),
    );
  }

  void _break(PdfFont font, double width) {
    final advances = _advancesOf[font] ??= {};
    double measure(String part) {
      var width = 0.0;
      for (final rune in part.trimRight().runes) {
        width += advances[rune] ??= font.glyphMetrics(rune).advanceWidth;
      }
      return width * size;
    }

    // The space at the end keeps the last word of a line apart from the first
    // word of the next one.
    void end(String line, {String after = ''}) =>
        _lines.add((text: '$line$after', width: measure(line)));

    for (final paragraph in text.split('\n')) {
      var line = '';
      for (final piece in _pieces(paragraph)) {
        final next = '$line$piece';
        if (line.isEmpty || measure(next) <= width) {
          line = next;
        } else {
          end(line);
          line = piece;
        }
        // A word that is wider than the column breaks at a letter.
        while (measure(line) > width && line.trimRight().length > 1) {
          var length = line.trimRight().length - 1;
          while (length > 1 && measure(line.substring(0, length)) > width) {
            length--;
          }
          end(line.substring(0, length));
          line = line.substring(length);
        }
      }
      end(line, after: line.endsWith(' ') ? '' : ' ');
    }
  }

  /// The parts between which a line can end: after a space, and after a hyphen
  /// or a slash inside a word.
  static Iterable<String> _pieces(String text) =>
      RegExp(r'[^ \-/]*[\-/]+(?=[^ \d])|[^ ]*? +|[^ ]+$|[^ ]+')
          .allMatches(text)
          .map((match) => match[0]!)
          .where((piece) => piece.isNotEmpty);

  @override
  void paint(pw.Context context) {
    super.paint(context);
    final pdfFont = font.getFont(context);
    context.canvas.setFillColor(color);
    var y = box!.top - size * 1.04;
    for (final (index, line) in _lines.indexed) {
      final isLast = index == _lines.length - 1;
      context.canvas.drawString(
        pdfFont,
        size,
        // A space that holds two words together is an ordinary one for a person
        // who copies or searches the text.
        (isLast ? line.text.trimRight() : line.text).replaceAll('\u00A0', ' '),
        isAtEnd ? box!.right - line.width : box!.left,
        y,
      );
      y -= _lineHeight;
    }
  }
}

/// A picture of text, with the same words under it as invisible text.
class PictureText extends pw.Widget {
  PictureText(
    this.text,
    this.picture, {
    required this.images,
    required this.font,
    required this.size,
  });

  final String text;
  final ForeignPicture picture;

  /// The pictures that the document already has. One that is drawn again, such
  /// as the name of a medication, is stored once.
  final Map<ForeignPicture, PdfImage> images;
  final pw.Font font;
  final double size;

  @override
  void layout(
    pw.Context context,
    pw.BoxConstraints constraints, {
    bool parentUsesSize = false,
  }) => box = PdfRect.fromPoints(
    PdfPoint.zero,
    constraints.constrain(PdfPoint(picture.width, picture.height)),
  );

  @override
  void paint(pw.Context context) {
    super.paint(context);
    context.canvas
      // Text would stay invisible after this one otherwise.
      ..saveContext()
      ..drawImage(
        images[picture] ??= PdfImage(
          context.document,
          image: picture.pixels,
          width: picture.pixelWidth,
          height: picture.pixelHeight,
        ),
        picture.isAtEnd ? box!.right - picture.width : box!.left,
        box!.top - picture.height,
        picture.width,
        picture.height,
      )
      ..drawString(
        font.getFont(context),
        size,
        // The package can write a character of the first plane only.
        String.fromCharCodes(
          text.runes
              .map((rune) => rune == 0x0A ? 0x20 : rune)
              .where((rune) => rune < 0x10000),
        ),
        box!.left,
        box!.top - size,
        mode: PdfTextRenderingMode.invisible,
      )
      ..restoreContext();
  }
}
