import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'app_logger.dart';
import 'record_rows.dart';

/// One repeating notification: the medications of one time of day, on one
/// weekday, or on every day when [weekday] is null.
typedef Reminder = ({List<String> names, int? weekday, TimeOfDay time});

/// What the last update of the reminders achieved.
@immutable
class ReminderStatus {
  const ReminderStatus({
    required this.planned,
    this.notSet = const <Reminder>[],
    this.isBlocked = false,
  });

  /// How many notifications the schedule needs.
  final int planned;

  /// The ones that the device does not have, because its limit was reached or
  /// it did not accept them.
  final List<Reminder> notSet;

  /// True when the device settings do not let ParkiWell show notifications, so
  /// no reminder arrives. False when the device did not say.
  final bool isBlocked;

  bool get isComplete => notSet.isEmpty;

  /// True when the schedule needs more notifications than the device holds.
  bool get exceedsLimit =>
      planned > MedicationReminderService.maxScheduledReminders;
}

/// Repeating local notifications for medication schedules.
///
/// Each medication may carry its own dose times. Entries without them use one
/// time that the person can change (9:00 at first). Reminders are off until
/// the person turns them on in Profile, which asks for the notification
/// permission.
class MedicationReminderService {
  MedicationReminderService._internal();
  static final MedicationReminderService _instance =
      MedicationReminderService._internal();
  factory MedicationReminderService() => _instance;

  static const String enabledKey = 'medication_reminders_enabled_v1';
  static const String hourKey = 'medication_reminder_hour_v1';
  static const String minuteKey = 'medication_reminder_minute_v1';
  static const String hideNamesKey = 'medication_reminder_hide_names_v1';

  static const List<String> _dayNames = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  final AppLogger _logger = AppLogger();
  bool _initialized = false;

  /// The result of the last update, or null before the first one and while
  /// reminders are off.
  final ValueNotifier<ReminderStatus?> status = ValueNotifier(null);

  /// Counts the reminders that the person tapped while the app was running. A
  /// tap that starts the app is not needed here, because that opens Home.
  final ValueNotifier<int> opened = ValueNotifier(0);

  /// Everything the reminders on the device were made from. A change in any
  /// part means that they have to be made again.
  String? _appliedState;

  /// Updates run one after the other, so two of them cannot mix their
  /// notifications.
  Future<void>? _running;

  Future<T> _enqueue<T>(Future<T> Function() operation) {
    final previous = _running;
    final result = previous == null
        ? operation()
        : previous.then((_) => operation());
    final done = result.then<void>((_) {}, onError: (Object _) {});
    _running = done;
    unawaited(
      done.then((_) {
        if (identical(_running, done)) _running = null;
      }),
    );
    return result;
  }

