import 'package:parkiwell/main.dart' as app;

import 'sample_records.dart';

/// Runs the app with five weeks of sample records, for trying it out.
///
///     flutter run -t tool/demo_app.dart
///
/// Records go in only when the device has no profile, so nothing that
/// someone entered is replaced. Delete the app to start again.
Future<void> main() async {
  final bool isNew = await openSampleProfile(
    allowsBackend: const bool.fromEnvironment('DEMO_WITH_BACKEND'),
  );
  app.main();
  // Reading the exercise videos takes a few seconds, so the app opens first.
  if (isNew) await addSampleMotionReports();
}
