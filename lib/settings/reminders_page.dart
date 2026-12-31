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
import '../widgets/date_time_controls.dart';
import '../widgets/empty_state.dart';
import '../widgets/page_scroll.dart' show bringIntoView;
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

/// Says that the settings of the device hold the reminders back, and leads
/// there.
class BlockedRemindersNotice extends StatelessWidget {
  const BlockedRemindersNotice({super.key});

  static const String title = 'Notifications are turned off';
  static const String text =
      'To get medication reminders, allow notifications for ParkiWell in '
      'your device settings.';

  static void openDeviceSettings() =>
      AppSettings.openAppSettings(type: AppSettingsType.notification);

  @override
  Widget build(BuildContext context) => const SettingsNotice(
    title: title,
    body: text,
    actionLabel: 'Open device settings',
    onAction: openDeviceSettings,
  );
}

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
  final GlobalKey _refusedKey = GlobalKey();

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
        bringIntoView(() => _refusedKey.currentContext);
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
    final picked = await showParkiWellTimePicker(
      context: context,
      initialTime: _time,
      title: 'Default reminder time',
    );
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

  void _openAlarmSettings() =>
      AppSettings.openAppSettings(type: AppSettingsType.alarm);

  /// The medication and time of the next reminder.
  String _nextReminder(List<_ReminderSlot> slots, DateTime now) {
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
        '${timeOfDayText(context, next.time)}';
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
            ? 'This device can schedule up to '
                  '${MedicationReminderService.maxScheduledReminders} '
                  "medication reminders at a time. These couldn't be added:"
            : "This device couldn't schedule "
                  '${missing.length == 1 ? 'this reminder' : 'these reminders'}:',
        for (final reminder in missing.take(_maximumListed))
          '${reminder.names.join(', ')}, '
              '${reminder.weekday == null ? 'every day' : _weekdays[reminder.weekday! - 1]} '
              'at ${timeOfDayText(context, reminder.time)}',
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

  /// How many medications have scheduled days without a time. One that is
  /// stopped or taken as needed has no reminder.
  int get _usingDefaultTime =>
      _singleton.schedule.map(MedicationRow.new).where((row) {
        return !row.isStopped &&
            !row.isAsNeeded &&
            MedicationReminderService.doseTimesFromText(row.times).isEmpty;
      }).length;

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
    final rows = _singleton.schedule.map(MedicationRow.new);

    return AppPage(
      title: 'Medication reminders',
      body: !_loaded
          ? const SizedBox.expand()
          : SettingsScroll(
              children: [
                if (blocked && !_wanted) ...const [
                  BlockedRemindersNotice(),
                  SizedBox(height: AppSpace.tight),
                ],
                // A row that depends on the switch stays in its place without
                // it, so nothing appears under a finger.
                GroupedSection(
                  children: [
                    SwitchRow(
                      title: 'Remind me about my medications',
                      subtitle:
                          "You'll get a notification at each scheduled time.",
                      value: _enabled,
                      onChanged: _toggle,
                    ),
                    ValueRow(
                      title: 'Default reminder time',
                      value: timeOfDayText(context, _time),
                      subtitle: _defaultTimeNote(rows),
                      onTap: _pickTime,
                    ),
                    MergeSemantics(
                      child: GroupedRow(
                        title: 'Next reminder',
                        subtitle: blocked
                            ? 'None while notifications are off'
                            : !_enabled
                            ? 'None while reminders are off'
                            : slots.isEmpty
                            ? _noReminderText(rows)
                            : _nextReminder(slots, now),
                      ),
                    ),
                  ],
                ),
                // The answer to a tap on the switch comes below it, so the
                // switch stays under the finger.
                if (_wanted) ...[
                  const SizedBox(height: AppSpace.tight),
                  BlockedRemindersNotice(key: _refusedKey),
                ],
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
                const SizedBox(height: AppSpace.section),
                GroupedSection(
                  header: 'Privacy',
                  children: [
                    SwitchRow(
                      title: 'Hide medication names',
                      subtitle: _hidesNames
                          ? "Reminders won't show the names of your "
                                'medications.'
                          : 'Reminders show medication names, so other people '
                                'may see them on your screen.',
                      value: _hidesNames,
                      onChanged: _changeHidesNames,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.section),
                const GroupedSection(
                  header: 'Good to know',
                  children: [
                    GroupedRow(
                      title:
                          "You'll get a reminder even if you've recorded the "
                          'dose',
                      subtitle:
                          "If you're not sure whether you took a dose, check "
                          'your records in ParkiWell first.',
                    ),
                  ],
                ),
                if (rows.isEmpty) ...[
                  const SizedBox(height: AppSpace.section),
                  EmptyState(
                    title: 'No medications yet',
                    body: 'Add a medication to set up reminders.',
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

  /// Why no reminder is planned although they are on.
  static String _noReminderText(Iterable<MedicationRow> rows) {
    if (rows.isEmpty) return 'No medications yet';
    final active = rows.where((row) => !row.isStopped);
    if (active.isEmpty) return 'No active medications';
    if (!active.every((row) => row.isAsNeeded)) return 'No doses scheduled';
    return "Your medications are taken as needed, so they don't have reminders.";
  }

  /// Which medications the default time applies to.
  String _defaultTimeNote(Iterable<MedicationRow> rows) {
    final scheduled = rows.where((row) => !row.isStopped && !row.isAsNeeded);
    if (scheduled.isEmpty) return 'For medications without a set time';
    final count = _usingDefaultTime;
    return count == 0
        ? 'All of your medications have their own times.'
        : 'Used for ${counted(count, 'medication')} without a set time';
  }
}
