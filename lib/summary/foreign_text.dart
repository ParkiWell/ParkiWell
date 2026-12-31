/// Pictures of text that the font of the document cannot show, such as emoji,
/// Cyrillic, or Chinese.
///
/// The system has the fonts for these, and only the interface can draw with
/// them. The document shows the picture and carries the same words as text, so
/// they can be read aloud, and copied like the rest.
library;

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

typedef ForeignPicture = ({
  Uint8List pixels,
  int pixelWidth,
  int pixelHeight,
  double width,
  double height,

  /// Whether it belongs at the right edge, as for Arabic.
  bool isAtEnd,
});

/// Pixels for each point. The first is enough for a sharp print. Many notes in
/// another script would then need more memory than an old phone has, so the
/// pictures get smaller down to the second, which is still easy to read.
const double _finest = 4;
const double _coarsest = 2;

/// Memory for the pictures of one document, in bytes.
const int _budget = 48 << 20;

final RegExp _rightToLeft = RegExp(
  '^[^A-Za-z\u00C0-\u0590\u0900-\uD7FF]*'
  '[\u0590-\u08FF\uFB1D-\uFDFF\uFE70-\uFEFC]',
);

/// Draws each of [texts] once. [fallback] names more fonts, for a place without
/// the ones of a phone.
Future<Map<ForeignKey, ForeignPicture>> drawForeignTexts(
  Iterable<ForeignKey> texts, {
  List<String> fallback = const [],
}) async {
  final paragraphs = {
    for (final key in texts.toSet()) key: _paragraphOf(key, fallback),
  };
  final area = paragraphs.entries.fold(
    0.0,
    (sum, item) => sum + item.value.longestLine * item.value.height,
  );
  final scale = area == 0
      ? _finest
      : math.sqrt(_budget / (4 * area)).clamp(_coarsest, _finest);

  final pictures = <ForeignKey, ForeignPicture>{};
  for (final MapEntry(:key, value: paragraph) in paragraphs.entries) {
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
    pictures[key] = (
      pixels: data!.buffer.asUint8List(),
      pixelWidth: pixelWidth,
      pixelHeight: pixelHeight,
      width: pixelWidth / scale,
      height: pixelHeight / scale,
      isAtEnd: isAtEnd,
    );
    image.dispose();
    picture.dispose();
    paragraph.dispose();
  }
  return pictures;
}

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
