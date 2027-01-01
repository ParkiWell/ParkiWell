/// Pictures of text that the font of the document cannot show, such as emoji,
/// Cyrillic, or Chinese.
///
/// The system has the fonts for these, and only the interface can draw with
/// them. The document shows the picture and carries the same words as text, so
/// they can be read aloud, and copied like the rest.
library;

import 'dart:io' show ZLibCodec;
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../theme/app_theme.dart' show kAppFontFamily;

/// One text at one width, in points. [color] is 32 bits, as in `dart:ui`.
typedef ForeignKey = ({
  String text,
  double width,
  double size,
  bool isStrong,
  int color,
});

/// A drawn text in the form in which a PDF stores it. Its data moves to the
/// isolate that makes the document without a copy, so it can be read there once.
typedef ForeignPicture = ({
  /// How much of each pixel the letters cover, compressed.
  TransferableTypedData shape,

  /// The compressed colors of the pixels. Null when all letters have the color
  /// of the [ForeignKey], which is everything but emoji.
  TransferableTypedData? colors,
  int color,
  int pixelWidth,
  int pixelHeight,
  double width,
  double height,

  /// Whether it belongs at the right edge, as for Arabic.
  bool isAtEnd,
});

/// Pixels for each point. The first is enough for a sharp print. A document with
/// many letters would then be too large to send, so its pictures get coarser down
/// to the second, which is still easy to read.
const double _finest = 4;
const double _coarsest = 2;

/// How many letters a document can have before its pictures get coarser.
const int _sharpLetters = 20000;

/// How many letters of notes a document shows as pictures. They are as coarse as
/// they can be then. The pictures of a longer report would need more memory than
/// an older phone gives to an app.
const int mostPictureLetters = 80000;

final RegExp _written = RegExp(
  '^[\n\u0020-\u024F\u1E00-\u1EFF\u2007-\u2052\u20A0-\u20BF\u2122\u2212'
  '\u2248\u2264\u2265]*\$',
);

/// Whether [text] has a letter or a sign that the font of the document lacks.
///
/// The words of the document are chosen before its font is loaded, so this knows
/// the scripts of the font and not each of its characters.
bool isForeign(String text) => !_written.hasMatch(text);

final RegExp _rightToLeft = RegExp(
  '^[^A-Za-z\u00C0-\u0590\u0900-\uD7FF]*'
  '[\u0590-\u08FF\uFB1D-\uFDFF\uFE70-\uFEFC]',
);

/// Draws each of [texts] once. [fallback] names more fonts, for a place without
/// the ones of a phone.
///
/// The pixels of a picture are compressed before the next one is drawn. All of
/// them together need about 30 times as much memory as the compressed ones.
Future<Map<ForeignKey, ForeignPicture>> drawForeignTexts(
  Iterable<ForeignKey> texts, {
  List<String> fallback = const [],
}) async {
  final keys = texts.toSet();
  final letters = keys.fold(0, (sum, key) => sum + key.text.length);
  final scale = letters <= _sharpLetters
      ? _finest
      : math.max(_coarsest, _finest * math.sqrt(_sharpLetters / letters));
  return {for (final key in keys) key: await _draw(key, scale, fallback)};
}

Future<ForeignPicture> _draw(
  ForeignKey key,
  double scale,
  List<String> fallback,
) async {
  final paragraph = _paragraphOf(key, fallback);
  final isAtEnd = _rightToLeft.hasMatch(key.text);
  // Only the part of the column that has letters.
  final width = math.min(key.width, paragraph.longestLine.ceilToDouble() + 1);
  final pixelWidth = math.max(1, (width * scale).ceil());
  final pixelHeight = math.max(1, (paragraph.height * scale).ceil());
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder)
    ..scale(scale)
    ..drawParagraph(paragraph, ui.Offset(isAtEnd ? width - key.width : 0, 0));
  final picture = recorder.endRecording();
  final image = await picture.toImage(pixelWidth, pixelHeight);
  final data = await image.toByteData(
    format: ui.ImageByteFormat.rawStraightRgba,
  );
  image.dispose();
  picture.dispose();
  paragraph.dispose();
  final (:shape, :colors) = _split(
    data!.buffer.asUint8List(),
    pixelWidth,
    pixelHeight,
    key.color,
  );
  return (
    shape: shape,
    colors: colors,
    color: key.color,
    pixelWidth: pixelWidth,
    pixelHeight: pixelHeight,
    width: pixelWidth / scale,
    height: pixelHeight / scale,
    isAtEnd: isAtEnd,
  );
}

/// Splits [pixels] of four bytes into shape and colors, which a PDF stores apart,
/// and compresses both. The letters have the [color] of the text.
///
/// The shape has 16 steps, two pixels in a byte. Letters look the same with it,
/// and it needs a third less room than one with 256 steps.
({TransferableTypedData shape, TransferableTypedData? colors}) _split(
  Uint8List pixels,
  int width,
  int height,
  int color,
) {
  final own = [color >> 16 & 0xFF, color >> 8 & 0xFF, color & 0xFF];
  // The renderer rounds the color of a pixel that is hardly covered. The
  // difference grows as the cover gets less.
  bool isOwn(int index, int part, int alpha) =>
      (pixels[index + part] - own[part]).abs() * alpha <= 2 * 255;

  final rowLength = (width + 1) ~/ 2;
  final shape = Uint8List(rowLength * height);
  var hasColors = false;
  var index = 0;
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++, index += 4) {
      final alpha = pixels[index + 3];
      if (alpha == 0) continue;
      final step = (alpha + 8) ~/ 17;
      shape[y * rowLength + (x >> 1)] |= x.isEven ? step << 4 : step;
      hasColors =
          hasColors ||
          !isOwn(index, 0, alpha) ||
          !isOwn(index, 1, alpha) ||
          !isOwn(index, 2, alpha);
    }
  }
  if (!hasColors) return (shape: _packed(shape), colors: null);

  final colors = Uint8List(width * height * 3);
  for (var i = 0; i < colors.length; i++) {
    final index = i ~/ 3 * 4;
    final part = i % 3;
    colors[i] = isOwn(index, part, pixels[index + 3])
        ? own[part]
        : pixels[index + part];
  }
  return (shape: _packed(shape), colors: _packed(colors));
}

/// An encoder with the usual settings takes 256 KB, and this one 32 KB. The memory
/// is free only after a garbage collection, which does not know how much it is, so
/// a document of many pages and pictures would hold a lot of it.
final ZLibCodec _codec = ZLibCodec(windowBits: 12, memLevel: 5);

/// [bytes] in the compressed form of a PDF.
Uint8List deflated(List<int> bytes) => Uint8List.fromList(_codec.encode(bytes));

TransferableTypedData _packed(Uint8List bytes) =>
    TransferableTypedData.fromList([deflated(bytes)]);

ui.Paragraph _paragraphOf(ForeignKey key, List<String> fallback) {
  final weight = key.isStrong ? ui.FontWeight.w600 : ui.FontWeight.w400;
  final builder =
      ui.ParagraphBuilder(
          ui.ParagraphStyle(
            fontSize: key.size,
            height: 1.38,
            textDirection: _rightToLeft.hasMatch(key.text)
                ? ui.TextDirection.rtl
                : ui.TextDirection.ltr,
          ),
        )
        ..pushStyle(
          ui.TextStyle(
            color: ui.Color(key.color),
            fontFamily: kAppFontFamily,
            fontFamilyFallback: fallback,
            fontSize: key.size,
            fontWeight: weight,
          ),
        )
        ..addText(key.text);
  return builder.build()..layout(ui.ParagraphConstraints(width: key.width));
}
