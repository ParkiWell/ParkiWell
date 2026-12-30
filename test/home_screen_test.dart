import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Main/home.dart';
import 'package:parkiwell/Recovery/exercise.dart';
import 'package:parkiwell/home/next_step_hero.dart';
import 'package:parkiwell/Manage/symptom_trend_card.dart';
import 'package:parkiwell/home/today_timeline.dart';
import 'package:parkiwell/routes.dart';
import 'package:parkiwell/services/care_focus.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/widgets/app_page.dart';
import 'package:parkiwell/widgets/settle_touches.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'real_font.dart';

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
    // This also drops the comparison that was worked out from the records of
    // the test before.
    unawaited(singleton.setTherapyGoals(weeklySpeech: 4, weeklyPhysical: 4));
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
    expect(find.text('Scheduled for 8:00 AM, in 40 minutes'), findsOneWidget);

    await tapAndSave(tester, find.text('Mark as taken'));
    await waitFor(tester, () => shows('Dose recorded'));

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

    await waitFor(tester, () => shows("Today's medications are recorded"));
    expect(find.text('1 dose taken'), findsOneWidget);
    expect(find.text('Levodopa marked as taken at 7:20 AM'), findsOneWidget);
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
    addMedication('m1', 'Levodopa', '07:00');
    addMedication('m2', 'Rasagiline', '07:30');
    await pumpHome(tester);

    // The later dose has a button of its own in the day below.
    final target = inHero(find.text('Mark as taken'));
    final button = tester.getCenter(target);
    await tester.runAsync(() async {
      await tester.tapAt(button);
      await tester.tapAt(button);
    });
    await waitFor(tester, () => shows('Dose recorded'));
    await tester.runAsync(() => tester.tapAt(button));
    expect(singleton.medicationEvents, hasLength(1));

    // The next dose has just rolled in and is still settling.
    await waitFor(tester, () => shows('Scheduled for 7:30 AM, in 10 minutes'));
    await tapAndSave(tester, target);
    // The settling time can start on either clock.
    await tester.runAsync(() => Future<void>.delayed(NextStepHero.settle));
    await tester.pump(NextStepHero.settle);
    expect(singleton.medicationEvents, hasLength(1));

    await tapAndSave(tester, target);
    await waitFor(tester, () => singleton.medicationEvents.length == 2);
  });

  testWidgets('a second dose close to the first one asks once', (tester) async {
    addMedication('m1', 'Levodopa', '07:00,07:30');
    await pumpHome(tester);
    final target = inHero(find.text('Mark as taken'));
    await tapAndSave(tester, target);
    await waitFor(tester, () => shows('Scheduled for 7:30 AM, in 10 minutes'));
    await tester.runAsync(() => Future<void>.delayed(NextStepHero.settle));
    await tester.pump(NextStepHero.settle);

    await tapAndSave(tester, target);
    await waitFor(tester, () => shows('Record another dose?'));
    expect(
      find.text('Levodopa is already recorded as taken at 7:20 AM.'),
      findsOneWidget,
    );
    expect(singleton.medicationEvents, hasLength(1));
    await tester.pump(kTouchSettle * 2);
    await tapAndSave(tester, find.text('Record another dose'));
    await waitFor(tester, () => singleton.medicationEvents.length == 2);
    expect(statuses(), ['taken', 'taken']);
    await waitFor(tester, () => shows('Undo'));
  });

  // Large text puts the button of one medication where the button of another
  // one was before the page moved.
  for (final (width, scale) in const [
    (320.0, 1.5),
    (320.0, 2.0),
    (402.0, 2.0),
  ]) {
    testWidgets('a double tap in the day records one medication at width '
        '$width and text $scale', (tester) async {
      await loadAppFont();
      now = DateTime(2026, 12, 23, 14);
      const names = ['Rytary', 'Azilect', 'Amantadine', 'Ropinirole'];
      for (var i = 0; i < names.length; i++) {
        addMedication('m$i', names[i], '0${7 + i}:00');
      }
      final list = find.byType(TodayTimeline);
      final buttons = find.descendant(
        of: list,
        matching: find.widgetWithText(FilledButton, 'Mark as taken'),
      );

      for (var index = 0; index < 3; index++) {
        singleton.medicationEvents.clear();
        unawaited(
          singleton.setTherapyGoals(weeklySpeech: 4, weeklyPhysical: 4),
        );
        await tester.pumpWidget(const SizedBox());
        await pumpHome(tester, textScale: scale, size: Size(width, 874));
        // The part of the list that holds the button is built and in view.
        await tester.ensureVisible(buttons.at(index));
        await tester.pump(const Duration(milliseconds: 100));

        // A finger near the upper edge of the button.
        final point =
            tester.getTopLeft(buttons.at(index)) + const Offset(60, 8);
        await tester.runAsync(() => tester.tapAt(point));
        await waitFor(tester, () => shows('Undo'));
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 20));
        }
        await tester.runAsync(() async {
          await tester.tapAt(point);
          await Future<void>.delayed(const Duration(milliseconds: 60));
        });
        await tester.pump(const Duration(milliseconds: 400));
        expect(singleton.medicationEvents, hasLength(1), reason: names[index]);
        expect(
          find.text('Taken just now'),
          findsNothing,
          reason: 'The second tap must not open the recording options.',
        );
        // The pause can end on either clock.
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 1300)),
        );
        await tester.pump(const Duration(seconds: 3));
      }
    });
  }

  testWidgets('doses due together are named and recorded together', (
    tester,
  ) async {
    addMedication('m1', 'Levodopa', '08:00');
    addMedication('m2', 'Rasagiline', '08:00');
    await pumpHome(tester);

    expect(inHero(find.text('Levodopa')), findsOneWidget);
    expect(inHero(find.text('Rasagiline')), findsOneWidget);
    await tapAndSave(tester, find.text('Mark both as taken'));
    await waitFor(tester, () => shows('2 doses recorded'));

    expect(statuses(), ['taken', 'taken']);
    expect(
      find.text('Levodopa and Rasagiline marked as taken at 7:20 AM'),
      findsOneWidget,
    );
  });

  testWidgets('an overdue dose can be recorded at its scheduled time', (
    tester,
  ) async {
    now = DateTime(2026, 12, 23, 10);
    addMedication('m1', 'Levodopa', '08:00');
    await pumpHome(tester);

    expect(inHero(find.text('Scheduled for 8:00 AM')), findsOneWidget);
    expect(inHero(find.text('Not recorded')), findsOneWidget);
    await tapAndSave(tester, find.text('Taken earlier or skipped'));
    await tester.pumpAndSettle();
    await tapAndSave(tester, find.text('Taken at 8:00 AM'));
    await waitFor(tester, () => singleton.medicationEvents.isNotEmpty);
    await tester.pump(NextStepHero.settle);

    final event = singleton.medicationEvents.single;
    expect(
      DateTime.parse(event['taken_at'] as String).toLocal(),
      DateTime(2026, 12, 23, 8),
    );
  });

  testWidgets('the day does not repeat the dose on the card', (tester) async {
    now = DateTime(2026, 12, 23, 10);
    addMedication('m1', 'Levodopa', '08:00');
    await pumpHome(tester);
    expect(find.text('Levodopa'), findsOneWidget);
    expect(inHero(find.text('Not recorded')), findsOneWidget);

    await tapAndSave(tester, find.text('Mark as taken'));
    await waitFor(tester, () => shows("Today's medications are recorded"));
    expect(
      find.descendant(
        of: find.byType(TodayTimeline),
        matching: find.text('Levodopa'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('one of two doses at the same time can be skipped', (
    tester,
  ) async {
    now = DateTime(2026, 12, 23, 10);
    addMedication('m1', 'Levodopa', '08:00');
    addMedication('m2', 'Rasagiline', '08:00');
    await pumpHome(tester);

    await tapAndSave(tester, find.text('Taken earlier or skipped'));
    await tester.pumpAndSettle();
    // The sheet lists both, and this leaves one of them out.
    await tester.tap(find.text('Levodopa').last);
    await tester.pumpAndSettle();
    await tapAndSave(tester, find.text('Mark as skipped'));
    await waitFor(
      tester,
      () => inHero(find.text('Rasagiline')).evaluate().isEmpty,
    );

    expect(singleton.medicationEvents.single['schedule_id'], 'm2');
    expect(statuses(), ['skipped']);
    expect(inHero(find.text('Levodopa')), findsOneWidget);
    expect(inHero(find.text('Rasagiline')), findsNothing);
  });

  testWidgets('a day with skipped doses does not call them taken', (
    tester,
  ) async {
    now = DateTime(2026, 12, 23, 20);
    addMedication('m1', 'Levodopa', '08:00,13:00');
    for (final (hour, status) in [(8, 'taken'), (13, 'skipped')]) {
      final at = DateTime(2026, 12, 23, hour).toUtc().toIso8601String();
      singleton.medicationEvents.add({
        'id': '$hour',
        'schedule_id': 'm1',
        'medication_name': 'Levodopa',
        'scheduled_at': at,
        'taken_at': status == 'taken' ? at : null,
        'status': status,
      });
    }
    await pumpHome(tester);
    expect(find.text('1 dose taken, 1 skipped'), findsOneWidget);
    expect(find.text('Next dose tomorrow at 8:00 AM'), findsOneWidget);
  });

  testWidgets('a note does not split one symptom into several', (tester) async {
    for (final (index, note) in ['left hand', 'at rest', 'tired'].indexed) {
      singleton.log.add(['0$index:10, 23 December 2026', 'Tremor: $note', '3']);
      singleton.logIDs.add('n$index');
    }
    await pumpHome(tester);
    expect(find.text('3 symptom entries'), findsOneWidget);
    expect(find.text('Tremor severity'), findsOneWidget);
    expect(find.text('Tremor'), findsNWidgets(3));
  });

  testWidgets('a line of the day records its dose directly', (tester) async {
    addMedication('m1', 'Levodopa', '08:00');
    addMedication('m2', 'Vitamin D');
    await pumpHome(tester);

    final handle = tester.ensureSemantics();
    await tapAndSave(tester, find.bySemanticsLabel('Mark Vitamin D as taken'));
    await waitFor(
      tester,
      () => find.bySemanticsLabel('Mark Vitamin D as taken').evaluate().isEmpty,
    );

    expect(singleton.medicationEvents.single['schedule_id'], 'm2');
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

    // The trends below the day name symptoms too.
    Finder inDay(String text) => find.descendant(
      of: find.byType(TodayTimeline),
      matching: find.text(text),
    );
    expect(inDay('Entry 0'), findsNothing);
    expect(inDay('Entry 5'), findsOneWidget);
    await tester.tap(find.text('View 5 earlier entries'));
    await tester.pump();
    expect(inDay('Entry 0'), findsOneWidget);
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

    expect(find.text('Scheduled for 8:00 AM, in 39 minutes'), findsOneWidget);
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

  testWidgets('every action is on Home whatever the health priorities are', (
    tester,
  ) async {
    for (final focus in [
      <CareFocus>{},
      {CareFocus.medications},
      {CareFocus.speech},
    ]) {
      await CareFocusStore.shared.save(focus);
      await tester.pumpWidget(const SizedBox());
      await pumpHome(tester, size: const Size(402, 874));
      for (final label in [
        'Log a symptom',
        'Movement sessions',
        'Speech sessions',
        'Motion Coach',
      ]) {
        expect(find.text(label), findsOneWidget, reason: '$label, $focus');
      }
    }
  });

  testWidgets('a suggestion fills its action and brings it to the top', (
    tester,
  ) async {
    Color? fill(String label) {
      final box = tester.widget<DecoratedBox>(
        find
            .ancestor(of: find.text(label), matching: find.byType(DecoratedBox))
            .first,
      );
      return (box.decoration as BoxDecoration).color;
    }

    double top(String label) => tester.getTopLeft(find.text(label)).dy;

    await CareFocusStore.shared.save({CareFocus.speech});
    await pumpHome(tester);
    expect(fill('Speech sessions'), AppTheme.lightColors.primary);
    expect(fill('Log a symptom'), AppTheme.lightColors.surfaceRaised);
    expect(top('Speech sessions'), lessThan(top('Motion Coach')));

    await CareFocusStore.shared.save({CareFocus.movement});
    await tester.pumpAndSettle();
    expect(top('Motion Coach'), lessThan(top('Movement sessions')));
  });

  testWidgets('movement sessions open the videos and not Motion Coach', (
    tester,
  ) async {
    await pumpHome(tester);
    await tester.tap(find.text('Movement sessions'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(ExerciseScreen), findsOneWidget);
  });

  testWidgets('too few records say so and draw no conclusion', (tester) async {
    singleton.recoverySessions.add({
      'id': 's1',
      'type': 'physical',
      'video_id': '4wB43bbSdm8',
      'title': 'Seated Workout',
      'completed_at': DateTime(2026, 12, 22, 9).toIso8601String(),
    });
    // Saving makes the store compare the records again.
    await tester.runAsync(() async {
      for (final hour in ['07', '08', '09']) {
        await singleton.saveLog('$hour:00, 22 December 2026', 'Tremor', 'Mild');
      }
    });
    await pumpHome(tester, size: const Size(402, 2600));
    expect(find.textContaining('enough comparable records'), findsOneWidget);
    expect(find.textContaining('what causes a symptom'), findsNothing);
  });

  testWidgets('a comparison is shown with what it cannot say', (tester) async {
    for (var day = 10; day < 20; day += 2) {
      singleton.recoverySessions.add({
        'id': 's$day',
        'type': 'physical',
        'video_id': '4wB43bbSdm8',
        'title': 'Seated Workout',
        'completed_at': DateTime(2026, 12, day, 9).toIso8601String(),
      });
    }
    await tester.runAsync(() async {
      for (var day = 10; day < 20; day++) {
        await singleton.saveLog('10:00, $day December 2026', 'Tremor', 'Mild');
      }
    });
    await pumpHome(tester, size: const Size(402, 2600));
    expect(find.textContaining('recorded practice session'), findsOneWidget);
    expect(find.textContaining('what causes a symptom'), findsOneWidget);
  });

  testWidgets('trends wait for data, then explain themselves', (tester) async {
    await pumpHome(tester);
    expect(find.text('Add your medications'), findsOneWidget);
    expect(find.byType(SymptomTrendCard), findsNothing);
    expect(find.text('No symptom entries yet'), findsOneWidget);

    singleton.log.add(['09:00, 20 December 2026', 'Tremor', 'Moderate']);
    singleton.logIDs.add('l1');
    await tester.pumpWidget(const SizedBox());
    await pumpHome(tester);
    expect(find.text('1 symptom entry'), findsOneWidget);
    final handle = tester.ensureSemantics();
    await tester.pump();
    expect(
      find.bySemanticsLabel(RegExp('Tremor severity, last 14 days')),
      findsOneWidget,
    );

    await tester.ensureVisible(find.text('1 year'));
    await tester.pump();
    await tester.tap(find.text('1 year'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      find.bySemanticsLabel(RegExp('Tremor severity, last 12 months')),
      findsOneWidget,
    );
    handle.dispose();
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
      for (var i = 0; i < 60 && !shows("This week's doses"); i++) {
        await tester.drag(find.byType(PageScroll), const Offset(0, -420));
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(tester.takeException(), isNull);
      expect(find.text("This week's doses"), findsOneWidget);
    });
  }
}
