import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../services/medication_reminder_service.dart';
import '../settings/reminders_page.dart';
import '../settings/settings_widgets.dart' show openSettingsPage;
import '../utils/haptic_utils.dart';
import '../widgets/app_page.dart';

/// Whether medication reminders arrive.
enum ReminderState {
  off('Off'),
  on('On'),

  /// They are on, and the settings of the device do not let them through.
  blocked('Blocked');

  const ReminderState(this.label);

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
      state: !enabled
          ? ReminderState.off
          : _service.status.value?.isBlocked ?? false
          ? ReminderState.blocked
          : ReminderState.on,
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
    builder: (context, reminders) => GroupedRow(
      title: 'Medication reminders',
      value: reminders?.state.label,
      subtitle: reminders == null ? null : describe?.call(reminders),
      onTap: () => openReminders(context),
    ),
  );
}

Future<void> openReminders(BuildContext context) {
  HapticUtils.lightImpact();
  return openSettingsPage<void>(context, const RemindersPage());
}
