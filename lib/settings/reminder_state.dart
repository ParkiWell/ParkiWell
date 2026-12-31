import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../services/medication_reminder_service.dart';
import 'reminders_page.dart';
import 'settings_widgets.dart';

/// Whether medication reminders arrive.
enum ReminderState {
  off('Off'),
  on('On'),

  /// They are on, and the device does not have all of them.
  incomplete('Some missing'),

  /// They are on, and the settings of the device do not let them through.
  blocked('Notifications off');

  const ReminderState(this.label);

  /// [status] is null until the reminders were first set.
  factory ReminderState.of({required bool enabled, ReminderStatus? status}) {
    if (!enabled) return off;
    if (status == null) return on;
    if (status.isBlocked) return blocked;
    return status.isComplete ? on : incomplete;
  }

  final String label;
}

/// What a page needs to say about reminders. [defaultTime] is for a medication
/// without dose times.
typedef Reminders = ({ReminderState state, TimeOfDay defaultTime});

/// Builds with the present state of medication reminders, and again when it
/// changes. The state is null until it was read.
class RemindersBuilder extends StatefulWidget {
  const RemindersBuilder({super.key, required this.builder});

  final Widget Function(BuildContext context, Reminders? reminders) builder;

  @override
  State<RemindersBuilder> createState() => _RemindersBuilderState();
}

class _RemindersBuilderState extends State<RemindersBuilder> {
  final MedicationReminderService _service = MedicationReminderService();
  late final AppLifecycleListener _lifecycle;
  Reminders? _reminders;

  /// Tells when this is on screen again. The page of the reminders, and the one
  /// in Profile, can have changed them in the meantime. It is read through its
  /// notifier, because a dependency would rebuild this on each tab change.
  ValueListenable<TickerModeData>? _tickerMode;

  @override
  void initState() {
    super.initState();
    _service.status.addListener(_read);
    _read();
    _lifecycle = AppLifecycleListener(onResume: _read);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tickerMode = TickerMode.getValuesNotifier(context);
    if (identical(tickerMode, _tickerMode)) return;
    _tickerMode?.removeListener(_onTickerMode);
    _tickerMode = tickerMode..addListener(_onTickerMode);
  }

  void _onTickerMode() {
    if (_tickerMode!.value.enabled) _read();
  }

  @override
  void dispose() {
    _service.status.removeListener(_read);
    _tickerMode?.removeListener(_onTickerMode);
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _read() async {
    final enabled = await _service.remindersEnabled();
    final time = await _service.reminderTime();
    if (!mounted) return;
    final next = (
      state: ReminderState.of(enabled: enabled, status: _service.status.value),
      defaultTime: time,
    );
    if (next != _reminders) setState(() => _reminders = next);
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _reminders);
}

/// The way to the reminders, with their state.
class RemindersRow extends StatelessWidget {
  const RemindersRow({super.key, this.describe});

  /// Says what the state means for the thing on this page.
  final String Function(Reminders reminders)? describe;

  @override
  Widget build(BuildContext context) => RemindersBuilder(
    builder: (context, reminders) => ValueRow(
      title: 'Medication reminders',
      value: reminders?.state.label,
      subtitle: reminders == null ? null : describe?.call(reminders),
      onTap: () => openSettingsPage<void>(context, const RemindersPage()),
    ),
  );
}
