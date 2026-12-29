import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Main/home.dart';
import 'package:parkiwell/home/next_step_hero.dart';
import 'package:parkiwell/home/symptom_trend_card.dart';
import 'package:parkiwell/home/today_timeline.dart';
import 'package:parkiwell/routes.dart';
import 'package:parkiwell/services/care_focus.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Singleton singleton;
  late DateTime now;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    singleton = Singleton();
    singleton.log.clear();
    singleton.logIDs.clear();
    singleton.schedule.clear();
    singleton.scheduleIDs.clear();
    singleton.medicationEvents.clear();
    singleton.recoverySessions.clear();
    singleton.weeklyPhysicalExerciseGoal = 4;
    singleton.weeklySpeechExerciseGoal = 4;
    // A Wednesday.
    now = DateTime(2026, 12, 23, 7, 20);
    await CareFocusStore.shared.save({CareFocus.medications});
  });

  void addMedication(String id, String name, [String times = '']) {
    singleton.schedule.add([
      name,
      '1 tablet',
      'Everyday',
      if (times.isNotEmpty) times,
    ]);
    singleton.scheduleIDs.add(id);
  }

  Future<void> pumpHome(
    WidgetTester tester, {
    double textScale = 1,
    bool reduceMotion = false,
    Size size = const Size(402, 1600),
    ThemeMode mode = ThemeMode.light,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        darkTheme: AppTheme.darkTheme(),
        themeMode: mode,
        routes: namedRoutes,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: reduceMotion,
          ),
          child: child!,
        ),
        home: Scaffold(body: HomeScreen(readClock: () => now)),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 900));
  }

  Finder inHero(Finder finder) =>
      find.descendant(of: find.byType(NextStepHero), matching: finder);

  /// Runs in real time until [done], up to five seconds.
  ///
  /// The mutation journal and the encrypted cache are shared by all tests,
  /// so their work cannot run on the fake clock of one test. Timers started
  /// after a save are real for the same reason.
  Future<void> waitFor(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 250 && !done(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(done(), isTrue, reason: 'The expected change must arrive.');
  }

  Future<void> tapAndSave(WidgetTester tester, Finder target) async {
    final position = tester.getCenter(target);
    await tester.runAsync(() => tester.tapAt(position));
  }

  bool shows(String text) => find.text(text).evaluate().isNotEmpty;

  List<Object?> statuses() => [
    for (final event in singleton.medicationEvents) event['status'],
  ];

  testWidgets('the hero records the due dose in its slot and moves on', (
    tester,
  ) async {
    addMedication('m1', 'Levodopa', '08:00');
    await pumpHome(tester);

    expect(inHero(find.text('Levodopa')), findsOneWidget);
    expect(find.text('Due at 8:00 AM, in 40 minutes'), findsOneWidget);

    await tapAndSave(tester, find.text('Mark as taken'));
    await waitFor(tester, () => shows('Taken at 7:20 AM'));

    expect(
      tester.getSize(find.byType(NextStepHero)).width,
      402 - 2 * AppSpace.gutter,
      reason: 'The card keeps its width while the content changes.',
    );
    final event = singleton.medicationEvents.single;
    expect(event['status'], 'taken');
    expect(event['schedule_id'], 'm1');
    expect(
      DateTime.parse(event['scheduled_at'] as String).toLocal(),
      DateTime(2026, 12, 23, 8),
    );
    expect(DateTime.parse(event['taken_at'] as String).toLocal(), now);

    await waitFor(tester, () => shows('All done for today'));
    expect(find.text('Levodopa marked as taken'), findsOneWidget);
  });

  testWidgets('Undo opens the dose again on the same record', (tester) async {
    addMedication('m1', 'Levodopa', '08:00');
    await pumpHome(tester);
    await tapAndSave(tester, find.text('Mark as taken'));
    await waitFor(tester, () => shows('Undo'));

    await tester.pump(const Duration(milliseconds: 400));
    await tapAndSave(tester, find.text('Undo'));
    await waitFor(tester, () => !shows('Undo'));
    // The settling time can start on either clock.
    await tester.runAsync(() => Future<void>.delayed(NextStepHero.settle));
    await tester.pump(NextStepHero.settle);

    expect(statuses(), ['scheduled']);
    expect(find.text('Mark as taken'), findsOneWidget);

    await tapAndSave(tester, find.text('Mark as taken'));
    await waitFor(tester, () => shows('Undo'));
    expect(statuses(), ['taken']);
  });

  testWidgets('a double tap records one dose and spares the next one', (
    tester,
  ) async {
    addMedication('m1', 'Levodopa', '07:00,07:30');
    await pumpHome(tester);

    final button = tester.getCenter(find.text('Mark as taken'));
    await tester.runAsync(() async {
      await tester.tapAt(button);
      await tester.tapAt(button);
    });
    await waitFor(tester, () => shows('Taken at 7:20 AM'));
    await tester.runAsync(() => tester.tapAt(button));
    expect(singleton.medicationEvents, hasLength(1));

    // The next dose has just rolled in and is still settling.
    await waitFor(tester, () => shows('Due at 7:30 AM, in 10 minutes'));
    await tapAndSave(tester, find.text('Mark as taken'));
    // The settling time can start on either clock.
    await tester.runAsync(() => Future<void>.delayed(NextStepHero.settle));
    await tester.pump(NextStepHero.settle);
    expect(singleton.medicationEvents, hasLength(1));

    await tapAndSave(tester, find.text('Mark as taken'));
    await waitFor(tester, () => singleton.medicationEvents.length == 2);
  });

  testWidgets('doses due together are named and recorded together', (
    tester,
  ) async {
    addMedication('m1', 'Levodopa', '08:00');
    addMedication('m2', 'Rasagiline', '08:00');
    await pumpHome(tester);

    expect(inHero(find.text('Levodopa')), findsOneWidget);
    expect(inHero(find.text('Rasagiline')), findsOneWidget);
    await tapAndSave(tester, find.text('Mark both as taken'));
    await waitFor(tester, () => shows('Taken at 7:20 AM'));

    expect(statuses(), ['taken', 'taken']);
    expect(find.text('2 medications marked as taken'), findsOneWidget);
  });

  testWidgets('an overdue dose can be recorded as taken on time', (
    tester,
  ) async {
    now = DateTime(2026, 12, 23, 10);
    addMedication('m1', 'Levodopa', '08:00');
    await pumpHome(tester);

    expect(find.text('Was due at 8:00 AM'), findsOneWidget);
    await tapAndSave(tester, find.text('Took it earlier or skipped it'));
    await tester.pumpAndSettle();
    await tapAndSave(tester, find.text('Taken on time, at 8:00 AM'));
    await waitFor(tester, () => singleton.medicationEvents.isNotEmpty);
    await tester.pump(NextStepHero.settle);

    final event = singleton.medicationEvents.single;
    expect(
      DateTime.parse(event['taken_at'] as String).toLocal(),
      DateTime(2026, 12, 23, 8),
    );
  });

  testWidgets('a line of the day records its dose directly', (tester) async {
    addMedication('m1', 'Levodopa', '08:00');
    addMedication('m2', 'Vitamin D');
    await pumpHome(tester);

    final handle = tester.ensureSemantics();
    await tapAndSave(tester, find.bySemanticsLabel('Mark Vitamin D as taken'));
    await waitFor(tester, () => singleton.medicationEvents.isNotEmpty);
    await tester.pump(const Duration(milliseconds: 500));

    expect(singleton.medicationEvents.single['schedule_id'], 'm2');
    expect(find.bySemanticsLabel('Mark Vitamin D as taken'), findsNothing);
    expect(inHero(find.text('Levodopa')), findsOneWidget);
    handle.dispose();
  });

  testWidgets('a long finished morning folds and opens again', (tester) async {
    now = DateTime(2026, 12, 23, 12);
    for (var i = 0; i < 6; i++) {
      singleton.log.add(['0$i:10, 23 December 2026', 'Entry $i', 'Mild']);
      singleton.logIDs.add('l$i');
    }
    await pumpHome(tester);

    expect(find.text('Entry 0'), findsNothing);
    expect(find.text('Entry 5'), findsOneWidget);
    await tester.tap(find.text('Show 5 earlier today'));
    await tester.pump();
    expect(find.text('Entry 0'), findsOneWidget);
  });

  testWidgets('a new minute updates the countdown and nothing else', (
    tester,
  ) async {
    addMedication('m1', 'Levodopa', '08:00');
    await pumpHome(tester);

    final rebuilt = <Type>[];
    debugOnRebuildDirtyWidget = (element, _) =>
        rebuilt.add(element.widget.runtimeType);
    now = now.add(const Duration(minutes: 1));
    await tester.pump(const Duration(minutes: 1));
    debugOnRebuildDirtyWidget = null;

    expect(find.text('Due at 8:00 AM, in 39 minutes'), findsOneWidget);
    expect(rebuilt, isNot(contains(TodayTimeline)));
    expect(rebuilt, isNot(contains(HomeScreen)));
  });

  testWidgets('a notification without new health data rebuilds nothing', (
    tester,
  ) async {
    addMedication('m1', 'Levodopa', '08:00');
    await pumpHome(tester);

    var rebuilds = 0;
    debugOnRebuildDirtyWidget = (_, _) => rebuilds += 1;
    singleton.notifyListenersSafe();
    await tester.pump();
    await tester.pump();
    debugOnRebuildDirtyWidget = null;
    expect(rebuilds, 0);
  });

  testWidgets('trends wait for data, then explain themselves', (tester) async {
    await pumpHome(tester);
    expect(find.text('Add your first medication'), findsOneWidget);
    expect(find.byType(SymptomTrendCard), findsNothing);
    expect(
      find.text('Once you log a symptom, its trend will appear here.'),
      findsOneWidget,
    );

    singleton.log.add(['09:00, 20 December 2026', 'Tremor', 'Moderate']);
    singleton.logIDs.add('l1');
    await tester.pumpWidget(const SizedBox());
    await pumpHome(tester);
    final handle = tester.ensureSemantics();
    expect(
      find.text(
        'You logged one symptom in the last 14 days, and it was moderate.',
      ),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp('Severity of logged symptoms')),
      findsOneWidget,
    );
    handle.dispose();

    await tester.ensureVisible(find.text('Year'));
    await tester.pump();
    await tester.tap(find.text('Year'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('last 12 months'), findsOneWidget);
  });

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('a full day lays out at 200 percent text, ${mode.name}', (
      tester,
    ) async {
      addMedication('m1', 'Carbidopa-Levodopa extended release', '06:00,08:00');
      addMedication('m2', 'Rasagiline', '08:00');
      addMedication('m3', 'Vitamin D');
      singleton.log.add(['06:30, 23 December 2026', 'Tremor', 'Moderate']);
      singleton.logIDs.add('l1');
      singleton.recoverySessions.add({
        'id': 's1',
        'type': 'speech',
        'video_id': 'x',
        'title': 'Loud voice practice',
        'completed_at': DateTime(2026, 12, 23, 6, 40).toIso8601String(),
      });
      await pumpHome(
        tester,
        textScale: 2,
        size: const Size(320, 568),
        mode: mode,
        reduceMotion: true,
      );
      for (var i = 0; i < 60 && !shows('Your doses'); i++) {
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -420));
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(tester.takeException(), isNull);
      expect(find.text('Your doses'), findsOneWidget);
    });
  }
}
