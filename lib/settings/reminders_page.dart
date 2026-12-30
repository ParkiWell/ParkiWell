import 'package:app_settings/app_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../services/medication_reminder_service.dart';
import '../services/record_rows.dart';
import '../singleton.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../utils/date_words.dart';
import '../utils/words.dart';
import '../widgets/app_page.dart';
import '../widgets/empty_state.dart';
import 'reminder_time_sheet.dart';
import 'settings_widgets.dart';

typedef _ReminderSlot = ({String name, int weekday, TimeOfDay time});

/// Whether the device lets ParkiWell show notifications. This only reads the
/// setting and never prompts. A platform that cannot answer counts as
/// allowed, so no false alarm appears.
Future<bool> notificationsAllowed() async {
  try {
    final plugin = FlutterLocalNotificationsPlugin();
    final android = plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android != null) return await android.areNotificationsEnabled() ?? true;
    final ios = plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    if (ios != null) return (await ios.checkPermissions())?.isEnabled ?? true;
  } catch (_) {
    // The plugin is absent on this platform.
  }
  return true;
}

/// The state of the reminders in one word, for the settings list.
String describeReminders({required bool enabled, required bool allowed}) =>
    !enabled
    ? 'Off'
    : !allowed
    ? 'Blocked'
    : MedicationReminderService().status.value?.isComplete ?? true
    ? 'On'
    : 'Incomplete';

/// Turns medication reminders on and sets the time for medications that
/// have none of their own.
class RemindersPage extends StatefulWidget {
  /// Replaced in tests, where no notification plugin exists.
  final Future<bool> Function() readPermission;
  final Future<bool> Function()? requestPermission;

  const RemindersPage({
    super.key,
    this.readPermission = notificationsAllowed,
    this.requestPermission,
  });

  @override
  State<RemindersPage> createState() => _RemindersPageState();
}

class _RemindersPageState extends State<RemindersPage> {
  final _singleton = Singleton();
  final _reminders = MedicationReminderService();
  late final AppLifecycleListener _lifecycle;

  bool _loaded = false;
  bool _enabled = false;
  bool _allowed = true;
  bool _exact = true;
  bool _hidesNames = false;
  TimeOfDay _time = const TimeOfDay(hour: 9, minute: 0);

