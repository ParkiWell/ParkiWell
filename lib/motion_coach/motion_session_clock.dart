import 'package:flutter/material.dart';

import 'motion_session_gauge.dart';

/// Moves the ring by time instead of by movement: it closes during the
/// countdown, empties over a rest, and closes once more at the end.
class MotionSessionClock {
  MotionSessionClock(TickerProvider vsync)
    : _time = AnimationController(vsync: vsync) {
    _time.addListener(_show);
  }

  final AnimationController _time;
  final ValueNotifier<MotionGauge> gauge = ValueNotifier<MotionGauge>(
    MotionGauge.idle,
  );

  void clear() => _time.value = 0;

  /// Closes the ring over [duration], or at once when [still].
  void close(Duration duration, {required bool still}) {
    if (still) {
      _time.value = 1;
      return;
    }
    _time
      ..duration = duration
      ..forward(from: 0);
  }

  /// Shows [left] of [total] seconds and runs on for one more second. The
  /// caller reports again when that second is over.
  void drain(double left, double total, {required bool still}) {
    if (left <= 0 || total <= 0) {
      clear();
      return;
    }
    _time.value = left / total;
    if (still) return;
    _time.animateTo(
      ((left - 1) / total).clamp(0.0, 1.0),
      duration: const Duration(seconds: 1),
    );
  }

  void _show() => gauge.value = MotionGauge(
    progress: _time.value,
    guide: 0,
    reached: false,
    isTracking: true,
  );

  void dispose() {
    _time.dispose();
    gauge.dispose();
  }
}
