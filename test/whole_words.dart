import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// The words on the screen that a line break splits, such as "Introductio/n".
/// Load the real font first, or every word is as wide as its squares.
List<String> splitWords(WidgetTester tester) => [
  for (final paragraph in tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  ))
    ..._splitIn(paragraph),
];

Iterable<String> _splitIn(RenderParagraph paragraph) sync* {
  final text = paragraph.text.toPlainText();
  // A line may also end after a hyphen, a slash, or a dash. A no-break space
  // belongs to its word.
  for (final word in RegExp(r'(?:[^\s\-/–\u200B]|\u00A0)+').allMatches(text)) {
    final lines = paragraph
        .getBoxesForSelection(
          TextSelection(baseOffset: word.start, extentOffset: word.end),
        )
        .map((box) => box.top.round())
        .toSet();
    if (lines.length > 1) yield '${word[0]} in "$text"';
  }
}