  /// True after a request that the device refused. Coming back from system
  /// settings with the permission granted then finishes the request.
  bool _wanted = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refresh);
    _reminders.status.addListener(_showStatus);
    _refresh();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _reminders.status.removeListener(_showStatus);
    super.dispose();
  }

  void _showStatus() => setState(() {});

  Future<void> _refresh() async {
    final enabled = await _reminders.remindersEnabled();
    final time = await _reminders.reminderTime();
    final hidesNames = await _reminders.hidesNames();
    if (!mounted) return;
    // The saved choice shows at once. The device answers the two questions
    // below through a plugin, which can take longer.
    setState(() {
      _loaded = true;
      _enabled = enabled;
      _time = time;
      _hidesNames = hidesNames;
    });
    final allowed = await widget.readPermission();
    final exact = await _reminders.exactRemindersAvailable();
    if (!mounted) return;
    setState(() {
      _allowed = allowed;
      _exact = exact;
    });
    if (_wanted && allowed && !_enabled) {
      await _apply(true);
    } else {
      // Reminders made while notifications were off may be missing.
      await _reminders.refresh(_singleton.schedule);
    }
  }

  Future<void> _toggle(bool value) async {
    if (value) {
      final request = widget.requestPermission ?? _reminders.requestPermission;
      final granted = await request();
      if (!mounted) return;
      if (!granted) {
        HapticUtils.error();
        setState(() {
          _wanted = true;
          _allowed = false;
        });
        return;
      }
    }
    await _apply(value);
  }

  Future<void> _apply(bool value) async {
    await _reminders.setRemindersEnabled(value);
    await _reminders.syncFromSchedule(_singleton.schedule);
    if (!mounted) return;
    if (value) HapticUtils.success();
    setState(() {
      _wanted = false;
      _enabled = value;
      _allowed = _allowed || value;
    });
  }

  Future<void> _pickTime() async {
    final picked = await showReminderTimeSheet(context, _time);
    if (picked == null) return;
    await _reminders.setReminderTime(picked);
    await _reminders.syncFromSchedule(_singleton.schedule);
    if (!mounted) return;
    HapticUtils.mediumImpact();
    setState(() => _time = picked);
  }

  Future<void> _changeHidesNames(bool value) async {
    setState(() => _hidesNames = value);
    await _reminders.setHidesNames(value);
    await _reminders.syncFromSchedule(_singleton.schedule);
  }

  void _openNotificationSettings() =>
      AppSettings.openAppSettings(type: AppSettingsType.notification);

  void _openAlarmSettings() =>
      AppSettings.openAppSettings(type: AppSettingsType.alarm);

  /// The medication and time of the next reminder.
  String _nextReminder(List<_ReminderSlot> slots, DateTime now) {
    if (slots.isEmpty) return 'No doses scheduled';
    final next = slots.first;
    final names = {
      for (final slot in slots)
        if (slot.weekday == next.weekday && slot.time == next.time) slot.name,
    }.toList()..sort();
    final passedToday =
        next.time.hour * 60 + next.time.minute <= now.hour * 60 + now.minute;
    var days = (next.weekday - now.weekday) % 7;
    if (days == 0 && passedToday) days = 7;
    final day = DateTime(now.year, now.month, now.day + days);
    return '${names.join(', ')}\n${sentence(relativeDay(day, now))} at '
        '${next.time.format(context)}';
  }

  static const int _maximumListed = 5;

  /// Which reminders the device does not have, and why.
  Widget _incompleteNotice(ReminderStatus status) {
    final missing = status.notSet;
    final rest = missing.length - _maximumListed;
    return SettingsNotice(
      title: missing.length == status.planned
          ? "Your reminders couldn't be set"
          : "${counted(missing.length, 'reminder')} couldn't be set",
      body: [
        status.exceedsLimit
            ? 'This device can hold up to '
                  '${MedicationReminderService.maxScheduledReminders} '
                  'medication reminders. These have none:'
            : "The device didn't accept "
                  '${missing.length == 1 ? 'this reminder' : 'these reminders'}:',
        for (final reminder in missing.take(_maximumListed))
          '${reminder.names.join(', ')}, '
              '${reminder.weekday == null ? 'every day' : _weekdays[reminder.weekday! - 1]} '
              'at ${reminder.time.format(context)}',
        if (rest > 0) 'And $rest more',
      ].join('\n'),
      actionLabel: status.exceedsLimit ? null : 'Try again',
      onAction: () => _reminders.syncFromSchedule(_singleton.schedule),
    );
  }

  static const List<String> _weekdays = [
    'Mondays',
    'Tuesdays',
    'Wednesdays',
    'Thursdays',
    'Fridays',
    'Saturdays',
    'Sundays',
  ];

  int get _usingDefaultTime => _singleton.schedule
      .where(
        (entry) => MedicationReminderService.doseTimesFromText(
          MedicationRow(entry).times,
        ).isEmpty,
      )
      .length;

  @override
  Widget build(BuildContext context) {
    final blocked = _wanted || (_enabled && !_allowed);
    final now = DateTime.now();
    final slots = MedicationReminderService.planReminderSlots(
      _singleton.schedule,
      _time,
      now,
    );
    final status = _enabled && !blocked ? _reminders.status.value : null;
    final hasMedications = _singleton.schedule.isNotEmpty;

    return AppPage(
      title: 'Medication reminders',
      body: !_loaded
          ? const SizedBox.expand()
          : SettingsScroll(
              children: [
                if (blocked) ...[
                  SettingsNotice(
                    title: 'Notifications are turned off',
                    body:
                        'To receive reminders, allow notifications for '
                        'ParkiWell in your device settings.',
                    actionLabel: 'Open device settings',
                    onAction: _openNotificationSettings,
                  ),
                  const SizedBox(height: AppSpace.tight),
                ],
                GroupedSection(
                  children: [
                    SwitchRow(
                      title: 'Medication reminders',
                      subtitle:
                          'Receive notifications at the times in your '
                          'medication schedule.',
                      value: _enabled,
                      onChanged: _toggle,
                    ),
                    if (_enabled && !blocked && hasMedications)
                      MergeSemantics(
                        child: GroupedRow(
                          title: 'Next reminder',
                          subtitle: _nextReminder(slots, now),
                        ),
                      ),
                    if (status != null &&
                        status.isComplete &&
                        status.planned > 0)
                      const MergeSemantics(
                        child: GroupedRow(
                          title: 'All reminders are set',
                          subtitle:
                              'Every dose time in your schedule has a '
                              'reminder.',
                        ),
                      ),
                    if (_enabled)
                      ValueRow(
                        title: 'Default time',
                        value: _time.format(context),
                        subtitle: _defaultTimeNote(hasMedications),
                        onTap: _pickTime,
                      ),
                  ],
                ),
                if (_enabled && !_exact && !blocked) ...[
                  const SizedBox(height: AppSpace.tight),
                  SettingsNotice(
                    title: 'Reminders may be a few minutes late',
                    body:
                        'Exact alarms are turned off for ParkiWell on this '
                        'device.',
                    actionLabel: 'Allow exact alarms',
                    onAction: _openAlarmSettings,
                  ),
                ],
                if (status != null && !status.isComplete) ...[
                  const SizedBox(height: AppSpace.tight),
                  _incompleteNotice(status),
                ],
                if (_enabled) ...[
                  const SizedBox(height: AppSpace.section),
                  GroupedSection(
                    header: 'Privacy',
                    children: [
                      SwitchRow(
                        title: 'Hide medication names',
                        subtitle: _hidesNames
                            ? 'Reminders say "Scheduled medication" instead of '
                                  'the name.'
                            : 'Reminders show medication names, which other '
                                  'people may see on your screen.',
                        value: _hidesNames,
                        onChanged: _changeHidesNames,
                      ),
                    ],
                  ),
                ],
                if (!hasMedications) ...[
                  const SizedBox(height: AppSpace.section),
                  EmptyState(
                    title: 'No medications added',
                    body:
                        'Add a medication and its schedule to receive '
                        'reminders.',
                    actionLabel: 'Add a medication',
                    onAction: () async {
                      await Navigator.pushNamed(context, '/editScheduleScreen');
                      if (mounted) setState(() {});
                    },
                  ),
                ],
              ],
            ),
    );
  }

  /// Which medications the default time applies to.
  String _defaultTimeNote(bool hasMedications) {
    final count = _usingDefaultTime;
    if (!hasMedications) return 'For medications without a dose time.';
    if (count == 0) {
      return 'Not in use, because every medication has its own dose times.';
    }
    return 'Used for ${counted(count, 'medication')} without a dose time.';
  }
}