  /// Reads the time zone of the device. It is read before every update,
  /// because a repeating notification keeps the zone it was made in.
  Future<void> _readTimeZone() async {
    try {
      final name = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(name));
    } catch (_) {
      // The device gave no name, or one that the database does not have. A
      // zone with the same clock in winter and in summer gives the same times.
      final year = DateTime.now().year;
      bool hasSameClock(tz.Location zone) => [1, 7].every(
        (month) =>
            tz.TZDateTime(zone, year, month).timeZoneOffset ==
            DateTime(year, month).timeZoneOffset,
      );
      final match = tz.timeZoneDatabase.locations.values
          .where(hasSameClock)
          .firstOrNull;
      if (match != null) tz.setLocalLocation(match);
    }
  }

  Future<bool> _ensureInitialized() async {
    if (_initialized) return true;
    try {
      tz_data.initializeTimeZones();
      const settings = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      );
      await _plugin.initialize(
        settings,
        onDidReceiveNotificationResponse: (_) => opened.value += 1,
      );
      _initialized = true;
      return true;
    } catch (e) {
      // Plugin unavailable (tests, unsupported platform).
      _logger.warning('Medication reminders unavailable on this platform');
      return false;
    }
  }

  Future<bool> requestPermission() async {
    if (!await _ensureInitialized()) return false;
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (android != null) {
        return await android.requestNotificationsPermission() ?? false;
      }
      final ios = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      if (ios != null) {
        return await ios.requestPermissions(
              alert: true,
              badge: true,
              sound: true,
            ) ??
            false;
      }
      return true;
    } catch (e) {
      _logger.warning('Notification permission request failed');
      return false;
    }
  }

  /// False when Android has revoked the permission for exact alarms. Reminders can
  /// then arrive a few minutes late, and the reminders page says so.
  Future<bool> exactRemindersAvailable() async {
    if (!await _ensureInitialized()) return true;
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (android == null) return true;
      return await android.canScheduleExactNotifications() ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<bool> remindersEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(enabledKey) ?? false;
  }

  Future<TimeOfDay> reminderTime() async {
    final prefs = await SharedPreferences.getInstance();
    return TimeOfDay(
      hour: prefs.getInt(hourKey) ?? 9,
      minute: prefs.getInt(minuteKey) ?? 0,
    );
  }

  Future<void> setRemindersEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(enabledKey, enabled);
  }

  /// Whether a notification leaves out the medication names. Until the person
  /// chooses, names are hidden on iOS, where they would show on the lock
  /// screen. Android hides the content there when the device is set to.
  Future<bool> hidesNames() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(hideNamesKey) ??
        defaultTargetPlatform == TargetPlatform.iOS;
  }

  Future<void> setHidesNames(bool hides) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(hideNamesKey, hides);
  }

  Future<void> setReminderTime(TimeOfDay time) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(hourKey, time.hour);
    await prefs.setInt(minuteKey, time.minute);
  }

  /// Parses the stored schedule string ("Everyday" or
  /// "Every Monday, Tuesday") into ISO weekday numbers (1 = Monday).
  static Set<int> weekdaysFromScheduleText(String text) {
    final normalized = text.trim().toLowerCase();
    if (normalized.isEmpty || normalized == 'no days selected') {
      return const <int>{};
    }
    if (normalized == 'everyday') return {1, 2, 3, 4, 5, 6, 7};
    final days = <int>{};
    for (var i = 0; i < _dayNames.length; i++) {
      if (normalized.contains(_dayNames[i].toLowerCase())) {
        days.add(i + 1);
      }
    }
    return days;
  }

  /// Cancels every pending reminder.
  Future<void> cancelAll() => _enqueue(_cancelAll);

  /// Removes the reminders and every choice about them, so that the next
  /// person who uses this device starts without reminders.
  Future<void> forget() => _enqueue(() async {
    final prefs = await SharedPreferences.getInstance();
    for (final key in [enabledKey, hourKey, minuteKey, hideNamesKey]) {
      await prefs.remove(key);
    }
    await _cancelAll();
  });

  Future<void> _cancelAll() async {
    _appliedState = null;
    status.value = null;
    if (!await _ensureInitialized()) return;
    try {
      await _plugin.cancelAll();
    } catch (e) {
      // Surfacing matters: failing to cancel means the next device user
      // could see the previous user's medication names.
      _logger.warning('Unable to cancel medication reminders');
    }
  }

  /// Parses per-dose times stored as "08:00,13:30" into [TimeOfDay]s.
  /// Invalid tokens are dropped; an empty result means the medication uses
  /// the app-wide default reminder time.
  static List<TimeOfDay> doseTimesFromText(String text) {
    final times = <TimeOfDay>[];
    for (final token in text.split(',')) {
      final parts = token.trim().split(':');
      if (parts.length != 2) continue;
      final hour = int.tryParse(parts[0]);
      final minute = int.tryParse(parts[1]);
      if (hour == null || minute == null) continue;
      if (hour < 0 || hour > 23 || minute < 0 || minute > 59) continue;
      times.add(TimeOfDay(hour: hour, minute: minute));
    }
    return times;
  }

  /// iOS keeps 64 pending notifications and drops the rest without an error.
  static const int maxScheduledReminders = 60;

  /// Expands schedule entries into (name, weekday, time) slots ordered by
  /// how soon each comes after [now].
  static List<({String name, int weekday, TimeOfDay time})> planReminderSlots(
    List<List<String>> schedule,
    TimeOfDay fallbackTime,
    DateTime now,
  ) {
    final slots = <({String name, int weekday, TimeOfDay time})>[];
    for (final entry in schedule) {
      if (entry.isEmpty) continue;
      final row = MedicationRow(entry);
      // No reminder comes for a medication that the person has stopped.
      if (row.isStopped) continue;
      final daysText = entry.length > 2 ? row.days : 'Everyday';
      final doseTimes = doseTimesFromText(row.times);
      final times = doseTimes.isEmpty ? [fallbackTime] : doseTimes;
      for (final weekday in weekdaysFromScheduleText(daysText)) {
        for (final time in times) {
          slots.add((name: row.name, weekday: weekday, time: time));
        }
      }
    }

    int minutesUntil(({String name, int weekday, TimeOfDay time}) slot) {
      var dayDelta = (slot.weekday - now.weekday) % 7;
      final slotMinutes = slot.time.hour * 60 + slot.time.minute;
      final nowMinutes = now.hour * 60 + now.minute;
      if (dayDelta == 0 && slotMinutes <= nowMinutes) dayDelta = 7;
      return dayDelta * 24 * 60 + slotMinutes - nowMinutes;
    }

    slots.sort((a, b) => minutesUntil(a).compareTo(minutesUntil(b)));
    return slots;
  }

  /// The notifications that [schedule] needs, in the order they are set.
  ///
  /// Medications at the same time share one notification, and one that repeats
  /// every day takes the place of seven weekly ones, so an ordinary schedule
  /// stays far below the limit of the device. The daily ones come first,
  /// because each covers the most doses. The same schedule always gives the
  /// same list, so a change can be told from the list alone.
  static List<Reminder> planReminders(
    List<List<String>> schedule,
    TimeOfDay fallbackTime,
  ) {
    final startOfWeek = DateTime(
      2024,
      1,
      1,
    ).subtract(const Duration(minutes: 1));
    final byTime = <TimeOfDay, Map<int, List<String>>>{};
    for (final slot in planReminderSlots(schedule, fallbackTime, startOfWeek)) {
      final names = byTime
          .putIfAbsent(slot.time, () => {})
          .putIfAbsent(slot.weekday, () => []);
      if (!names.contains(slot.name)) names.add(slot.name);
    }
    for (final days in byTime.values) {
      for (final names in days.values) {
        names.sort();
      }
    }
    final daily = <Reminder>[];
    final weekly = <Reminder>[];
    for (final MapEntry(key: time, value: days) in byTime.entries) {
      final names = days.values.first;
      if (days.length == 7 &&
          days.values.every((other) => listEquals(other, names))) {
        daily.add((names: names, weekday: null, time: time));
      } else {
        for (final MapEntry(key: weekday, value: names) in days.entries) {
          weekly.add((names: names, weekday: weekday, time: time));
        }
      }
    }
    return [...daily, ...weekly];
  }

  /// The text of a notification. It repeats what the person put in the schedule
  /// and does not tell them to take anything: the reminder comes at its time
  /// also when the dose was recorded earlier. It therefore says where to check
  /// that.
  static String reminderText(Reminder reminder, {required bool hidesNames}) {
    final isOne = reminder.names.length == 1;
    final what = hidesNames
        ? 'You have ${isOne ? 'a medication' : 'medications'} on your schedule'
        : isOne
        ? '${reminder.names.single} is on your schedule'
        // Commas alone, because a name can contain "and" itself.
        : 'On your schedule: ${reminder.names.join(', ')}';
    return '$what. Open ParkiWell to record your ${isOne ? 'dose' : 'doses'} or '
        "check whether ${isOne ? "it's" : "they're"} already recorded.";
  }

  /// Sets the reminders again if something they depend on has changed since
  /// the last time: the schedule, the settings, the time zone, or the
  /// permission.
  Future<void> refresh(List<List<String>> schedule) =>
      _enqueue(() => _update(schedule, isForced: false));

  /// Sets every reminder from the current schedule list. Each entry is
  /// `[name, details, daysText]` with an optional fourth element of
  /// comma-separated dose times.
  ///
  /// The returned status names each reminder that the device does not have, so
  /// that the person can be told. It is null when reminders are off.
  Future<ReminderStatus?> syncFromSchedule(List<List<String>> schedule) =>
      _enqueue(() => _update(schedule, isForced: true));

  Future<ReminderStatus?> _update(
    List<List<String>> schedule, {
    required bool isForced,
  }) async {
    if (!await remindersEnabled()) {
      if (isForced || _appliedState != null) await _cancelAll();
      return null;
    }
    final plan = planReminders(schedule, await reminderTime());
    if (!await _ensureInitialized()) {
      return status.value = ReminderStatus(planned: plan.length, notSet: plan);
    }
    await _readTimeZone();
    final hides = await hidesNames();
    // The clock change counts as a change. A time that does not exist on that
    // day would otherwise keep the shifted time it was set for.
    final clock =
        '${tz.local.name} ${tz.TZDateTime.now(tz.local).timeZoneOffset}';
    final permissions = await _permissions();
    // A pending notification does not tell its time, so it carries this.
    String payload(Reminder item) =>
        '$clock ${item.weekday} ${item.time.hour}:${item.time.minute}';
    final state = [
      '$permissions',
      for (final item in plan)
        '${payload(item)} ${reminderText(item, hidesNames: hides)}',
    ].join('\n');
    if (!isForced && state == _appliedState) return status.value;

    // A new reminder replaces the old one with the same number, and leftover
    // numbers are removed at the end. An interruption therefore never leaves
    // the person without reminders.
    final accepted = <int>{};
    final onDevice = await _pendingContents();
    bool leftOne = false;
    for (final (id, item) in plan.take(maxScheduledReminders).indexed) {
      final body = reminderText(item, hidesNames: hides);
      if (_canStillArrive(item) &&
          onDevice[id] == (body: body, payload: payload(item))) {
        accepted.add(id);
        leftOne = true;
        continue;
      }
      try {
        await _schedule(
          id: id,
          body: body,
          payload: payload(item),
          at: _nextInstanceOf(item.weekday, item.time),
          repeat: item.weekday == null
              ? DateTimeComponents.time
              : DateTimeComponents.dayOfWeekAndTime,
        );
        accepted.add(id);
      } catch (e) {
        _logger.warning('One medication reminder could not be scheduled');
      }
    }
    try {
      final pending = {
        for (final request in await _plugin.pendingNotificationRequests())
          request.id,
      };
      for (final id in pending.difference(accepted)) {
        await _plugin.cancel(id);
      }
      // The device can drop a reminder without an error.
      accepted.retainAll(pending);
      // A reminder that was left alone is set again by a later refresh.
      _appliedState = leftOne ? null : state;
    } catch (e) {
      _logger.warning('The scheduled reminders could not be checked');
      _appliedState = null;
    }
    return status.value = ReminderStatus(
      planned: plan.length,
      notSet: [
        for (final (id, item) in plan.indexed)
          if (!accepted.contains(id)) item,
      ],
      isBlocked: permissions.allowed == false,
    );
  }

  /// The text and the payload of each reminder that the device lists.
  Future<Map<int, ({String? body, String? payload})>> _pendingContents() async {
    try {
      return {
        for (final request in await _plugin.pendingNotificationRequests())
          request.id: (body: request.body, payload: request.payload),
      };
    } catch (_) {
      return const {};
    }
  }

  /// Whether [reminder] was due within the last hour. Android can deliver it
  /// that late, and setting it again would move it to its next day.
  ///
  /// The other reminders are always set again, because Android also lists the
  /// ones that it dropped when the app was force-stopped.
  static bool _canStillArrive(Reminder reminder) {
    final now = tz.TZDateTime.now(tz.local);
    return [0, 1].any((daysAgo) {
      final due = tz.TZDateTime(
        tz.local,
        now.year,
        now.month,
        now.day - daysAgo,
        reminder.time.hour,
        reminder.time.minute,
      );
      final late = now.difference(due);
      return (reminder.weekday ?? due.weekday) == due.weekday &&
          !late.isNegative &&
          late < const Duration(hours: 1);
    });
  }

  /// The permissions that decide whether and how a reminder arrives. The
  /// device can drop reminders while notifications are off. [allowed] is null
  /// when the device did not say.
  Future<({bool? allowed, bool? exact})> _permissions() async {
    try {
      final allowed = switch (defaultTargetPlatform) {
        TargetPlatform.android =>
          await _plugin
              .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin
              >()
              ?.areNotificationsEnabled(),
        _ =>
          (await _plugin
                  .resolvePlatformSpecificImplementation<
                    IOSFlutterLocalNotificationsPlugin
                  >()
                  ?.checkPermissions())
              ?.isEnabled,
      };
      return (allowed: allowed, exact: await exactRemindersAvailable());
    } catch (_) {
      return (allowed: null, exact: null);
    }
  }

  static const NotificationDetails _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'medication_reminders',
      'Medication reminders',
      channelDescription: 'Reminders for scheduled medications in ParkiWell',
      importance: Importance.high,
      priority: Priority.high,
      // Keep medication names off the lock screen; naming a Parkinson's
      // drug there discloses the diagnosis to anyone glancing at it.
      visibility: NotificationVisibility.private,
    ),
    // Home already shows a dose that is due, so an open app stays quiet.
    iOS: DarwinNotificationDetails(
      presentAlert: false,
      presentBanner: false,
      presentSound: false,
      presentBadge: false,
    ),
  );

  /// Medication timing is clinically minute-sensitive, so exact delivery is
  /// attempted first; devices that deny the exact-alarm permission fall
  /// back to inexact scheduling rather than losing the reminder.
  Future<void> _schedule({
    required int id,
    required String body,
    required String payload,
    required tz.TZDateTime at,
    required DateTimeComponents repeat,
  }) async {
    try {
      await _plugin.zonedSchedule(
        id,
        'Medication reminder',
        body,
        at,
        _details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        payload: payload,
        matchDateTimeComponents: repeat,
      );
    } on PlatformException {
      await _plugin.zonedSchedule(
        id,
        'Medication reminder',
        body,
        at,
        _details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: payload,
        matchDateTimeComponents: repeat,
      );
    }
  }

  /// The next [time] on [weekday], or on any day when it is null.
  tz.TZDateTime _nextInstanceOf(int? weekday, TimeOfDay time) {
    // Walk calendar days by reconstructing from components instead of
    // adding 24h Durations: across a DST transition the Duration walk
    // lands an hour off the configured dose time.
    final now = tz.TZDateTime.now(tz.local);
    var dayOffset = 0;
    var scheduled = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      time.hour,
      time.minute,
    );
    while ((weekday != null && scheduled.weekday != weekday) ||
        scheduled.isBefore(now)) {
      dayOffset += 1;
      scheduled = tz.TZDateTime(
        tz.local,
        now.year,
        now.month,
        now.day + dayOffset,
        time.hour,
        time.minute,
      );
    }
    return scheduled;
  }
}
