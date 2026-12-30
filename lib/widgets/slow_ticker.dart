import 'dart:async';

/// Calls back about 30 times a second, for a picture that changes no faster.
///
/// A [Ticker] asks for every frame of the display, up to 120 a second, even
/// when most of them look the same. This one asks for none by itself. A frame
/// is drawn only when the callback changes something.
///
/// It knows nothing about the widget it serves. Call [run] from
/// `didChangeDependencies` with `TickerMode.valuesOf(context).enabled` as part
/// of the condition, so that it stops while another page covers the widget.
class SlowTicker {
  SlowTicker(this._onTick);

  static const Duration interval = Duration(milliseconds: 33);

  /// Receives the time that has passed while running.
  final void Function(Duration elapsed) _onTick;
  Timer? _timer;
  Duration _before = Duration.zero;

  bool get isRunning => _timer != null;

  /// Starts or stops. The elapsed time stands still while stopped.
  void run(bool shouldRun) {
    if (shouldRun == isRunning) return;
    final Timer? timer = _timer;
    if (timer != null) {
      _before += interval * timer.tick;
      timer.cancel();
      _timer = null;
      return;
    }
    _timer = Timer.periodic(
      interval,
      // The tick also counts the calls that a busy moment has skipped, so the
      // motion keeps its speed.
      (Timer timer) => _onTick(_before + interval * timer.tick),
    );
  }

  /// Begins again at zero, as when the content changes.
  void restart() {
    final bool wasRunning = isRunning;
    dispose();
    _before = Duration.zero;
    run(wasRunning);
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
  }
}
