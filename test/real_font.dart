import 'dart:io';

import 'package:flutter/services.dart';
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
