import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

/// Saves the screenshots of integration_test/auth_screens_test.dart into
/// build/screenshots.
///
/// The App Store screens come from tool/store_shots.sh, which photographs the
/// whole simulator with its status bar.
Future<void> main() async {
  await integrationDriver(
    onScreenshot: (name, bytes, [args]) async {
      final file = File('build/screenshots/$name.png');
      await file.create(recursive: true);
      await file.writeAsBytes(bytes);
      return true;
    },
  );
}
