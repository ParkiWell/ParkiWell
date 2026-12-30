import 'package:flutter/widgets.dart';

import '../singleton.dart';
import '../widgets/updates_while_shown.dart';

/// Keeps a screen in step with the health records.
///
/// The store notifies for many reasons. [readRecords] runs only when the
/// records themselves changed, so parsing and sorting stay out of build. A screen
/// that nobody sees reads them once, when it is shown again.
mixin HealthRecordsListener<T extends StatefulWidget> on UpdatesWhileShown<T> {
  final Singleton singleton = Singleton();
  int _version = 0;

  /// Copies what the screen shows into fields. Runs inside setState, except
  /// for the first call from initState.
  void readRecords();

  @override
  void applyUpdate() => readRecords();

  @override
  void initState() {
    super.initState();
    _version = singleton.healthDataVersion;
    readRecords();
    singleton.addListener(_onStoreChanged);
  }

  @override
  void dispose() {
    singleton.removeListener(_onStoreChanged);
    super.dispose();
  }

  void _onStoreChanged() {
    if (!mounted || singleton.healthDataVersion == _version) return;
    _version = singleton.healthDataVersion;
    updateWhenShown();
  }
}
