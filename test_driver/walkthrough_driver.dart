import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

/// Saves screenshots taken by integration_test/ui_walkthrough_test.dart.
///
/// The output directory comes from the WALK_OUT environment variable and
/// defaults to build/ui-walkthrough/.
Future<void> main() async {
  final outDir = Platform.environment['WALK_OUT'] ?? 'build/ui-walkthrough';
  await integrationDriver(
    onScreenshot: (name, bytes, [args]) async {
      final file = File('$outDir/$name.png');
      await file.create(recursive: true);
      await file.writeAsBytes(bytes);
      return true;
    },
  );
}
