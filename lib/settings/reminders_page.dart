import 'package:app_settings/app_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../services/medication_reminder_service.dart';
import '../singleton.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_page.dart';
import '../widgets/liquid_glass.dart' show surfaceShadow;
import '../widgets/modern_button.dart';
import 'friendly_dates.dart';
import 'reminder_time_sheet.dart';
import 'settings_widgets.dart';

typedef _ReminderSlot = ({String name, int weekday, TimeOfDay time});

/// Whether the phone lets ParkiWell show notifications. This only reads the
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

/// "Reminders" in one or two words, for the settings list.
String describeReminders({required bool enabled, required bool allowed}) =>
    !enabled
    ? 'Off'
    : allowed
    ? 'On'
    : 'Blocked';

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
  TimeOfDay _time = const TimeOfDay(hour: 9, minute: 0);

  /// True after a request that the phone refused. Coming back from system
  /// settings with the permission granted then finishes the request.
  bool _wanted = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refresh);
    _refresh();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final enabled = await _reminders.remindersEnabled();
    final time = await _reminders.reminderTime();
    if (!mounted) return;
    // The saved choice shows at once. The phone answers the two questions
    // below through a plugin, which can take longer.
    setState(() {
      _loaded = true;
      _enabled = enabled;
      _time = time;
    });
    final allowed = await widget.readPermission();
    final exact = await _reminders.exactRemindersAvailable();
    if (!mounted) return;
    setState(() {
      _allowed = allowed;
      _exact = exact;
    });
    if (_wanted && allowed && !_enabled) await _apply(true);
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

  void _openNotificationSettings() =>
      AppSettings.openAppSettings(type: AppSettingsType.notification);

  void _openAlarmSettings() =>
      AppSettings.openAppSettings(type: AppSettingsType.alarm);

  /// What the reminders do now, from the schedule itself.
  ({String title, String? body}) _lead(
    List<_ReminderSlot> slots,
    DateTime now,
  ) {
    if (_wanted || (_enabled && !_allowed)) {
      return (title: 'Reminders are blocked', body: null);
    }
    if (!_enabled) {
      return (
        title: 'A nudge at medication time',
        body: 'ParkiWell can notify you when a dose is due.',
      );
    }
    if (slots.isEmpty) {
      return (
        title: 'Nothing to remind you about yet',
        body: 'Add a medication and its reminders start by themselves.',
      );
    }
    final next = slots.first;
    final passedToday =
        next.time.hour * 60 + next.time.minute <= now.hour * 60 + now.minute;
    var days = (next.weekday - now.weekday) % 7;
    if (days == 0 && passedToday) days = 7;
    final at = DateTime(
      now.year,
      now.month,
      now.day + days,
      next.time.hour,
      next.time.minute,
    );
    return (
      title: sentence(
        '${relativeDay(at, now)} at ${next.time.format(context)}',
      ),
      body: 'Your next reminder is for ${next.name}.',
    );
  }

  int get _usingUsualTime => _singleton.schedule
      .where(
        (entry) => MedicationReminderService.doseTimesFromText(
          entry.length > 3 ? entry[3] : '',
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
    final unset =
        slots.length - MedicationReminderService.maxScheduledReminders;
    final lead = _lead(slots, now);
    final hasMedications = _singleton.schedule.isNotEmpty;

    return AppPage(
      title: 'Reminders',
      body: !_loaded
          ? const SizedBox.expand()
          : SettingsScroll(
              children: [
                SettingsLead(title: lead.title, body: lead.body, live: true),
                const SizedBox(height: 28),
                if (blocked) ...[
                  SettingsNotice(
                    title: 'Notifications are off for ParkiWell',
                    body:
                        'Turn them on in your phone\'s settings, then come '
                        'back here.',
                    actionLabel: 'Open phone settings',
                    onAction: _openNotificationSettings,
                  ),
                  const SizedBox(height: AppSpace.tight),
                ],
                GroupedSection(
                  children: [
                    SwitchRow(
                      title: 'Medication reminders',
                      value: _enabled,
                      onChanged: _toggle,
                    ),
                  ],
                ),
                if (_enabled) ...[
                  const SizedBox(height: AppSpace.tight),
                  _UsualTimeCard(
                    time: _time,
                    note: !hasMedications
                        ? 'For medications without a time of their own.'
                        : _usingUsualTime == 0
                        ? 'Not in use now. Each of your medications has its '
                              'own times.'
                        : 'Used for ${counted(_usingUsualTime, 'medication')} '
                              'without a time of '
                              '${_usingUsualTime == 1 ? 'its' : 'their'} own.',
                    onChange: _pickTime,
                  ),
                  if (!_exact && !blocked) ...[
                    const SizedBox(height: AppSpace.tight),
                    SettingsNotice(
                      title: 'Reminders may come a few minutes late',
                      body:
                          'Your phone has exact alarms turned off for '
                          'ParkiWell.',
                      actionLabel: 'Allow exact alarms',
                      onAction: _openAlarmSettings,
                    ),
                  ],
                  if (unset > 0) ...[
                    const SizedBox(height: AppSpace.tight),
                    SettingsNotice(
                      title:
                          '${counted(unset, 'reminder')} a week cannot be set',
                      body:
                          'Your phone holds up to '
                          '${MedicationReminderService.maxScheduledReminders} '
                          'medication reminders. The soonest ones are set. '
                          'Check your schedule for later doses.',
                    ),
                  ],
                ],
                if (!hasMedications) ...[
                  const SizedBox(height: 28),
                  ModernButton(
                    text: 'Add a medication',
                    onPressed: () async {
                      await Navigator.pushNamed(context, '/editScheduleScreen');
                      if (mounted) setState(() {});
                    },
                  ),
                ],
              ],
            ),
    );
  }
}

/// The usual time in large numerals, with the button that changes it.
class _UsualTimeCard extends StatelessWidget {
  final TimeOfDay time;
  final String note;
  final VoidCallback onChange;

  const _UsualTimeCard({
    required this.time,
    required this.note,
    required this.onChange,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: colors.hairline),
        boxShadow: surfaceShadow(context),
      ),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Usual time', style: textTheme.titleMedium),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                time.format(context),
                style: textTheme.displayMedium?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(note, style: textTheme.bodyMedium),
            const SizedBox(height: 20),
            ModernButton(
              text: 'Change time',
              isOutlined: true,
              onPressed: onChange,
            ),
          ],
        ),
      ),
    );
  }
}
