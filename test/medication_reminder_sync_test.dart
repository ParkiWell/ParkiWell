import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/services/medication_reminder_service.dart';
import 'package:parkiwell/settings/reminder_state.dart';
import 'package:parkiwell/settings/reminders_page.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

String _text(String what, {bool hasSeveral = false}) =>
    '$what. Open ParkiWell to record your ${hasSeveral ? 'doses' : 'dose'} or '
    "check whether ${hasSeveral ? "they're" : "it's"} already recorded.";

/// Stands in for the notification service of the device.
class _Device {
  final Map<int, Map<Object?, Object?>> pending = {};
  final List<String> calls = [];
  String timeZone = 'America/New_York';
  bool allowed = true;

  /// Notifications beyond this many are dropped without an error.
  int capacity = 500;

  /// Whether the list of pending notifications has their content. The time of
  /// day then decides which ones are set again.
  bool listsContent = false;

  /// Numbers that the device refuses with an error.
  Set<int> refused = {};

  void install() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    messenger.setMockMethodCallHandler(
      const MethodChannel('flutter_timezone'),
      (_) async => timeZone,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('dexterous.com/flutter/local_notifications'),
      (call) async {
        calls.add(call.method);
        final arguments = call.arguments;
        switch (call.method) {
          case 'zonedSchedule':
            final id = (arguments as Map)['id'] as int;
            if (refused.contains(id)) throw PlatformException(code: 'no');
            if (pending.length < capacity || pending.containsKey(id)) {
              pending[id] = arguments;
            }
          case 'cancel':
            pending.remove((arguments as Map)['id']);
          case 'cancelAll':
            pending.clear();
          case 'pendingNotificationRequests':
            return [
              for (final MapEntry(key: id, value: item) in pending.entries)
                {
                  'id': id,
                  'title': '',
                  'body': listsContent ? item['body'] : '',
                  'payload': listsContent ? item['payload'] : '',
                },
            ];
          case 'areNotificationsEnabled':
            return allowed;
          case 'initialize' || 'canScheduleExactNotifications':
            return true;
        }
        return null;
      },
    );
  }

  List<Object?> get texts => [for (final item in pending.values) item['body']];
  int get scheduled => calls.where((call) => call == 'zonedSchedule').length;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tz_data.initializeTimeZones();
  final service = MedicationReminderService();
  late _Device device;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      MedicationReminderService.enabledKey: true,
    });
    device = _Device()..install();
    await service.cancelAll();
    device.calls.clear();
  });

  const levodopa = ['Levodopa', '', 'Everyday', '08:00,20:00'];

  group('planReminders', () {
    const nine = TimeOfDay(hour: 9, minute: 0);

    test('one daily reminder covers all seven days', () {
      final plan = MedicationReminderService.planReminders([levodopa], nine);
      expect(plan, hasLength(2));
      expect(plan.every((item) => item.weekday == null), isTrue);
    });

    test('medications at one time share a reminder', () {
      final plan = MedicationReminderService.planReminders([
        ['Ropinirole', '', 'Every Monday', '08:00'],
        ['Levodopa', '', 'Every Monday, Friday', '08:00'],
      ], nine);
      expect(
        [for (final item in plan) (item.weekday, item.names.join('+'))],
        [(1, 'Levodopa+Ropinirole'), (5, 'Levodopa')],
      );
    });

    test('is the same whatever the order of the days', () {
      final a = MedicationReminderService.planReminders([
        ['B', '', 'Everyday', '08:00'],
        ['A', '', 'Everyday'],
        ['C', '', 'Everyday', '08:00'],
      ], nine);
      expect([for (final item in a) item.names.join('+')], ['B+C', 'A']);
    });
  });

  test('says how many are set, and repeats them daily or weekly', () async {
    final status = await service.syncFromSchedule([
      levodopa,
      ['Vitamin D', '', 'Every Monday', '12:00'],
    ]);
    expect(status!.isComplete, isTrue);
    expect(status.planned, 3);
    expect(
      [
        for (final item in device.pending.values)
          item['matchDateTimeComponents'],
      ],
      [
        DateTimeComponents.time.index,
        DateTimeComponents.time.index,
        DateTimeComponents.dayOfWeekAndTime.index,
      ],
    );
  });

  test('names the reminders over the limit of the device', () async {
    // 9 times on 7 days with different medications is 63 weekly reminders.
    final status = await service.syncFromSchedule([
      for (var hour = 0; hour < 9; hour++)
        for (final (index, day) in const [
          'Monday',
          'Tuesday',
          'Wednesday',
          'Thursday',
          'Friday',
          'Saturday',
          'Sunday',
        ].indexed)
          ['Medication $index', '', 'Every $day', '0$hour:30'],
    ]);
    expect(status!.planned, 63);
    expect(status.exceedsLimit, isTrue);
    expect(status.notSet, hasLength(3));
    expect(status.notSet.last.weekday, 7);
    expect(status.notSet.last.time, const TimeOfDay(hour: 8, minute: 30));
    expect(device.pending, hasLength(60));
  });

  test('one refused reminder does not stop the others', () async {
    device.refused = {0};
    final status = await service.syncFromSchedule([levodopa]);
    expect(status!.notSet.single.time, const TimeOfDay(hour: 8, minute: 0));
    expect(device.pending.keys, [1]);
  });

  test('a reminder that the device drops in silence is reported', () async {
    device.capacity = 1;
    final status = await service.syncFromSchedule([levodopa]);
    expect(status!.notSet, hasLength(1));
  });

  test('a changed schedule replaces its reminders', () async {
    await service.syncFromSchedule([levodopa]);
    device.calls.clear();
    await service.syncFromSchedule([
      ['Levodopa', '', 'Everyday', '09:15'],
    ]);
    expect(device.pending.keys, [0]);
    expect(device.pending[0]!['scheduledDateTime'], contains('T09:15'));
    expect(
      device.calls,
      isNot(contains('cancelAll')),
      reason: 'An interruption would leave no reminder at all.',
    );
  });

  test('keeps the wall clock time in the zone of the device', () async {
    await service.syncFromSchedule([levodopa]);
    expect(device.pending[0]!['timeZoneName'], 'America/New_York');
    expect(device.pending[0]!['scheduledDateTime'], contains('T08:00'));

    device.timeZone = 'Europe/Berlin';
    await service.refresh([levodopa]);
    expect(device.pending[0]!['timeZoneName'], 'Europe/Berlin');
    expect(device.pending[0]!['scheduledDateTime'], contains('T08:00'));
  });

  test('an unknown zone name still gives the clock of the device', () async {
    device.timeZone = 'GMT+02:00 (custom)';
    await service.syncFromSchedule([levodopa]);
    final at = DateTime.now();
    var next = DateTime(at.year, at.month, at.day, 8);
    if (next.isBefore(at)) next = DateTime(at.year, at.month, at.day + 1, 8);
    expect(
      device.pending[0]!['scheduledDateTime'],
      startsWith(next.toIso8601String().substring(0, 16)),
    );
  });

  test('refresh works only when something changed', () async {
    await service.refresh([levodopa]);
    expect(device.scheduled, 2);
    await service.refresh([levodopa]);
    expect(device.scheduled, 2);
    // Notifications were turned off and on again in the device settings.
    device.allowed = false;
    await service.refresh([levodopa]);
    expect(device.scheduled, 4);
  });

  test('the next person starts without the choices of the last one', () async {
    await service.setHidesNames(false);
    await service.setReminderTime(const TimeOfDay(hour: 7, minute: 30));
    await service.syncFromSchedule([levodopa]);
    await service.forget();
    expect(device.pending, isEmpty);
    expect(await service.remindersEnabled(), isFalse);
    expect(await service.reminderTime(), const TimeOfDay(hour: 9, minute: 0));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), isEmpty);
  });

  group('after a restart', () {
    /// A daily dose at [minutes] from now on the clock of New York.
    List<String> dose(String name, int minutes) {
      final at = tz.TZDateTime.now(
        tz.getLocation('America/New_York'),
      ).add(Duration(minutes: minutes));
      return [name, '', 'Everyday', '${at.hour}:${at.minute}'];
    }

    setUp(() => device.listsContent = true);

    /// Sets the reminders of [schedule], and gives them back as the device
    /// lists them, with the first occurrence replaced by a mark.
    Future<void> setBefore(List<List<String>> schedule) async {
      await service.syncFromSchedule(schedule);
      for (final item in device.pending.values) {
        item['scheduledDateTime'] = 'before';
      }
      final kept = {...device.pending};
      // Forgets what was applied, like a new start of the app.
      await service.cancelAll();
      device.pending.addAll(kept);
    }

    String? timeOf(String name) =>
        device.pending.values.singleWhere(
              (item) => item['body'] == _text('$name is on your schedule'),
            )['scheduledDateTime']
            as String?;

    test('a reminder that is still due today is not moved', () async {
      final schedule = [dose('Late', -10), dose('Passed', -120)];
      await setBefore(schedule);
      final status = await service.syncFromSchedule(schedule);
      expect(status!.isComplete, isTrue);
      expect(timeOf('Late'), 'before');
      expect(
        timeOf('Passed'),
        isNot('before'),
        reason: 'Android lists reminders that it dropped at a forced stop.',
      );
    });

    test('a late reminder with another content is set again', () async {
      final schedule = [dose('Late', -10)];
      await setBefore(schedule);
      await service.setHidesNames(true);
      await service.refresh(schedule);
      expect(device.pending[0]!['scheduledDateTime'], isNot('before'));
    });

    test('a late reminder from before a clock change is set again', () async {
      final schedule = [dose('Late', -10)];
      await setBefore(schedule);
      final payload = device.pending[0]!['payload'] as String;
      final offset = tz.TZDateTime.now(
        tz.getLocation('America/New_York'),
      ).timeZoneOffset;
      expect(payload, contains('America/New_York $offset'));
      device.pending[0]!['payload'] = payload.replaceFirst('$offset', '9:00');
      await service.refresh(schedule);
      expect(timeOf('Late'), isNot('before'));
    });
  });

  test('turning reminders off removes them', () async {
    await service.syncFromSchedule([levodopa]);
    await service.setRemindersEnabled(false);
    expect(await service.syncFromSchedule([levodopa]), isNull);
    expect(device.pending, isEmpty);
    expect(service.status.value, isNull);
  });

  test('updates that overlap leave only the last schedule', () async {
    await Future.wait([
      service.syncFromSchedule([levodopa]),
      service.syncFromSchedule([
        ['Ropinirole', '', 'Everyday', '07:00'],
      ]),
    ]);
    expect(device.texts, [_text('Ropinirole is on your schedule')]);
  });

  test('says when the device blocks notifications', () async {
    final status = await service.syncFromSchedule([levodopa]);
    expect(status!.isBlocked, isFalse);

    device.allowed = false;
    await service.refresh([levodopa]);
    expect(service.status.value!.isBlocked, isTrue);

    device.allowed = true;
    await service.refresh([levodopa]);
    expect(service.status.value!.isBlocked, isFalse);
  });

  group('medication names', () {
    const two = [
      ['Levodopa', '', 'Everyday', '08:00'],
      ['Ropinirole', '', 'Everyday', '08:00'],
    ];

    test('are left out when the person hides them', () async {
      await service.syncFromSchedule(two);
      expect(device.texts, [
        _text('On your schedule: Levodopa, Ropinirole', hasSeveral: true),
      ]);
      await service.setHidesNames(true);
      await service.syncFromSchedule(two);
      expect(device.texts, [
        _text('You have medications on your schedule', hasSeveral: true),
      ]);
    });

    test('are hidden on iOS until the person chooses', () async {
      expect(await service.hidesNames(), isFalse);
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(await service.hidesNames(), isTrue);
      await service.setHidesNames(false);
      expect(await service.hidesNames(), isFalse);
      debugDefaultTargetPlatformOverride = null;
    });
  });

  group('the page', () {
    late List<List<String>> before;
    setUp(() => before = Singleton().schedule);
    tearDown(() => Singleton().schedule = before);

    /// Gives the answers of the device time to arrive, which draw no frame.
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 50; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
    }

    Future<void> pump(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.lightTheme(), home: const RemindersPage()),
      );
      await settle(tester);
    }

    ReminderState state() => ReminderState.of(
      enabled: true,
      status: MedicationReminderService().status.value,
    );

    testWidgets('names the next one when every reminder is set', (
      tester,
    ) async {
      Singleton().schedule = [levodopa];
      await pump(tester);
      expect(find.text('Next reminder'), findsOneWidget);
      expect(find.textContaining("couldn't be set"), findsNothing);
      expect(state(), ReminderState.on);
    });

    testWidgets('names a missing reminder and tries again', (tester) async {
      Singleton().schedule = [levodopa];
      device.refused = {1};
      await pump(tester);
      expect(find.text("1 reminder couldn't be set"), findsOneWidget);
      expect(
        find.textContaining('Levodopa, every day at 8:00\u00A0PM'),
        findsOneWidget,
      );
      expect(state(), ReminderState.incomplete);

      device.refused = {};
      await tester.ensureVisible(find.text('Try again'));
      await settle(tester);
      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(find.textContaining("couldn't be set"), findsNothing);
      expect(state(), ReminderState.on);
    });

    testWidgets('hides the names in the reminders', (tester) async {
      Singleton().schedule = [levodopa];
      await pump(tester);
      await tester.ensureVisible(find.text('Hide medication names'));
      await settle(tester);
      await tester.tap(find.text('Hide medication names'));
      await settle(tester);
      expect(
        device.texts,
        everyElement(_text('You have a medication on your schedule')),
      );
    });
  });
}
