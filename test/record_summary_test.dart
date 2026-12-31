import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Manage/record_summary.dart';
import 'package:parkiwell/Recovery/recovery_data.dart'
    show HistoryEntry, HistoryKind;
import 'package:parkiwell/services/saved_symptom.dart';
import 'package:parkiwell/services/symptom_trend.dart';
import 'package:parkiwell/services/today_plan.dart' show DoseRecord;
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/utils/log_timestamp.dart';
import 'package:parkiwell/widgets/modern_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final now = DateTime(2026, 12, 23, 12);
  SavedSymptom entry(DateTime? at, String text, String severity) =>
      SavedSymptom(
        id: '$at $text',
        storedTime: '',
        at: at,
        text: text,
        storedSeverity: severity,
      );
  DoseRecord dose(DateTime at, {bool taken = true}) =>
      DoseRecord(taken: taken, scheduledAt: at, takenAt: taken ? at : null);

  RecordSummary build({
    Set<SummaryPart> parts = const {...SummaryPart.values},
    List<SavedSymptom> symptoms = const [],
    List<MedicationRecords> medications = const [],
    List<HistoryEntry> sessions = const [],
    bool mayBeIncomplete = false,
  }) => RecordSummary.build(
    parts: parts,
    symptoms: symptoms,
    medications: medications,
    sessions: sessions,
    range: TrendRange.twoWeeks,
    now: now,
    formatTime: (time) =>
        '${time.hour}:${time.minute.toString().padLeft(2, '0')}',
    mayBeIncomplete: mayBeIncomplete,
  );
  HistoryEntry session(DateTime? at, HistoryKind kind) =>
      HistoryEntry(id: '$at', kind: kind, title: 'Session', completedAt: at);

  final symptoms = [
    entry(DateTime(2026, 12, 23, 9), 'Tremor: left hand', 'Mild'),
    entry(DateTime(2026, 12, 22, 9), 'Tremor', 'Severe'),
    entry(DateTime(2026, 12, 22, 8), 'Could not sleep', 'Moderate'),
    // The day before the period.
    entry(DateTime(2026, 12, 9, 23, 59), 'Pain', 'Severe'),
    entry(null, 'Pain', 'Severe'),
  ];
  final medications = <MedicationRecords>[
    (
      name: 'Levodopa, 100 mg',
      doses: [
        dose(DateTime(2026, 12, 23, 8)),
        dose(DateTime(2026, 12, 22, 8)),
        dose(DateTime(2026, 12, 21, 8), taken: false),
        dose(DateTime(2026, 12, 1, 8)),
      ],
    ),
    (name: 'Rasagiline', doses: [dose(DateTime(2026, 12, 1, 8))]),
  ];

  final sessions = [
    session(DateTime(2026, 12, 22, 9), HistoryKind.speechVideo),
    session(DateTime(2026, 12, 22, 10), HistoryKind.movementVideo),
    session(DateTime(2026, 12, 22, 11), HistoryKind.movementVideo),
    session(DateTime(2026, 11, 22, 11), HistoryKind.exercise),
    session(null, HistoryKind.movementVideo),
  ];

  test('the text states the period, the counts, and what it is not', () {
    final text = build(
      symptoms: symptoms,
      medications: medications,
      sessions: sessions,
    ).text;
    expect(text, '''
ParkiWell health summary
December 10, 2026 to December 23, 2026

This summary lists health information that a person recorded in the ParkiWell app. It is not a clinical assessment.
If a day has no record, nothing was entered. This does not mean that there were no symptoms or that a dose was missed.

Symptoms
3 symptom entries on 2 days
Severity is the person's own rating, from very mild to very severe.
Tremor: 2 entries on 2 days (1 mild, 1 severe)
Other notes: 1 entry on 1 day (1 moderate)
1 entry without a readable date is not included.

Doses
Levodopa, 100 mg: 2 taken, 1 skipped
Doses without a record are not counted.

Practice sessions
Movement videos: 2 sessions on 1 day
Speech videos: 1 session on 1 day

Symptom entries by day

Wednesday, December 23, 2026
9:00: Tremor, mild
Note: left hand

Tuesday, December 22, 2026
9:00: Tremor, severe
8:00: Other notes, moderate
Note: Could not sleep
''');
  });

  test('notes can be left out, also from an entry that is only a note', () {
    final text = build(
      parts: {SummaryPart.symptoms},
      symptoms: symptoms,
      medications: medications,
      sessions: sessions,
    ).text;
    expect(text, isNot(contains('left hand')));
    expect(text, isNot(contains('Could not sleep')));
    expect(text, contains('8:00: Other notes, moderate'));
    // Records that were not selected do not appear, even as a heading.
    expect(text, isNot(contains('Levodopa')));
    expect(text, isNot(contains('Doses')));
    expect(text, isNot(contains('Practice sessions')));
  });

  test('own words and missing ratings are said and never turned into a '
      'level', () {
    final text = build(
      parts: {SummaryPart.symptoms},
      symptoms: [
        entry(DateTime(2026, 12, 23, 9), 'Tremor', 'Mild'),
        entry(DateTime(2026, 12, 22, 9), 'Tremor', 'Worse than usual'),
        entry(DateTime(2026, 12, 22, 8), 'Tremor', '4'),
        entry(DateTime(2026, 12, 21, 8), 'Tremor', ''),
      ],
    ).text;
    expect(
      text,
      contains('4 entries on 3 days (1 mild, 2 in own words, 1 not rated)'),
    );
    expect(text, contains('very severe, or in their own words.'));
    expect(text, contains('9:00: Tremor, “Worse than usual”\n'));
    expect(text, contains('8:00: Tremor, “4”\n'));
    expect(text, contains('8:00: Tremor, not rated\n'));
  });

  test('doses are listed under the name they were recorded with', () {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final singleton = Singleton();
    void clear() {
      singleton.schedule.clear();
      singleton.scheduleIDs.clear();
      singleton.medicationEvents.clear();
    }

    clear();
    addTearDown(clear);
    // The dose and the name were edited after the first record.
    singleton.schedule.add(['Levodopa XR', '2 tablets', 'Everyday', '08:00']);
    singleton.scheduleIDs.add('a');
    for (final (index, name) in ['Levodopa', 'Levodopa XR'].indexed) {
      final at = DateTime(2026, 12, 20 + index, 8).toUtc().toIso8601String();
      singleton.medicationEvents.add({
        'id': '$index',
        'schedule_id': 'a',
        'medication_name': name,
        'scheduled_at': at,
        'taken_at': at,
        'status': 'taken',
      });
    }
    expect(
      [
        for (final medication in readMedicationRecords(singleton))
          (medication.name, medication.doses.length),
      ],
      [('Levodopa', 1), ('Levodopa XR', 1)],
    );
  });

  test('a period without records and an incomplete history say so', () {
    final summary = build(mayBeIncomplete: true);
    expect(summary.isEmpty, isTrue);
    expect(summary.text, contains('No symptom entries in this period'));
    expect(summary.text, contains('No doses recorded in this period'));
    expect(summary.text, contains('No completed sessions in this period'));
    expect(summary.text, contains('only the most recent records'));
  });

  group('the page', () {
    const share = MethodChannel('dev.fluttercommunity.plus/share');
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late Singleton singleton;
    late Directory folder;
    late List<String> shared;

    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      singleton = Singleton();
      singleton.log.clear();
      singleton.logIDs.clear();
      singleton.medicationEvents.clear();
      folder = Directory.systemTemp.createTempSync('summary');
      shared = [];
      messenger.setMockMethodCallHandler(paths, (_) async => folder.path);
      messenger.setMockMethodCallHandler(share, (call) async {
        final paths = (call.arguments as Map)['paths'] as List;
        shared.add(File(paths.single as String).readAsStringSync());
        return '';
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(paths, null);
        messenger.setMockMethodCallHandler(share, null);
        folder.deleteSync(recursive: true);
      });
    });

    Future<void> open(WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(402, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: const RecordSummaryScreen(),
        ),
      );
      await tester.pump();
    }

    Future<void> select(WidgetTester tester, String part) async {
      await tester.tap(find.text(part));
      await tester.pump();
    }

    Future<void> tapShare(WidgetTester tester) async {
      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(ModernButton, 'Share summary'));
        await Future<void>.delayed(const Duration(milliseconds: 150));
      });
      await tester.pump();
    }

    testWidgets('shares what the preview shows, and only after a tap', (
      tester,
    ) async {
      singleton.log.add([
        formatLogTimestamp(DateTime.now()),
        'Tremor: left hand',
        'Mild',
      ]);
      singleton.logIDs.add('a');
      await open(tester);
      // Nothing is included, and nothing can be shared, before a choice.
      expect(find.text('Share summary'), findsNothing);
      expect(find.textContaining('Tremor'), findsNothing);

      await select(tester, 'Symptom entries');
      expect(find.textContaining('Tremor, mild'), findsOneWidget);
      expect(find.text('Note: left hand'), findsNothing);
      await select(tester, 'Symptom notes');
      expect(find.text('Note: left hand'), findsOneWidget);
      await select(tester, 'Symptom notes');
      expect(shared, isEmpty);
      await tapShare(tester);
      expect(shared.single, contains('Tremor, mild'));
      expect(shared.single, isNot(contains('left hand')));
      // Closing the share sheet leaves no readable copy behind.
      expect(folder.listSync(), isEmpty);
    });

    testWidgets('a failure is reported', (tester) async {
      singleton.log.add([formatLogTimestamp(DateTime.now()), 'Tremor', 'Mild']);
      singleton.logIDs.add('a');
      messenger.setMockMethodCallHandler(
        share,
        (_) => throw PlatformException(code: 'no'),
      );
      await open(tester);
      await select(tester, 'Symptom entries');
      await tapShare(tester);
      expect(folder.listSync(), isEmpty);
      expect(find.textContaining("Couldn't share the summary"), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    testWidgets('an empty period offers nothing to share', (tester) async {
      await open(tester);
      await select(tester, 'Symptom entries');
      expect(find.text('Share summary'), findsNothing);
      expect(find.text('No symptom entries in this period'), findsOneWidget);
    });
  });
}
