import 'dart:async';

import 'package:flutter/material.dart';

/// The current time, announced once at the start of every minute.
///
/// Texts such as "in 40 minutes" listen to it directly, so a new minute
/// rebuilds those texts and not the page around them.
class HomeClock extends ValueNotifier<DateTime> {
  HomeClock([this._read = DateTime.now]) : super(_read()) {
    // The timer does not run while the app is in the background, so the
    // time is read again when the person returns.
    _lifecycle = AppLifecycleListener(onResume: refresh);
    _scheduleNext();
  }

  final DateTime Function() _read;
  late final AppLifecycleListener _lifecycle;
  Timer? _timer;

  /// The exact current time. [value] is up to a minute old.
  DateTime now() => _read();

  void refresh() {
    value = _read();
    _scheduleNext();
  }

  void _scheduleNext() {
    _timer?.cancel();
    final now = _read();
    final elapsed = Duration(
      seconds: now.second,
      milliseconds: now.millisecond,
    );
    _timer = Timer(const Duration(minutes: 1) - elapsed, refresh);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }
}

/// A text that depends on the minute. It rebuilds only when the words
/// change.
class ClockText extends StatefulWidget {
  final HomeClock clock;
  final String Function(BuildContext context, DateTime now) text;
  final TextStyle? style;

  const ClockText({
    super.key,
    required this.clock,
    required this.text,
    this.style,
  });

  @override
  State<ClockText> createState() => _ClockTextState();
}

class _ClockTextState extends State<ClockText> {
  String _shown = '';

  @override
  void initState() {
    super.initState();
    widget.clock.addListener(_onMinute);
  }

  @override
  void didUpdateWidget(ClockText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.clock == widget.clock) return;
    oldWidget.clock.removeListener(_onMinute);
    widget.clock.addListener(_onMinute);
  }

  @override
  void dispose() {
    widget.clock.removeListener(_onMinute);
    super.dispose();
  }

  void _onMinute() {
    if (widget.text(context, widget.clock.value) != _shown) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    _shown = widget.text(context, widget.clock.value);
    return Text(_shown, style: widget.style);
  }
}

/// A time of day in the format the device uses, such as "8:00 AM".
String clockTime(BuildContext context, DateTime time) =>
    TimeOfDay.fromDateTime(time).format(context);

const List<String> weekdayNames = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];
