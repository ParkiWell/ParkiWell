import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/services/backup_format.dart';
import 'package:parkiwell/services/restore_plan.dart';
import 'package:parkiwell/settings/backup_file.dart';
import 'package:parkiwell/settings/restore_page.dart';
import 'package:parkiwell/settings/settings_widgets.dart' show SwitchRow;
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/utils/date_words.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'phone.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  final singleton = Singleton();
  final messenger = binding.defaultBinaryMessenger;

  setUpAll(singleton.createLocalOnlyUser);

  setUp(() {
    singleton.log = [
      ['08:00, 1 March 2026', 'Tremor', 'Mild'],
    ];
    singleton.logIDs = ['here'];
    singleton.schedule = [];
    singleton.scheduleIDs = [];
    singleton.recoverySessions.clear();
    singleton.medicationEvents.clear();
    for (final channel in [
      'flutter_timezone',
      'dexterous.com/flutter/local_notifications',
      'plugins.flutter.io/path_provider',
    ]) {
      messenger.setMockMethodCallHandler(
        MethodChannel(channel),
        (_) async => channel.contains('path') ? '/nowhere' : null,
      );
    }
  });

  String file({List<Object?> logs = const [], List<Object?> meds = const []}) =>
      jsonEncode({
        'backup_version': 1,
        'exported_at': '2026-03-04T20:30:00.000',
        'snapshot': {
          'version': 1,
          'profile': {'name': 'Janet Rivera'},
          'logs': logs,
          'schedules': meds,
        },
      });
  Map<String, Object?> log(String id, [int day = 1]) => {
    'id': id,
    'time': '09:00, $day February 2026',
    'symptom': 'Sleep $id',
    'severity': 'Mild',
  };

  Future<void> pump(
    WidgetTester tester,
    String? text, {
    Size size = const Size(402, 1400),
    double textScale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: RestorePage(
          pickFile: () async => text == null
              ? null
              : XFile.fromData(utf8.encode(text), name: 'backup.json'),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester) async {
    await tester.tap(find.text('Choose a backup file'));
    await tester.pumpAndSettle();
  }

  /// Restores the chosen file. Its writes run in real time.
  Future<void> restore(WidgetTester tester) async {
    await tester.runAsync(() => tester.tap(find.text('Restore records')));
    await waitUntil(
      tester,
      () => find.text('Records restored').evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a file is previewed, restored, and reported', (tester) async {
    await pump(
      tester,
      file(
        logs: [log('here'), log('a', 2), log('b', 3)],
        meds: [
          {'id': 'm', 'name': 'Levodopa', 'details': '', 'days': 'Everyday'},
        ],
      ),
    );
    await choose(tester);
    expect(find.text('Symptom entries'), findsOneWidget);
    expect(find.text('2 new'), findsOneWidget);
    // The year is part of a date only when it is another one.
    String february(int day) =>
        calendarDay(DateTime(2026, 2, day), DateTime.now());
    expect(
      find.text('${february(1)} to ${february(3)}\n1 already on this device'),
      findsOneWidget,
    );
    expect(find.text('Medications'), findsOneWidget);
    expect(find.text('1 new'), findsOneWidget);
    expect(find.text('Levodopa'), findsOneWidget);
    expect(find.text('Every day, at any time'), findsOneWidget);
    expect(find.text('Before you restore'), findsOneWidget);
    expect(find.textContaining('one at a time'), findsOneWidget);
    expect(singleton.log, hasLength(1), reason: 'Nothing is restored yet.');

    await restore(tester);
    expect(singleton.log, hasLength(3));
    expect(singleton.log.map((entry) => entry[1]), contains('Tremor'));
    expect(find.text('Records restored'), findsOneWidget);
    expect(
      find.text(
        '2 symptom entries and 1 medication were added to this device.',
      ),
      findsOneWidget,
    );
    expect(find.text('Done'), findsOneWidget);
  });

  testWidgets('a medication that has the name of another one is added only '
      'when the person chooses it', (tester) async {
    singleton.schedule = [
      ['Levodopa', '1 tablet', 'Everyday', '08:00,12:00'],
    ];
    singleton.scheduleIDs = ['new'];
    await pump(
      tester,
      file(
        logs: [log('a')],
        meds: [
          {
            'id': 'old',
            'name': 'Levodopa',
            'details': '',
            'days': 'Everyday',
            'times': '08:00',
          },
          {
            'id': 'unwanted',
            'name': 'Amantadine',
            'details': '',
            'days': 'Everyday',
          },
        ],
      ),
    );
    await choose(tester);
    bool isOn(String name) =>
        tester.widget<SwitchRow>(find.widgetWithText(SwitchRow, name)).value;
    expect(isOn('Levodopa'), isFalse);
    expect(isOn('Amantadine'), isTrue);
    expect(
      find.textContaining('You already have a medication with this name.'),
      findsOneWidget,
    );
    expect(find.text('Left out: 1 turned off below'), findsOneWidget);

    for (final name in ['Levodopa', 'Amantadine']) {
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
    }
    expect(isOn('Levodopa'), isTrue);
    expect(isOn('Amantadine'), isFalse);
    await restore(tester);
    expect(singleton.scheduleIDs, contains('old'));
    expect(singleton.scheduleIDs, isNot(contains('unwanted')));
    expect(find.text('1 medication was left out.'), findsOneWidget);
  });

  testWidgets('an inactive medication says so', (tester) async {
    await pump(
      tester,
      file(
        meds: [
          {
            'id': 'm',
            'name': 'Levodopa',
            'details': '1 tablet',
            'days': 'Everyday',
            'times': '08:00',
            'ends_at': '2025-11-03T09:00:00.000',
          },
        ],
      ),
    );
    await choose(tester);
    expect(
      find.text('1 tablet\nTracking stopped on November 3, 2025'),
      findsOneWidget,
    );
    expect(find.textContaining('appear on Home'), findsNothing);
  });

  testWidgets('a wrong file is explained and changes nothing', (tester) async {
    await pump(tester, 'a shopping list');
    await choose(tester);
    expect(find.text("This file can't be used"), findsOneWidget);
    expect(find.text(BackupProblem.notABackup.message), findsOneWidget);
    expect(find.text('Restore records'), findsNothing);
    expect(find.text('Choose a backup file'), findsOneWidget);
    expect(singleton.log, hasLength(1));
  });

  testWidgets('canceling the picker shows no error', (tester) async {
    await pump(tester, null);
    await choose(tester);
    expect(find.text("This file can't be used"), findsNothing);
    expect(find.text('Choose a backup file'), findsOneWidget);
  });

  testWidgets('a file with nothing new offers no restore', (tester) async {
    singleton.name = 'Ada';
    await pump(tester, file(logs: [log('here')]));
    await choose(tester);
    expect(find.text('Nothing to restore'), findsOneWidget);
    expect(find.text('Restore records'), findsNothing);
    expect(find.text('Choose a different file'), findsOneWidget);
  });

  testWidgets('the text of a message works as well', (tester) async {
    messenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => call.method == 'Clipboard.getData'
          ? <String, Object?>{
              'text': file(logs: [log('a')]),
            }
          : null,
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await pump(tester, null);
    await tester.tap(find.text('Paste backup text instead'));
    await tester.pumpAndSettle();
    expect(find.text('Symptom entries'), findsOneWidget);
    expect(find.text('Restore records'), findsOneWidget);
  });

  testWidgets('fits a small phone with large text', (tester) async {
    await pump(
      tester,
      file(logs: [log('a'), log('b')]),
      size: const Size(320, 640),
      textScale: 3,
    );
    await choose(tester);
    expect(tester.takeException(), isNull);
  });

  test('each kind says how many are new and what happens to the others', () {
    List<String> lines(RestoreCount count) {
      final restore = describeRestore(count);
      return [restore.added, ...restore.others];
    }

    expect(lines(const RestoreCount(added: 1)), ['1 new']);
    expect(lines(const RestoreCount(added: 0, alreadyHere: 9)), [
      'None new',
      '9 already on this device',
    ]);
    expect(
      lines(const RestoreCount(added: 900, alreadyHere: 100, tooMany: 40)),
      [
        '900 new',
        '100 already on this device',
        "Left out: 40 older results won't fit on this device",
      ],
    );
    expect(
      lines(
        const RestoreCount(added: 2, unreadable: 1, deleted: 3, tooMany: 1),
      ),
      [
        '2 new',
        "Left out: 1 can't be read, 3 deleted from your account, 1 older "
            "result won't fit on this device",
      ],
    );
  });

  testWidgets('a file that cannot be read whole is not called complete here', (
    tester,
  ) async {
    singleton.name = 'Ada';
    await pump(tester, file(logs: [log('here')]));
    await choose(tester);
    expect(find.textContaining('are already on your device'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    await pump(
      tester,
      file(
        logs: [
          log('here'),
          {'id': 'broken'},
        ],
      ),
    );
    await choose(tester);
    expect(find.text('Nothing to restore'), findsOneWidget);
    expect(find.textContaining('are already on your device'), findsNothing);
    expect(find.textContaining("Left out: 1 can't be read"), findsOneWidget);
  });

  test('an export file has a dated name that the sweep knows', () {
    expect(
      backupFileName(DateTime(2026, 3, 4)),
      'parkiwell-backup-2026-03-04.json',
    );
  });

  testWidgets('only a copy in a temporary folder is deleted', (tester) async {
    await tester.runAsync(() async {
      final temporary = Directory.systemTemp.createTempSync('picked');
      final own = Directory('build').existsSync()
          ? Directory('build')
          : Directory.current;
      final copy = File('${temporary.path}/backup.json')
        ..writeAsStringSync('x');
      final original = File('${own.path}/data-own-backup.json')
        ..writeAsStringSync('x');
      addTearDown(() {
        original.deleteSync();
        temporary.deleteSync(recursive: true);
      });
      await deletePickedCopy(copy.path);
      await deletePickedCopy(original.path);
      expect(copy.existsSync(), isFalse);
      expect(original.existsSync(), isTrue);
    });
  });
}
