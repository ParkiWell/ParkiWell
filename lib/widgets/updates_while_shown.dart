import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Holds back the updates of a page that nobody sees, and applies them once when
/// the page is on screen again.
///
/// A hidden tab and a page under another page stay in memory, and each of them
/// listens to the store. Without this, one save would read the records and
/// rebuild the widgets of all of them before the save can finish.
///
/// Call [updateWhenShown] in place of `setState`, and read what the page shows in
/// [applyUpdate]. A page under a sheet or a dialog counts as shown.
mixin UpdatesWhileShown<T extends StatefulWidget> on State<T> {
  /// The tab shell and the navigator stop the tickers of what they hide. The
  /// value is read through its notifier, because a dependency on [TickerMode]
  /// would rebuild the page on each tab change.
  ValueListenable<TickerModeData>? _tickerMode;
  bool _isBehind = false;

  bool get _isShown => _tickerMode?.value.enabled ?? true;

  /// Reads what the page shows. It runs inside `setState`.
  void applyUpdate();

  /// Applies an update now, or as soon as the page is shown.
  void updateWhenShown() {
    if (!mounted) return;
    if (_isShown) {
      _isBehind = false;
      setState(applyUpdate);
    } else {
      _isBehind = true;
    }
  }

  /// Runs when another tab or another page covers this one.
  void onHidden() {}

  void _onTickerMode() {
    if (!_isShown) return onHidden();
    if (_isBehind) updateWhenShown();
  }

  void _listen() {
    final tickerMode = TickerMode.getValuesNotifier(context);
    if (identical(tickerMode, _tickerMode)) return;
    _tickerMode?.removeListener(_onTickerMode);
    _tickerMode = tickerMode..addListener(_onTickerMode);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _listen();
  }

  // A page that moves in the tree can have another ticker mode above it.
  @override
  void activate() {
    super.activate();
    _listen();
    _onTickerMode();
  }

  @override
  void dispose() {
    _tickerMode?.removeListener(_onTickerMode);
    super.dispose();
  }
}
