import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show RichText;
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/theme/app_theme.dart';

/// Loads the typeface of the app. The default test font draws every letter as
/// a full square, which says nothing about whether real words fit.
Future<void> loadAppFont() async {
  final loader = FontLoader(kAppFontFamily);
  for (final file in Directory('assets/fonts').listSync().whereType<File>()) {
    if (!file.path.endsWith('.ttf')) continue;
    loader.addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
  }
  await loader.load();
}

/// Expects that the text which holds [words] is on the screen with every line
/// inside its box. It needs [loadAppFont].
void expectWhole(WidgetTester tester, String words, {String? reason}) {
  final Finder text = find.textContaining(words);
  expect(text.hitTestable(), findsOneWidget, reason: reason);
  final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
    find.descendant(of: text, matching: find.byType(RichText)),
  );
  expect(
    paragraph.getMinIntrinsicHeight(paragraph.size.width),
    lessThanOrEqualTo(paragraph.size.height + 0.5),
    reason: reason,
  );
}
