import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Main/home.dart';
import 'package:parkiwell/Manage/medication_detail_screen.dart';
import 'package:parkiwell/home/dose_recorder.dart';
import 'package:parkiwell/home/medication_card.dart';
import 'package:parkiwell/home/today_timeline.dart';
import 'package:parkiwell/services/care_focus.dart';
import 'package:parkiwell/services/record_rows.dart' show MedicationRow;
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/widgets/app_page.dart';
import 'package:parkiwell/widgets/settle_touches.dart';

import 'home_bench.dart';
import 'phone.dart';
import 'real_font.dart';

/// Recording doses on Home. `home_sections_test.dart` covers which sections
/// there are and where they stand.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late HomeBench home;

  setUp(() {
    home = HomeBench();
    home.choose({CareFocus.medications});
  });

  Finder take() => home.inCard(find.text('Mark as taken'));

  testWidgets('the card records the due dose in its slot and confirms it', (
    tester,
  ) async {
    home.addMedication('m1', 'Levodopa', '08:00');
    await home.pump(tester);

    expect(home.inCard(find.text('Levodopa')), findsOneWidget);
    expect(
      find.text('Scheduled for 8:00\u00A0AM, in 40 minutes'),
      findsOneWidget,
    );

    await home.tapAndSave(tester, take());
    await waitUntil(tester, () => home.shows('Undo'));

    expect(
      tester.getSize(find.byType(MedicationCard)).width,
      402 - 2 * AppSpace.gutter,
      reason: 'The card keeps its width while the content changes.',
    );
    final event = home.store.medicationEvents.single;
    expect(event['status'], 'taken');
    expect(event['schedule_id'], 'm1');
    expect(
      DateTime.parse(event['scheduled_at'] as String).toLocal(),
      DateTime(2026, 12, 23, 8),
    );
    expect(DateTime.parse(event['taken_at'] as String).toLocal(), home.now);

    await tester.pump(const Duration(milliseconds: 400));
    expect(home.inCard(find.text('Taken at 7:20\u00A0AM')), findsOneWidget);
    expect(home.inCard(find.text('Levodopa')), findsOneWidget);
    expect(
      home.inCard(find.text("All of today's doses are recorded")),
      findsOneWidget,
    );
    expect(home.inCard(find.text('Mark as taken')), findsNothing);
  });

  testWidgets('Undo opens the dose again on the same record', (tester) async {
    home.addMedication('m1', 'Levodopa', '08:00');
    await home.pump(tester);
    await home.tapAndSave(tester, take());
    await waitUntil(tester, () => home.shows('Undo'));
    await home.wait(tester, DoseRecorder.defaultSettle);

    await home.tapAndSave(tester, find.text('Undo'));
    await waitUntil(tester, () => !home.shows('Undo'));
    await home.wait(tester, DoseRecorder.defaultSettle);

    expect(home.statuses, ['scheduled']);
    expect(take(), findsOneWidget);

    await home.tapAndSave(tester, take());
    await waitUntil(tester, () => home.shows('Undo'));
    expect(home.statuses, ['taken']);
  });

  testWidgets('the name in the card opens its medication', (tester) async {
    final semantics = tester.ensureSemantics();
    home.choose({CareFocus.symptoms}, first: CareFocus.symptoms);
    home.addMedication('m1', 'Levodopa', '08:00');
    await home.pump(tester);
    final name = home.inCard(find.text('Levodopa'));
    expect(
      tester.getSemantics(name),
      isSemantics(
        label: '8:00\u00A0AM, in 40 minutes\nLevodopa\n1 tablet',
        hint: 'Opens this medication',
        isButton: true,
        isHeader: true,
        hasTapAction: true,
      ),
    );
    final target = find.ancestor(of: name, matching: find.byType(InkWell));
    expect(tester.getSize(target.first).height, greaterThanOrEqualTo(48));
    await tester.tap(home.inCard(find.text('1 tablet')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<MedicationDetailScreen>(find.byType(MedicationDetailScreen))
          .scheduleId,
      'm1',
    );
    expect(home.store.medicationEvents, isEmpty);
    semantics.dispose();
  });

  testWidgets('two names in the card open nothing', (tester) async {
    home.addMedication('m1', 'Levodopa', '08:00');
    home.addMedication('m2', 'Rasagiline', '08:00');
    await home.pump(tester);
    await tester.tap(home.inCard(find.text('Rasagiline')));
    await tester.pumpAndSettle();
    expect(find.byType(MedicationDetailScreen), findsNothing);
  });

  testWidgets('a dose as needed does not complete the day', (tester) async {
    home.now = DateTime(2026, 12, 23, 10);
    home.store.schedule.add(['Rescue', '', MedicationRow.asNeeded]);
    home.store.scheduleIDs.add('r');
    home.addDose('r', 'Rescue', DateTime(2026, 12, 23, 9, 10, 0, 1));
    await home.pump(tester);
    expect(home.inCard(find.text('No doses scheduled today')), findsOneWidget);
    expect(find.text("All of today's doses are recorded"), findsNothing);
  });

  group('the message after an answer in the day', () {
    Finder inMessage(Finder finder) =>
        find.descendant(of: find.byType(SnackBar), matching: finder);

    Map<Object?, Object?> statuses() => {
      for (final event in home.store.medicationEvents)
        event['medication_name']: event['status'],
    };

    /// Records Levodopa in the day while the card asks for Rasagiline.
    Future<void> takeLevodopa(WidgetTester tester) async {
      home.now = DateTime(2026, 12, 23, 10);
      home.addMedication('m1', 'Levodopa', '08:00');
      home.addMedication('m2', 'Rasagiline', '09:00');
      await home.pump(tester);
      await home.tapAndSave(
        tester,
        home.inDay(find.widgetWithText(OutlinedButton, 'Mark as taken')),
      );
      final message = inMessage(
        find.textContaining('Levodopa marked as taken'),
      );
      await waitUntil(tester, () => message.evaluate().isNotEmpty);
      await home.wait(tester, DoseRecorder.defaultSettle);
    }

    testWidgets('takes back the dose that it names, and no later one', (
      tester,
    ) async {
      await takeLevodopa(tester);
      await home.tapAndSave(tester, take());
      await waitUntil(tester, () => home.store.medicationEvents.length == 2);
      await home.wait(tester, DoseRecorder.defaultSettle);

      await home.tapAndSave(tester, inMessage(find.text('Undo')));
      await waitUntil(tester, () => home.statuses.contains('scheduled'));
      await home.wait(tester, DoseRecorder.defaultSettle);
      expect(statuses(), {'Levodopa': 'scheduled', 'Rasagiline': 'taken'});
      // The message has to leave before the page does.
      await tester.pumpAndSettle();
    });

    testWidgets('closes once the dose has a later change', (tester) async {
      await takeLevodopa(tester);
      await tester.runAsync(
        () => home.store.changeDose(
          home.store.medicationEvents.single['id'] as String,
          mark: DoseMark.skipped,
          now: home.now,
        ),
      );
      await waitForSaves(tester);
      await home.wait(tester, DoseRecorder.defaultSettle);
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      expect(statuses(), {'Levodopa': 'skipped'});
    });
  });

  testWidgets('the way back leaves after a few minutes', (tester) async {
    home.addMedication('m1', 'Levodopa', '08:00,12:00');
    await home.pump(tester);
    await home.tapAndSave(tester, take());
    await waitUntil(tester, () => home.shows('Undo'));
    await tester.pump(const Duration(milliseconds: 400));
    final height = tester.getSize(find.byType(MedicationCard)).height;

    home.now = home.now.add(DoseReceipt.lifetime);
    await tester.pump(const Duration(minutes: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Undo'), findsNothing);
    expect(
      home.inCard(find.text('Next dose at 12:00\u00A0PM')),
      findsOneWidget,
    );
    expect(tester.getSize(find.byType(MedicationCard)).height, height);
  });

  // With one dose, the confirmation with "Undo" takes the place of the button.
  testWidgets('a second tap does not take the answer back', (tester) async {
    home.addMedication('m1', 'Levodopa', '08:00');
    await home.pump(tester);
    await home.tapAndSave(tester, take());
    await waitUntil(tester, () => home.shows('Undo'));
    await tester.pump(const Duration(milliseconds: 400));

    final undo = tester.getCenter(find.text('Undo'));
    await tester.runAsync(() async {
      await tester.tapAt(undo);
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump(const Duration(milliseconds: 100));
    expect(home.statuses, ['taken']);
    expect(find.text('Undo'), findsOneWidget);
  });

  testWidgets('a screen reader can undo an answer at once', (tester) async {
    final semantics = tester.ensureSemantics();
    home.addMedication('a', 'Levodopa', '07:00');
    await home.pump(tester);
    await home.tapAndSave(tester, home.inCard(find.text('Mark as taken')));
    final undo = home.inCard(find.text('Undo'));
    await waitUntil(tester, () => undo.evaluate().isNotEmpty);
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      tester.getSemantics(undo),
      isSemantics(hasTapAction: true, isButton: true),
    );
    semantics.dispose();
    await home.wait(tester, DoseRecorder.defaultSettle);
  });

  testWidgets('a double tap records one dose and spares the next one', (
    tester,
  ) async {
    home.addMedication('m1', 'Levodopa', '07:00');
    home.addMedication('m2', 'Rasagiline', '07:30');
    await home.pump(tester);
    expect(home.visible('1 more dose to record'), findsOneWidget);

    final button = tester.getCenter(take());
    await tester.runAsync(() async {
      await tester.tapAt(button);
      await tester.tapAt(button);
    });
    await waitUntil(
      tester,
      () =>
          home.inCard(find.text('Taken at 7:20\u00A0AM')).evaluate().isNotEmpty,
    );
    await tester.runAsync(() => tester.tapAt(button));
    expect(home.store.medicationEvents, hasLength(1));

    // The next dose has just rolled in and is still settling.
    await waitUntil(
      tester,
      () => home.shows('Scheduled for 7:30\u00A0AM, in 10 minutes'),
    );
    await tester.runAsync(() => tester.tapAt(button));
    await home.wait(tester, kTouchSettle);
    expect(home.store.medicationEvents, hasLength(1));
    expect(
      home.inCard(find.text('Levodopa marked as taken at 7:20\u00A0AM')),
      findsOneWidget,
    );

    await tester.runAsync(() => tester.tapAt(button));
    await waitUntil(tester, () => home.store.medicationEvents.length == 2);
  });

  testWidgets('a screen reader hears only the question on the card', (
    tester,
  ) async {
    home.now = DateTime(2026, 12, 23, 10);
    home.addMedication('m1', 'Levodopa', '08:00');
    home.addMedication('m2', 'Rasagiline', '09:00');
    final handle = tester.ensureSemantics();
    await home.pump(tester);
    expect(home.inCard(find.text('Rasagiline')), findsOneWidget);
    expect(home.inCard(find.text('Levodopa')), findsNothing);
    expect(find.semantics.byLabel('Mark as taken'), findsOne);
    expect(find.semantics.byLabel('Other options for Rasagiline'), findsOne);
    handle.dispose();
  });

  testWidgets('a second dose close to the first one asks once', (tester) async {
    home.addMedication('m1', 'Levodopa', '07:00,07:30');
    await home.pump(tester);
    final button = tester.getCenter(take());
    await home.tapAndSave(tester, take());
    await waitUntil(
      tester,
      () => home.shows('Scheduled for 7:30\u00A0AM, in 10 minutes'),
    );
    await home.wait(tester, kTouchSettle);

    await tester.runAsync(() => tester.tapAt(button));
    await waitUntil(tester, () => home.shows('Is this a separate dose?'));
    expect(
      find.text('You already recorded Levodopa as taken at 7:20\u00A0AM.'),
      findsOneWidget,
    );
    expect(home.store.medicationEvents, hasLength(1));
    await tester.pump(kTouchSettle * 2);
    await home.tapAndSave(tester, find.text('Record a separate dose'));
    await waitUntil(tester, () => home.store.medicationEvents.length == 2);
    expect(home.statuses, ['taken', 'taken']);
    await waitUntil(tester, () => home.shows('Undo'));
  });

  testWidgets('the question about a second dose tells two medications with '
      'one name apart', (tester) async {
    home.addMedication('m1', 'Levodopa', '07:00', '100 mg');
    home.addMedication('m2', 'Levodopa', '07:30', '25 mg');
    home.addDose('m1', 'Levodopa', DateTime(2026, 12, 23, 7));
    await home.pump(tester);
    await home.tapAndSave(tester, take());
    await waitUntil(tester, () => home.shows('Is this a separate dose?'));
    expect(
      find.text(
        'You already recorded Levodopa (100 mg) as taken at 7:00\u00A0AM.',
      ),
      findsOneWidget,
    );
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
      home.now = DateTime(2026, 12, 23, 14);
      const names = ['Rytary', 'Azilect', 'Amantadine', 'Ropinirole'];
      for (var i = 0; i < names.length; i++) {
        home.addMedication('m$i', names[i], '0${7 + i}:00');
      }
      // The last one is on the card, which has the button for it.
      final buttons = home.inDay(
        find.widgetWithText(OutlinedButton, 'Mark as taken'),
      );

      for (var index = 0; index < 3; index++) {
        home.store.medicationEvents.clear();
        await tester.runAsync(
          () => home.store.setTherapyGoals(
            weeklySpeech: index,
            weeklyPhysical: index,
          ),
        );
        await home.pump(tester, textScale: scale, size: Size(width, 874));
        // The part of the list that holds the button is built and in view.
        await tester.scrollUntilVisible(
          buttons.at(index),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(buttons.at(index));
        await tester.pump(const Duration(milliseconds: 100));

        // A finger near the upper edge of the button.
        final point =
            tester.getTopLeft(buttons.at(index)) + const Offset(60, 8);
        await tester.runAsync(() => tester.tapAt(point));
        await waitUntil(tester, () => home.shows('Undo'));
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 20));
        }
        await tester.runAsync(() async {
          await tester.tapAt(point);
          await Future<void>.delayed(const Duration(milliseconds: 60));
        });
        await tester.pump(const Duration(milliseconds: 400));
        expect(
          home.store.medicationEvents.single['schedule_id'],
          'm$index',
          reason: names[index],
        );
        expect(
          find.text('Mark as taken now'),
          findsNothing,
          reason: 'The second tap must not open the recording options.',
        );
        await home.wait(tester, const Duration(milliseconds: 1300));
        await tester.pump(const Duration(seconds: 3));
      }
    });
  }

  testWidgets('doses due together are named and recorded together', (
    tester,
  ) async {
    home.addMedication('m1', 'Levodopa', '08:00');
    home.addMedication('m2', 'Rasagiline', '08:00');
    await home.pump(tester);

    expect(home.inCard(find.text('Levodopa')), findsOneWidget);
    expect(home.inCard(find.text('Rasagiline')), findsOneWidget);
    await home.tapAndSave(tester, find.text('Mark both as taken'));
    await waitUntil(tester, () => home.shows('Undo'));

    expect(home.statuses, ['taken', 'taken']);
    expect(home.inCard(find.text('Levodopa and Rasagiline')), findsOneWidget);
  });

  testWidgets('an overdue dose can be recorded at its scheduled time', (
    tester,
  ) async {
    home.now = DateTime(2026, 12, 23, 10);
    home.addMedication('m1', 'Levodopa', '08:00');
    await home.pump(tester);

    expect(
      home.inCard(find.text('Scheduled for 8:00\u00A0AM')),
      findsOneWidget,
    );
    expect(home.inCard(find.text('Not recorded yet')), findsOneWidget);
    await home.tapAndSave(tester, find.text('Other options'));
    await tester.pumpAndSettle();
    await home.tapAndSave(tester, find.text('Mark as taken at 8:00\u00A0AM'));
    await waitUntil(tester, () => home.store.medicationEvents.isNotEmpty);
    await tester.pump(kTouchSettle);

    final event = home.store.medicationEvents.single;
    expect(
      DateTime.parse(event['taken_at'] as String).toLocal(),
      DateTime(2026, 12, 23, 8),
    );
  });

  testWidgets('a skipped dose is confirmed as skipped and never as taken', (
    tester,
  ) async {
    home.now = DateTime(2026, 12, 23, 10);
    home.addMedication('m1', 'Levodopa', '08:00');
    await home.pump(tester);
    await home.tapAndSave(tester, find.text('Other options'));
    await tester.pumpAndSettle();
    await home.tapAndSave(tester, find.text('Mark as skipped'));
    await waitUntil(tester, () => home.shows('Undo'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(home.inCard(find.text('Marked as skipped')), findsOneWidget);
    expect(find.textContaining('Taken at'), findsNothing);
  });

  testWidgets('the day lists the dose on the card without a second button', (
    tester,
  ) async {
    home.now = DateTime(2026, 12, 23, 10);
    home.addMedication('m1', 'Levodopa', '08:00');
    await home.pump(tester);
    expect(home.inDay(find.text('Levodopa')), findsOneWidget);
    expect(find.text('Mark as taken'), findsOneWidget);

    await home.tapAndSave(tester, take());
    await waitUntil(tester, () => home.shows('Undo'));
    expect(home.inDay(find.text('Levodopa')), findsOneWidget);
    expect(home.inDay(find.textContaining('Taken at')), findsOneWidget);
  });

  testWidgets('one of two doses at the same time can be skipped', (
    tester,
  ) async {
    home.now = DateTime(2026, 12, 23, 10);
    home.addMedication('m1', 'Levodopa', '08:00');
    home.addMedication('m2', 'Rasagiline', '08:00');
    await home.pump(tester);

    await home.tapAndSave(tester, find.text('Other options'));
    await tester.pumpAndSettle();
    // The sheet lists both, and this leaves one of them out.
    await tester.tap(find.text('Levodopa').last);
    await tester.pumpAndSettle();
    await home.tapAndSave(tester, find.text('Mark as skipped'));
    await waitUntil(tester, () => home.shows('Undo'));

    expect(home.store.medicationEvents.single['schedule_id'], 'm2');
    expect(home.statuses, ['skipped']);
    await waitUntil(
      tester,
      () => home.inCard(find.text('Rasagiline')).evaluate().isEmpty,
    );
    expect(home.inCard(find.text('Levodopa')), findsOneWidget);
    expect(take(), findsOneWidget);
  });

  testWidgets('a day with skipped doses does not call them taken', (
    tester,
  ) async {
    home.now = DateTime(2026, 12, 23, 20);
    home.addMedication('m1', 'Levodopa', '08:00,13:00');
    home.addDose('m1', 'Levodopa', DateTime(2026, 12, 23, 8));
    home.addDose(
      'm1',
      'Levodopa',
      DateTime(2026, 12, 23, 13),
      status: 'skipped',
    );
    await home.pump(tester);
    expect(home.inCard(find.text('1 dose taken, 1 skipped')), findsOneWidget);
    expect(find.text('Next dose tomorrow at 8:00\u00A0AM'), findsOneWidget);
  });

  testWidgets('a line of the day records its dose and offers the way back', (
    tester,
  ) async {
    home.addMedication('m1', 'Levodopa', '08:00');
    home.addMedication('m2', 'Vitamin D');
    await home.pump(tester);

    final handle = tester.ensureSemantics();
    final button = find.bySemanticsLabel('Mark Vitamin D as taken');
    await home.tapAndSave(tester, button);
    await waitUntil(tester, () => home.shows('Undo'));
    await tester.pump(const Duration(milliseconds: 400));

    expect(button, findsNothing);
    expect(home.store.medicationEvents.single['schedule_id'], 'm2');
    // The card still asks about its own dose. The answer from the day is in a
    // message, in reach from every scroll position.
    expect(home.inCard(find.text('Levodopa')), findsOneWidget);
    expect(home.inCard(find.text('Undo')), findsNothing);
    expect(
      find.text('Vitamin D marked as taken at 7:20\u00A0AM.'),
      findsOneWidget,
    );

    await home.wait(tester, DoseRecorder.defaultSettle);
    await home.tapAndSave(tester, find.text('Undo'));
    await waitUntil(tester, () => button.evaluate().isNotEmpty);
    expect(home.statuses, ['scheduled']);
    handle.dispose();
  });

  testWidgets('a long finished morning folds and opens again', (tester) async {
    home.now = DateTime(2026, 12, 23, 12);
    for (var i = 0; i < 6; i++) {
      home.addSymptom(DateTime(2026, 12, 23, i, 10), 'Entry $i');
    }
    await home.pump(tester);

    expect(home.inDay(find.text('Entry 0')), findsNothing);
    expect(home.inDay(find.text('Entry 5')), findsOneWidget);
    await tester.tap(find.text('View 5 earlier entries'));
    await tester.pump();
    expect(home.inDay(find.text('Entry 0')), findsOneWidget);
  });

  testWidgets('a dose becomes due in the first minute after the start', (
    tester,
  ) async {
    home.addMedication('m1', 'Levodopa', '08:00');
    home.now = DateTime(2026, 12, 23, 6, 59);
    await home.pump(tester);
    expect(take(), findsNothing);

    home.now = DateTime(2026, 12, 23, 7);
    await tester.pump(const Duration(minutes: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(take(), findsOneWidget);
  });

  testWidgets('a new minute updates the countdown and nothing else', (
    tester,
  ) async {
    home.addMedication('m1', 'Levodopa', '08:00');
    await home.pump(tester);

    final rebuilt = <Type>[];
    debugOnRebuildDirtyWidget = (element, _) =>
        rebuilt.add(element.widget.runtimeType);
    home.now = home.now.add(const Duration(minutes: 1));
    await tester.pump(const Duration(minutes: 1));
    debugOnRebuildDirtyWidget = null;

    expect(
      find.text('Scheduled for 8:00\u00A0AM, in 39 minutes'),
      findsOneWidget,
    );
    expect(rebuilt, isNot(contains(TodayTimeline)));
    expect(rebuilt, isNot(contains(HomeScreen)));
  });

  testWidgets('a notification without new health data rebuilds nothing', (
    tester,
  ) async {
    home.addMedication('m1', 'Levodopa', '08:00');
    await home.pump(tester);

    var rebuilds = 0;
    debugOnRebuildDirtyWidget = (_, _) => rebuilds += 1;
    home.store.notifyListenersSafe();
    await tester.pump();
    await tester.pump();
    debugOnRebuildDirtyWidget = null;
    expect(rebuilds, 0);
  });

  testWidgets('every control of the day says what it is', (tester) async {
    home.now = DateTime(2026, 12, 23, 12);
    home.addMedication('m1', 'Levodopa', '08:00');
    home.addMedication('m2', 'Vitamin D');
    home.addSymptom(DateTime(2026, 12, 23, 9), 'Tremor');
    home.addVideo(DateTime(2026, 12, 23, 10), isSpeech: false);
    final handle = tester.ensureSemantics();
    await home.pump(tester);

    for (final label in ['Levodopa', 'Vitamin D', 'Tremor', 'Seated workout']) {
      expect(
        tester.getSemantics(home.inDay(find.text(label))),
        isSemantics(isButton: true, hasTapAction: true),
        reason: label,
      );
    }
    expect(
      tester.getSemantics(home.inDay(find.text('Levodopa'))),
      isSemantics(hint: 'Opens the options for this dose'),
    );
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    handle.dispose();
  });

  for (final dark in [false, true]) {
    testWidgets('a full day lays out at 200 percent text, dark: $dark', (
      tester,
    ) async {
      home.addMedication(
        'm1',
        'Carbidopa-Levodopa extended release',
        '06:00,08:00',
      );
      home.addMedication('m2', 'Rasagiline', '08:00');
      home.addMedication('m3', 'Vitamin D');
      home.addSymptom(DateTime(2026, 12, 23, 6, 30), 'Tremor', 'Moderate');
      home.addVideo(DateTime(2026, 12, 23, 6, 40), isSpeech: true);
      await home.pump(
        tester,
        textScale: 2,
        size: smallPhone,
        dark: dark,
        reduceMotion: true,
      );
      const last = 'Speech practice';
      for (var i = 0; i < 60 && !home.shows(last); i++) {
        await tester.drag(find.byType(PageScroll), const Offset(0, -420));
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(tester.takeException(), isNull);
      expect(find.text(last), findsOneWidget);
    });
  }
}
