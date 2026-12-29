import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Main/manage.dart';
import 'package:parkiwell/Manage/editLog.dart';
import 'package:parkiwell/Manage/editSchedule.dart';
import 'package:parkiwell/Manage/log.dart';
import 'package:parkiwell/Manage/medication_detail_screen.dart';
import 'package:parkiwell/Manage/schedule.dart';
import 'package:parkiwell/Manage/settling_recorder.dart';
import 'package:parkiwell/routes.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/widgets/modern_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Singleton singleton;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    singleton = Singleton();
    singleton.log.clear();
    singleton.logIDs.clear();
    singleton.schedule.clear();
    singleton.scheduleIDs.clear();
    singleton.medicationEvents.clear();
  });

  Future<void> waitInRealTime(WidgetTester tester, Duration time) async {
    await tester.runAsync(() => Future<void>.delayed(time));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
  }

  /// Taps something that saves, or opens a dialog whose answer saves. The
  /// store chains its writes across tests, so they run on the real clock and
  /// never stay behind in a fake one.
  Future<void> tapLive(WidgetTester tester, Finder finder) async {
    await tester.runAsync(() async {
      await tester.tap(finder);
      await Future<void>.delayed(const Duration(milliseconds: 60));
    });
    await waitInRealTime(tester, const Duration(milliseconds: 20));
  }

  /// Waits until the recorder accepts the next dose.
  Future<void> settle(WidgetTester tester) async {
    await waitInRealTime(
      tester,
      SettlingRecorder.settle + const Duration(milliseconds: 50),
    );
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> pumpScreen(
    WidgetTester tester,
    Widget screen, {
    Size size = const Size(402, 1400),
    double textScale = 1,
    bool dark = false,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: dark ? AppTheme.darkTheme() : AppTheme.lightTheme(),
        onGenerateRoute: onGenerateAppRoute,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(body: screen),
      ),
    );
    // The entrance starts on the first frame and ends well inside a second.
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 900));
  }

  /// Opens [screen] above a page, so that finishing it has a way back.
  Future<void> openScreen(WidgetTester tester, Widget screen) async {
    await pumpScreen(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => screen)),
          child: const Text('Start page'),
        ),
      ),
    );
    await tester.tap(find.text('Start page'));
    await tester.pumpAndSettle();
  }

  void addMedication(String id, String name, {String times = ''}) {
    singleton.schedule.add([name, '', 'Everyday', if (times != '') times]);
    singleton.scheduleIDs.add(id);
  }

  void addSymptom(String id, String time, String text, String severity) {
    singleton.log.add([time, text, severity]);
    singleton.logIDs.add(id);
  }

  group('Health tab', () {
    testWidgets('records a dose with one tap', (tester) async {
      addMedication('a', 'Levodopa');
      await pumpScreen(tester, const ManageScreen());
      expect(find.text('Levodopa'), findsOneWidget);

      await tapLive(tester, find.widgetWithText(ModernButton, 'Mark as taken'));

      expect(singleton.medicationEvents.single['status'], 'taken');
      expect(find.text('Levodopa marked as taken'), findsOneWidget);
      await settle(tester);
      expect(find.text("Today's medications are recorded"), findsOneWidget);
      expect(find.text('1 dose taken'), findsOneWidget);

      await tapLive(tester, find.text('Undo'));
      expect(singleton.medicationEvents.single['status'], 'scheduled');
      expect(
        find.widgetWithText(ModernButton, 'Mark as taken'),
        findsOneWidget,
      );
    });

    testWidgets('a double tap never marks the dose that comes next', (
      tester,
    ) async {
      // Two times keep two separate cards. Both have passed or are open all
      // day whatever the hour of the test run.
      addMedication('a', 'Levodopa');
      addMedication('b', 'Rasagiline', times: '00:00');
      await pumpScreen(tester, const ManageScreen());

      final target = tester.getCenter(
        find.widgetWithText(ModernButton, 'Mark as taken'),
      );
      for (var i = 0; i < 2; i++) {
        await tester.runAsync(() async {
          await tester.tapAt(target);
          await Future<void>.delayed(const Duration(milliseconds: 60));
        });
        await tester.pump();
        await tester.pump();
      }
      expect(singleton.medicationEvents, hasLength(1));

      await settle(tester);
      await tapLive(tester, find.widgetWithText(ModernButton, 'Mark as taken'));
      expect(singleton.medicationEvents, hasLength(2));
      expect(
        {for (final event in singleton.medicationEvents) event['schedule_id']},
        {'a', 'b'},
      );
    });

    testWidgets('a skip binds to its planned time and can be corrected', (
      tester,
    ) async {
      addMedication('a', 'Levodopa', times: '00:00');
      await pumpScreen(tester, const ManageScreen());

      await tapLive(tester, find.text('Other recording options'));
      await tester.pumpAndSettle();
      await tapLive(tester, find.text('Mark as skipped'));
      final event = singleton.medicationEvents.single;
      final now = DateTime.now();
      expect(event['status'], 'skipped');
      expect(
        DateTime.parse(event['scheduled_at'] as String).toLocal(),
        DateTime(now.year, now.month, now.day),
      );

      await settle(tester);
      await tapLive(tester, find.text('Skipped'));
      await tester.pumpAndSettle();
      await tapLive(tester, find.textContaining('Change to taken'));
      expect(singleton.medicationEvents.single['status'], 'taken');
      await settle(tester);
    });

    testWidgets('follows the records without a rebuild from the shell', (
      tester,
    ) async {
      await pumpScreen(tester, const ManageScreen());
      expect(find.text('Recent symptoms'), findsNothing);

      await tester.runAsync(
        () => singleton.saveLog('08:30, 12 February 2026', 'Sleep', 'Mild'),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('Recent symptoms'), findsOneWidget);
      expect(find.text('Sleep'), findsOneWidget);
    });

    testWidgets('a symptom tile opens the form with that symptom chosen', (
      tester,
    ) async {
      await pumpScreen(tester, const ManageScreen());
      await tester.tap(find.text('Stiffness'));
      await tester.pumpAndSettle();

      final form = tester.widget<EditLogScreen>(find.byType(EditLogScreen));
      expect(form.initialSymptom, 'Stiffness');
    });
  });

  group('symptom form', () {
    testWidgets('saves a chosen symptom and returns to where it was opened', (
      tester,
    ) async {
      await openScreen(tester, const EditLogScreen());
      await tester.tap(find.text('Tremor'));
      await tester.tap(find.text('Severe'));
      await tester.enterText(find.byType(TextField), 'left hand');
      await tapLive(tester, find.text('Save symptom'));

      expect(singleton.log.single.sublist(1), ['Tremor: left hand', 'Severe']);
      await tester.pumpAndSettle();
      expect(find.text('Start page'), findsOneWidget);
      expect(find.text('Tremor logged'), findsOneWidget);

      await tapLive(tester, find.text('Undo'));
      expect(singleton.log, isEmpty);
    });

    testWidgets('asks for a symptom next to the choices', (tester) async {
      await openScreen(tester, const EditLogScreen());
      await tester.tap(find.text('Save symptom'));
      // The error is felt as two taps, the second one a moment later.
      await tester.pump(const Duration(milliseconds: 120));
      expect(
        find.text('Select a symptom, or describe it in the notes.'),
        findsOneWidget,
      );
      expect(find.text('Select a severity.'), findsOneWidget);
      expect(singleton.log, isEmpty);

      await tester.tap(find.text('Mood'));
      await tester.pump();
      expect(find.textContaining('Select a symptom, or'), findsNothing);
    });

    testWidgets('an edit keeps the parts that were not touched', (
      tester,
    ) async {
      addSymptom('x', 'some other time', 'Shaky after lunch', '3');
      await openScreen(tester, const EditLogScreen(entryId: 'x'));
      expect(find.text('Hard to ignore'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Shaky after tea');
      await tapLive(tester, find.text('Save changes'));
      expect(singleton.log.single, ['some other time', 'Shaky after tea', '3']);
      expect(singleton.logIDs.single, 'x');
    });

    testWidgets('deleting asks first', (tester) async {
      addSymptom('x', '08:30, 12 February 2026', 'Tremor', 'Mild');
      await openScreen(tester, const EditLogScreen(entryId: 'x'));
      await tapLive(tester, find.text('Delete entry'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(singleton.log, hasLength(1));

      await tapLive(tester, find.text('Delete entry'));
      await tester.pumpAndSettle();
      await tapLive(tester, find.text('Delete'));
      expect(singleton.log, isEmpty);
    });

    testWidgets('a slide across the bars ticks once for each level', (
      tester,
    ) async {
      final ticks = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            ticks.add('${call.arguments}');
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await openScreen(tester, const EditLogScreen());
      ticks.clear();
      final start = tester.getCenter(find.bySemanticsLabel('Moderate, 3 of 5'));
      final gesture = await tester.startGesture(start);
      for (var i = 0; i < 16; i++) {
        await gesture.moveBy(const Offset(10, 0));
        await tester.pump();
      }
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.text('Severe enough to prevent daily activities'),
        findsOneWidget,
      );
      expect(ticks, hasLength(3));
    });
  });

  testWidgets('a long history builds only the rows on screen', (tester) async {
    for (var i = 0; i < 400; i++) {
      final day = (i % 28) + 1;
      addSymptom('id-$i', '08:30, $day February 2024', 'Entry $i', 'Mild');
    }
    await pumpScreen(tester, const LogScreen(), size: const Size(402, 874));
    expect(find.text('400 symptom entries'), findsOneWidget);
    expect(
      find.textContaining('Entry ', skipOffstage: false).evaluate().length,
      lessThan(20),
    );
  });

  group('medication form', () {
    testWidgets('saves days in week order and presets in clock order', (
      tester,
    ) async {
      await openScreen(tester, const EditScheduleScreen());
      await tester.enterText(find.byType(TextField).first, 'Levodopa');
      await tester.tap(find.text('Evening'));
      await tester.tap(find.text('Morning'));
      await tester.tap(find.text('Specific days'));
      await tester.pumpAndSettle();
      for (final day in ['Fri', 'Mon', 'Wed']) {
        await tester.tap(find.text(day));
      }
      await tester.pump();
      expect(
        find.text('Monday, Wednesday, and Friday at 8:00 AM and 6:00 PM'),
        findsOneWidget,
      );
      await tapLive(tester, find.text('Save medication'));

      expect(singleton.schedule.single, [
        'Levodopa',
        '',
        'Every Monday, Wednesday, Friday',
        '08:00,18:00',
      ]);
    });

    testWidgets('Save and add another starts clean', (tester) async {
      await openScreen(tester, const EditScheduleScreen());
      await tester.enterText(find.byType(TextField).first, 'Levodopa');
      await tester.tap(find.text('Morning'));
      await tapLive(tester, find.text('Save and add another'));
      expect(find.text('Levodopa added'), findsOneWidget);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Rasagiline');
      await tapLive(tester, find.text('Save medication'));
      expect(singleton.schedule.last, ['Rasagiline', '', 'Everyday']);

      await tester.pumpAndSettle();
      expect(find.text('Start page'), findsOneWidget);
      await tapLive(tester, find.text('Undo'));
      expect(singleton.schedule.single.first, 'Levodopa');
    });

    testWidgets('errors stand under their fields', (tester) async {
      await openScreen(tester, const EditScheduleScreen());
      await tester.tap(find.text('Specific days'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save medication'));
      await tester.pumpAndSettle();
      expect(find.text('Enter the medication name.'), findsOneWidget);
      expect(find.text('Select at least one day.'), findsOneWidget);
      expect(singleton.schedule, isEmpty);
    });

    testWidgets('an edit addresses the medication by id', (tester) async {
      addMedication('a', 'Levodopa', times: '08:00,10:30');
      await openScreen(tester, const EditScheduleScreen(scheduleId: 'a'));
      // A reload can move rows while the form is open.
      singleton.schedule.insert(0, ['Other', '', 'Everyday']);
      singleton.scheduleIDs.insert(0, 'b');
      await tester.enterText(find.byType(TextField).first, 'Levodopa 100 mg');
      await tapLive(tester, find.text('Save changes'));
      expect(singleton.schedule, [
        ['Other', '', 'Everyday'],
        ['Levodopa 100 mg', '', 'Everyday', '08:00,10:30'],
      ]);
    });

    testWidgets('free text from an earlier version is kept until changed', (
      tester,
    ) async {
      singleton.schedule.add(['Cream', '', 'Twice a day']);
      singleton.scheduleIDs.add('a');
      await openScreen(tester, const EditScheduleScreen(scheduleId: 'a'));
      await tapLive(tester, find.text('Save changes'));
      expect(singleton.schedule.single[2], 'Twice a day');
    });

    testWidgets('the keyboard never covers the save button', (tester) async {
      await pumpScreen(
        tester,
        const EditScheduleScreen(),
        size: const Size(402, 874),
      );
      tester.view.viewInsets = FakeViewPadding(
        bottom: 336 * tester.view.devicePixelRatio,
      );
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: const EditScheduleScreen(),
        ),
      );
      await tester.pumpAndSettle();
      final button = tester.getRect(
        find.widgetWithText(ModernButton, 'Save medication'),
      );
      expect(button.bottom, lessThanOrEqualTo(874 - 336));
    });
  });

  testWidgets('deleting a medication asks first', (tester) async {
    addMedication('a', 'Levodopa');
    await openScreen(tester, const MedicationDetailScreen(scheduleId: 'a'));
    await tapLive(tester, find.text('Delete medication'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(singleton.schedule, hasLength(1));

    await tapLive(tester, find.text('Delete medication'));
    await tester.pumpAndSettle();
    await tapLive(tester, find.text('Delete'));
    await tester.pumpAndSettle();
    expect(singleton.schedule, isEmpty);
    expect(find.text('Start page'), findsOneWidget);
  });

  group('layout and access', () {
    void fill() {
      addMedication('a', 'Levodopa', times: '08:00,13:00,18:00');
      addMedication(
        'b',
        'Carbidopa and levodopa extended release capsules 25 mg / 100 mg',
      );
      addSymptom('x', '08:30, 12 February 2026', 'Tremor: left hand', 'Mild');
    }

    const screens = <String, Widget>{
      'Health': ManageScreen(),
      'the symptom form': EditLogScreen(),
      'the symptom history': LogScreen(),
      'the medications list': ScheduleScreen(),
      'a medication': MedicationDetailScreen(scheduleId: 'a'),
      'the medication form': EditScheduleScreen(scheduleId: 'a'),
    };
    for (final MapEntry(:key, :value) in screens.entries) {
      testWidgets('$key fits a small phone with double-size text', (
        tester,
      ) async {
        fill();
        await pumpScreen(
          tester,
          value,
          size: const Size(320, 640),
          textScale: 2,
        );
        expect(tester.takeException(), isNull);
      });

      for (final dark in [false, true]) {
        testWidgets('$key meets the guidelines, dark: $dark', (tester) async {
          final handle = tester.ensureSemantics();
          fill();
          await pumpScreen(tester, value, dark: dark);
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          handle.dispose();
        });
      }
    }
  });
}
