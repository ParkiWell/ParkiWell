import 'dart:async';

import 'package:flutter/material.dart';

import '../Manage/dose_history_screen.dart';
import '../services/medication_reminder_service.dart';
import '../services/today_plan.dart';
import '../settings/reminders_page.dart';
import '../settings/settings_widgets.dart' show openSettingsPage;
import '../utils/date_words.dart';
import '../utils/haptic_utils.dart';
import '../utils/words.dart';
import '../widgets/app_page.dart';

/// Stands under the medication card for a person who put medications first: the
/// doses still to come today, the dose history, and the reminders.
class MedicationRows extends StatefulWidget {
  const MedicationRows({super.key, required this.later});

  /// The doses of today that are not due yet.
  final List<PlannedDose> later;

  @override
  State<MedicationRows> createState() => _MedicationRowsState();
}

class _MedicationRowsState extends State<MedicationRows> {
  final _reminders = MedicationReminderService();

  /// Null until the setting was read.
  bool? _isOn;

  @override
  void initState() {
    super.initState();
    _reminders.status.addListener(_read);
    unawaited(_read());
  }

  @override
  void dispose() {
    _reminders.status.removeListener(_read);
    super.dispose();
  }

  Future<void> _read() async {
    final isOn = await _reminders.remindersEnabled();
    if (mounted) setState(() => _isOn = isOn);
  }

  Future<void> _openReminders() async {
    HapticUtils.lightImpact();
    await openSettingsPage<void>(context, const RemindersPage());
    if (mounted) await _read();
  }

  void _openHistory() {
    HapticUtils.lightImpact();
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const DoseHistoryScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final isOn = _isOn;
    final times = {
      for (final dose in widget.later) clockTime(context, dose.slot!),
    };
    return GroupedSection(
      children: [
        GroupedRow(
          title: 'Later today',
          subtitle: times.isEmpty
              ? 'No more doses scheduled'
              : joinWords([...times]),
        ),
        GroupedRow(title: 'Dose history', onTap: _openHistory),
        GroupedRow(
          title: 'Medication reminders',
          value: isOn == null
              ? null
              : describeReminders(
                  enabled: isOn,
                  allowed: !(_reminders.status.value?.isBlocked ?? false),
                ),
          onTap: () => unawaited(_openReminders()),
        ),
      ],
    );
  }
}
