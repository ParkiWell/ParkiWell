import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Main/home.dart';
import 'package:parkiwell/Recovery/exercise.dart';
import 'package:parkiwell/Recovery/recovery_data.dart';
import 'package:parkiwell/home/dose_recorder.dart';
import 'package:parkiwell/home/medication_card.dart';
import 'package:parkiwell/home/medication_rows.dart';
import 'package:parkiwell/widgets/motion_coach_entry.dart';
import 'package:parkiwell/home/quick_actions.dart';
import 'package:parkiwell/home/symptom_section.dart';
import 'package:parkiwell/home/today_timeline.dart';
import 'package:parkiwell/home/video_card.dart';
import 'package:parkiwell/home/week_rows.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_routine_results_screen.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/navbar.dart';
import 'package:parkiwell/profile/care_focus_view.dart' show chooseHomeOrder;
import 'package:parkiwell/services/care_focus.dart';
import 'package:parkiwell/services/record_rows.dart' show MedicationRow;
import 'package:parkiwell/services/medication_reminder_service.dart';
import 'package:parkiwell/services/practice_suggestion.dart'
    show suggestedExercises;
import 'package:parkiwell/services/practice_week.dart'
    show motionVideoId, otherMovementId;
import 'package:parkiwell/utils/app_tab.dart';
import 'package:parkiwell/widgets/liquid_tab_bar.dart';
import 'package:parkiwell/widgets/modern_button.dart';
import 'package:parkiwell/widgets/status_card.dart';
import 'package:parkiwell/widgets/settle_touches.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'home_bench.dart';
import 'phone.dart';
import 'real_font.dart';
import 'whole_words.dart';

/// Which sections Home has, where they stand, and that nothing moves them.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Heights depend on where the words wrap.
  setUpAll(loadAppFont);

  late HomeBench home;
  final wednesday = DateTime(2026, 12, 23);
  DateTime at(int hour, [int minute = 0]) =>
      DateTime(2026, 12, 23, hour, minute);

  setUp(() {
    home = HomeBench();
    home.now = at(9);
  });

  /// A person who used the app yesterday and has a dose at 8 AM and 1 PM.
  void seedUsedBefore() {
    final yesterday = wednesday.subtract(const Duration(days: 1));
    home.addMedication('m1', 'Levodopa', '08:00,13:00');
    home.addDose('m1', 'Levodopa', yesterday.add(const Duration(hours: 8)));
    home.addSymptom(yesterday.add(const Duration(hours: 9)), 'Tremor');
    home.addVideo(yesterday.add(const Duration(hours: 10)), isSpeech: true);
    home.addCoachSession(yesterday.add(const Duration(hours: 11)), id: 'old');
  }

  /// The parts of Home from top to bottom, and from left to right.
  List<String> order(WidgetTester tester) {
    final parts = <(Offset, String)>[
      for (final type in [
        MedicationCard,
        MedicationRows,
        SymptomSection,
        MotionCoachCard,
        VideoCard,
        TodayTimeline,
        WeekRows,
      ])
        for (final element in find.byType(type).evaluate())
          (
            (element.renderObject! as RenderBox).localToGlobal(Offset.zero),
            '$type',
          ),
      for (final (type, labels) in [
        (QuickActions, ['Log symptoms', 'Movement videos', 'Speech videos']),
        (
          WeekRows,
          ['Doses', 'Symptoms', 'Movement practice', 'Speech practice'],
        ),
      ])
        for (final label in labels)
          for (final element
              in find
                  .descendant(of: find.byType(type), matching: find.text(label))
                  .evaluate())
            (
              (element.renderObject! as RenderBox).localToGlobal(Offset.zero),
              '$type: $label',
            ),
    ];
    parts.sort((a, b) {
      final byRow = a.$1.dy.compareTo(b.$1.dy);
      // Tiles of one row can have labels of one and of two lines.
      return byRow.abs() == 0 ? a.$1.dx.compareTo(b.$1.dx) : byRow;
    });
    return [for (final (_, name) in parts) name];
  }

  testWidgets('the order is the same before and after every event of the day', (
    tester,
  ) async {
    for (final choice in everyChoice()) {
      final orders = <String, List<String>>{};
      for (final (name, events) in <(String, List<void Function()>)>[
        ('nothing', []),
        ('dose', [() => home.addDose('m1', 'Levodopa', at(8))]),
        ('symptom', [() => home.addSymptom(at(8, 30), 'Tremor')]),
        ('session', [() => home.addCoachSession(at(8, 40))]),
        (
          'everything',
          [
            () => home.addDose('m1', 'Levodopa', at(8)),
            () => home.addDose('m1', 'Levodopa', at(13), status: 'skipped'),
            () => home.addSymptom(at(8, 30), 'Tremor'),
            () => home.addCoachSession(at(8, 40)),
            () => home.addVideo(at(8, 50), isSpeech: true),
          ],
        ),
      ]) {
        home.clear();
        seedUsedBefore();
        for (final event in events) {
          event();
        }
        home.choose(choice.chosen, first: choice.first);
        await home.pump(tester);
        orders[name] = order(tester);
      }
      final before = orders['nothing']!;
      expect(before.first, 'MedicationCard');
      for (final MapEntry(key: event, value: after) in orders.entries) {
        expect(after, before, reason: '$event, ${choice.chosen}');
      }
    }
  });

  testWidgets('each first priority has its own section below the medications', (
    tester,
  ) async {
    for (final (first, lead) in const [
      (null, 'MotionCoachCard'),
      (CareFocus.movement, 'MotionCoachCard'),
      (CareFocus.medications, 'MedicationRows'),
      (CareFocus.symptoms, 'SymptomSection'),
      (CareFocus.speech, 'VideoCard'),
    ]) {
      home.clear();
      seedUsedBefore();
      home.choose({?first}, first: first);
      await home.pump(tester);
      expect(order(tester).take(2), ['MedicationCard', lead]);
    }
  });

  testWidgets('the offer of a first medication follows the first choice', (
    tester,
  ) async {
    for (final (first, isOnTop) in const [
      (CareFocus.movement, false),
      (CareFocus.symptoms, false),
      (CareFocus.speech, false),
      (CareFocus.medications, true),
    ]) {
      home.clear();
      home.addSymptom(at(8), 'Tremor');
      home.choose({first}, first: first);
      await home.pump(tester);
      expect(find.text('No medications yet'), findsOneWidget);
      expect(
        order(tester).first == 'MedicationCard',
        isOnTop,
        reason: '$first',
      );
    }
  });

  testWidgets('the goal of the first choice stands on Home once', (
    tester,
  ) async {
    for (final (first, label, row, other) in const [
      (
        CareFocus.movement,
        'Movement this week',
        'Movement practice',
        'Speech practice',
      ),
      (
        CareFocus.speech,
        'Speech this week',
        'Speech practice',
        'Movement practice',
      ),
    ]) {
      home.clear();
      seedUsedBefore();
      home.store
        ..weeklySpeechExerciseGoal = 2
        ..weeklyPhysicalExerciseGoal = 4;
      home.choose({first}, first: first);
      await home.pump(tester);
      expect(find.text(label), findsOneWidget);
      expect(order(tester), isNot(contains('WeekRows: $row')));
      expect(order(tester), contains('WeekRows: $other'));
    }
  });

  testWidgets('the next dose is in the card for every choice of priorities', (
    tester,
  ) async {
    for (final choice in everyChoice()) {
      home.clear();
      seedUsedBefore();
      home.addDose('m1', 'Levodopa', at(8));
      home.addCoachSession(at(8, 40));
      home.choose(choice.chosen, first: choice.first);
      await home.pump(tester);
      expect(
        home.inCard(find.text('Next dose at 1:00\u00A0PM')),
        findsOneWidget,
        reason: '${choice.chosen} ${choice.first}',
      );
      // It is one row for a person who did not choose the medications.
      final height = tester.getSize(find.byType(MedicationCard)).height;
      expect(
        height,
        choice.includes(CareFocus.medications)
            ? greaterThan(100)
            : lessThanOrEqualTo(68),
      );
    }
  });

  testWidgets('every action is on Home for every choice of priorities', (
    tester,
  ) async {
    for (final choice in everyChoice()) {
      home.clear();
      seedUsedBefore();
      home.choose(choice.chosen, first: choice.first);
      await home.pump(tester);
      final reason = '${choice.chosen} ${choice.first}';
      expect(find.text('Log symptoms'), findsOneWidget, reason: reason);
      expect(find.text('Motion Coach'), findsOneWidget, reason: reason);
      expect(find.text('Movement videos'), findsOneWidget, reason: reason);
      expect(
        choice.first == CareFocus.speech
            ? find.widgetWithText(VideoCard, 'All videos')
            : find.text('Speech videos'),
        findsOneWidget,
        reason: reason,
      );
      // The row is only for someone who has not chosen yet.
      expect(
        find.text(chooseHomeOrder),
        choice.first == null ? findsOneWidget : findsNothing,
      );
    }
  });

  testWidgets('one button at most is filled, and a waiting dose has it', (
    tester,
  ) async {
    int filled() => tester
        .widgetList<ModernButton>(find.byType(ModernButton))
        .where((button) => !button.isOutlined)
        .length;

    for (final choice in everyChoice()) {
      for (final (name, seed) in <(String, void Function())>[
        ('new', () {}),
        ('waiting', seedUsedBefore),
        (
          'recorded',
          () {
            seedUsedBefore();
            home.addDose('m1', 'Levodopa', at(8));
          },
        ),
      ]) {
        home.clear();
        seed();
        home.choose(choice.chosen, first: choice.first);
        await home.pump(tester);
        final reason = '$name ${choice.chosen} ${choice.first}';
        expect(filled(), lessThanOrEqualTo(1), reason: reason);
        if (name == 'waiting') {
          expect(home.inCard(find.text('Mark as taken')), findsOneWidget);
          expect(filled(), 1, reason: reason);
        }
      }
    }
  });

  testWidgets('a new choice changes Home at once', (tester) async {
    seedUsedBefore();
    await home.pump(tester);
    expect(order(tester)[1], 'MotionCoachCard');

    home.choose({CareFocus.symptoms}, first: CareFocus.symptoms);
    await tester.pump();
    expect(order(tester)[1], 'SymptomSection');
    expect(order(tester), contains('MotionCoachCard'));

    home.choose({CareFocus.speech}, first: CareFocus.speech);
    await tester.pump();
    expect(order(tester)[1], 'VideoCard');
    expect(find.byType(SymptomSection), findsNothing);
  });

  group('after an answer', () {
    /// The top edge of everything below the medication card.
    Map<String, double> places(WidgetTester tester) => {
      for (final type in [
        MedicationRows,
        SymptomSection,
        MotionCoachCard,
        VideoCard,
        QuickActions,
        TodayTimeline,
        WeekRows,
      ])
        if (find.byType(type).evaluate().isNotEmpty)
          '$type': tester.getTopLeft(find.byType(type)).dy,
      for (final name in [
        'Levodopa',
        'Carbidopa-Levodopa extended release',
        'Rasagiline',
        'Rasagiline mesylate tablets',
        'Vitamin D',
      ])
        if (home.inDay(find.text(name)).evaluate().isNotEmpty)
          name: tester.getTopLeft(home.inDay(find.text(name)).first).dy,
      'end': tester.getBottomLeft(find.byType(WeekRows)).dy,
    };

    void seedThree() {
      seedUsedBefore();
      home.store.schedule.clear();
      home.store.scheduleIDs.clear();
      home.addMedication('m1', 'Levodopa', '08:00');
      home.addMedication('m2', 'Rasagiline', '08:30', '1 mg');
      home.addMedication('m3', 'Vitamin D', '', '');
    }

    for (final (first, width, longName) in const [
      (null, 402.0, false),
      (CareFocus.medications, 402.0, true),
      (CareFocus.symptoms, 320.0, false),
      (CareFocus.medications, 320.0, true),
    ]) {
      testWidgets('nothing below the card moves, first: ${first?.name}, '
          'width: $width, long name: $longName', (tester) async {
        seedThree();
        if (longName) {
          // The second question needs the most room, and it comes together
          // with a long answer to the first one.
          home.store.schedule[0][0] = 'Carbidopa-Levodopa extended release';
          home.store.schedule[1][0] = 'Rasagiline mesylate tablets';
        }
        home.choose({?first}, first: first);
        await home.pump(tester, size: Size(width, 2600));
        final before = places(tester);

        // Three questions, one after the other, on the same card.
        final question = home.inCard(find.text('Mark as taken'));
        for (var answers = 1; answers <= 3; answers++) {
          await waitUntil(tester, () => question.evaluate().isNotEmpty);
          await home.tapAndSave(tester, question);
          await waitUntil(
            tester,
            () =>
                home.store.medicationEvents.length == answers + 1 &&
                home.shows('Undo'),
          );
          // Every frame of the change counts, and so does its end.
          for (var i = 0; i < 40; i++) {
            await tester.pump(const Duration(milliseconds: 50));
            expect(places(tester), before, reason: 'answer $answers');
          }
          await home.wait(tester, MedicationCard.hold + kTouchSettle);
          expect(places(tester), before, reason: 'answer $answers');
        }

        await home.tapAndSave(tester, home.inCard(find.text('Undo')));
        await waitUntil(tester, () => question.evaluate().isNotEmpty);
        await home.wait(tester, kTouchSettle);
        expect(places(tester), before, reason: 'undo');
      });
    }

    testWidgets('an answer in the day moves neither the day nor the card', (
      tester,
    ) async {
      seedThree();
      await home.pump(tester);
      final before = places(tester);
      final handle = tester.ensureSemantics();
      final button = find.bySemanticsLabel('Mark Vitamin D as taken');
      await home.tapAndSave(tester, button);
      await waitUntil(tester, () => home.shows('Undo'));
      await tester.pump(const Duration(seconds: 1));
      expect(button, findsNothing);
      expect(places(tester), before);
      handle.dispose();
    });

    testWidgets('the room is given back once the person has left Home', (
      tester,
    ) async {
      seedUsedBefore();
      await home.pump(tester);
      final before = places(tester);
      await home.tapAndSave(tester, home.inCard(find.text('Mark as taken')));
      await waitUntil(tester, () => home.shows('Undo'));
      await tester.pump(const Duration(seconds: 1));
      expect(places(tester), before);

      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(builder: (_) => const SizedBox.expand()),
        ),
      );
      await tester.pumpAndSettle();
      navigator.pop();
      await tester.pumpAndSettle();
      expect(
        home.inCard(find.text('Next dose at 1:00\u00A0PM')),
        findsOneWidget,
      );
      expect(
        tester.getSize(find.byType(MedicationCard)).height,
        lessThanOrEqualTo(68),
      );
      expect(places(tester)['end'], lessThan(before['end']!));
    });
  });

  group('three medications in the app', () {
    Future<void> pumpApp(
      WidgetTester tester, {
      required Size size,
      double textScale = 1,
    }) async {
      SharedPreferences.setMockInitialValues({
        'parkiwell_main_tutorial_completed_v1': true,
      });
      home.store
        ..firstTime = false
        ..page = AppTab.home;
      // Doses just after midnight wait at every time of the day.
      home.addMedication('m1', 'Levodopa', '00:01', '100 mg');
      home.addMedication('m2', 'Ropinirole', '00:00', '2 mg');
      home.addMedication('m3', 'Rasagiline', '00:00', '1 mg');
      await pumpOnPhone(
        tester,
        const Navbar(),
        size: size,
        textScale: textScale,
      );
      await tester.pump(const Duration(seconds: 1));
    }

    for (final (first, title) in const [
      (CareFocus.symptoms, 'Log symptoms'),
      (CareFocus.speech, 'Speech practice'),
      (CareFocus.movement, 'Motion Coach'),
    ]) {
      testWidgets('${first.name} starts in the first view of a small phone', (
        tester,
      ) async {
        home.choose({first}, first: first);
        await pumpApp(tester, size: const Size(375, 667));
        final bar = tester.getRect(find.byType(LiquidTabBar));
        expect(
          tester.getRect(home.visible(title).first).bottom,
          lessThan(bar.top),
        );
      });
    }

    for (final (size, move) in const [
      (Size(402, 874), 0.0),
      // Room for the whole next question would push the section below out of the
      // first view here, so the card grows a little.
      (Size(375, 667), 24.0),
    ]) {
      testWidgets('an answer moves the page by $move at most on $size', (
        tester,
      ) async {
        home.choose({CareFocus.symptoms}, first: CareFocus.symptoms);
        await pumpApp(tester, size: size);
        double top() => tester.getTopLeft(find.byType(SymptomSection)).dy;
        final before = top();
        await home.tapAndSave(tester, home.inCard(find.text('Mark as taken')));
        await waitUntil(tester, () => home.shows('Undo'));
        await home.wait(tester, DoseRecorder.defaultSettle);
        expect(home.inCard(find.text('Mark both as taken')), findsOneWidget);
        expect(top() - before, inInclusiveRange(0, move));
      });
    }

    testWidgets('larger text leaves no empty area in the card', (tester) async {
      await pumpApp(tester, size: const Size(375, 667), textScale: 1.35);
      final answers = tester.getRect(home.inCard(find.text('Other options')));
      final footer = tester.getRect(
        home.inCard(find.text('2 more doses to record')),
      );
      expect(footer.top - answers.bottom, lessThan(60));
    });
  });

  testWidgets('every tile keeps its words away from the edges', (tester) async {
    for (final (width, margin) in const [
      (375.0, 10.0),
      (393.0, 13.0),
      (402.0, 15.0),
      (430.0, 16.0),
      (440.0, 16.0),
    ]) {
      home.clear();
      seedUsedBefore();
      await home.pump(tester, size: Size(width, 2600));
      final lines = <double>{};
      for (final label in [
        'Log symptoms',
        'Movement videos',
        'Speech videos',
      ]) {
        final text = find.text(label);
        final tile = find.ancestor(of: text, matching: find.byType(InkWell));
        final words = tester.getRect(text);
        final edges = tester.getRect(tile.first);
        expect(words.left - edges.left, greaterThanOrEqualTo(margin));
        expect(edges.right - words.right, greaterThanOrEqualTo(margin));
        lines.add(words.height);
      }
      expect(lines, hasLength(1), reason: 'The labels wrap alike at $width.');
    }
  });

  group('the small dose card', () {
    testWidgets('leaves the page to what the person put first', (tester) async {
      home.addMedication('m1', 'Levodopa', '08:00', '100 mg');
      home.choose({CareFocus.medications}, first: CareFocus.medications);
      await home.pump(tester);
      double height() => tester.getSize(find.byType(MedicationCard)).height;
      final large = height();
      home.choose({CareFocus.symptoms}, first: CareFocus.symptoms);
      await home.pump(tester);
      expect(height(), lessThan(190));
      expect(height(), lessThan(large - 60));

      double top(String text) =>
          tester.getTopLeft(home.inCard(find.text(text))).dy;
      expect(top('Levodopa'), lessThan(top('100 mg')));
      expect(top('100 mg'), lessThan(top('Mark as taken')));

      // The answer and its way back need no more room than the question.
      final before = height();
      await home.tapAndSave(tester, home.inCard(find.text('Mark as taken')));
      await waitUntil(tester, () => home.shows('Undo'));
      await tester.pump(const Duration(seconds: 1));
      expect(height(), before);
      expect(home.statuses, ['taken']);
    });

    testWidgets('gives way to the large one for three medications', (
      tester,
    ) async {
      for (final (id, name) in [
        ('m1', 'Levodopa'),
        ('m2', 'Rasagiline'),
        ('m3', 'Amantadine'),
      ]) {
        home.addMedication(id, name, '08:00', '100 mg');
      }
      home.choose({CareFocus.symptoms}, first: CareFocus.symptoms);
      await home.pump(tester);
      expect(home.inCard(find.text('Mark all 3 as taken')), findsOneWidget);
      expect(
        tester.getSize(find.byType(MedicationCard)).height,
        greaterThan(300),
      );
    });
  });

  testWidgets('a day with times from before the medication is not complete', (
    tester,
  ) async {
    home.now = DateTime(2026, 12, 23, 21);
    home.store.schedule.add(
      MedicationRow.of(
        name: 'Levodopa',
        details: '',
        days: 'Everyday',
        times: '08:00,14:00,20:00',
        startsAt: DateTime(2026, 12, 23, 19),
      ),
    );
    home.store.scheduleIDs.add('m1');
    home.addDose('m1', 'Levodopa', DateTime(2026, 12, 23, 20));
    await home.pump(tester);
    expect(
      home.inCard(find.text('Nothing more to record today')),
      findsOneWidget,
    );
    expect(find.textContaining('are recorded'), findsNothing);
  });

  testWidgets('the first day of a medication gives no total', (tester) async {
    home.now = DateTime(2026, 12, 23, 17);
    home.store.schedule.add(
      MedicationRow.of(
        name: 'Levodopa',
        details: '',
        days: 'Everyday',
        times: '08:00,14:00,20:00',
        startsAt: DateTime(2026, 12, 23, 14),
      ),
    );
    home.store.scheduleIDs.add('m1');
    home.addDose('m1', 'Levodopa', DateTime(2026, 12, 23, 14));
    home.choose({CareFocus.medications}, first: CareFocus.medications);
    await home.pump(tester);
    expect(home.inCard(find.text('1 dose recorded today')), findsOneWidget);
    expect(find.textContaining('1 of 2'), findsNothing);

    home.now = DateTime(2026, 12, 24, 10);
    home.addDose('m1', 'Levodopa', DateTime(2026, 12, 24, 8));
    await home.pump(tester);
    expect(
      home.inCard(find.text('1 of 3 doses recorded today')),
      findsOneWidget,
    );
  });

  group('with large text', () {
    for (final size in const [smallPhone, Size(375, 667)]) {
      testWidgets('both answers are in the first view on $size', (
        tester,
      ) async {
        SharedPreferences.setMockInitialValues({
          'parkiwell_main_tutorial_completed_v1': true,
        });
        home.store
          ..firstTime = false
          ..page = AppTab.home;
        // A dose at midnight waits at every time of the day.
        home.addMedication(
          'm1',
          'Carbidopa-Levodopa',
          '00:00',
          '25-100 mg extended release',
        );
        await pumpOnPhone(
          tester,
          const Navbar(),
          size: size,
          textScale: largestText,
        );
        await tester.pump(const Duration(seconds: 1));

        final bar = tester.getRect(find.byType(LiquidTabBar));
        final button = find.widgetWithText(ModernButton, 'Mark as taken');
        expect(tester.getRect(button).bottom, lessThanOrEqualTo(bar.top));
        expect(splitWords(tester), isEmpty);
        expect(
          home.inCard(find.text('25-100 mg extended release')),
          findsOneWidget,
        );

        await home.tapAndSave(tester, button);
        await waitUntil(tester, () => home.shows('Undo'));
        await tester.pump(const Duration(seconds: 1));
        final undo = find.widgetWithText(ModernButton, 'Undo');
        expect(tester.getRect(undo).bottom, lessThanOrEqualTo(bar.top));
        expect(splitWords(tester), isEmpty);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('two medications at one time show the strength before the '
        'button', (tester) async {
      home.addMedication('m1', 'Levodopa', '08:00', '100 mg');
      home.addMedication('m2', 'Levodopa', '08:00', '250 mg');
      await home.pump(
        tester,
        size: const Size(320, 2400),
        textScale: largestText,
      );
      final button = tester.getTopLeft(
        find.widgetWithText(ModernButton, 'Mark both as taken'),
      );
      for (final strength in ['100 mg', '250 mg']) {
        expect(
          tester.getBottomLeft(home.inCard(find.text(strength))).dy,
          lessThanOrEqualTo(button.dy),
        );
      }
    });

    for (final first in CareFocus.values) {
      testWidgets('every section lays out, first: ${first.name}', (
        tester,
      ) async {
        seedUsedBefore();
        home.addDose('m1', 'Levodopa', at(8));
        home.addSymptom(at(8, 30), 'Tremor: left hand');
        home.addCoachSession(at(8, 40));
        home.choose({first}, first: first);
        home.store
          ..weeklySpeechExerciseGoal = 3
          ..weeklyPhysicalExerciseGoal = 4;
        for (final size in const [Size(320, 9000), Size(375, 9000)]) {
          await home.pump(tester, size: size, textScale: largestText);
          expect(tester.takeException(), isNull);
          expect(order(tester).last, startsWith('WeekRows'));
        }
      });
    }
  });

  group('a notice', () {
    final reminders = MedicationReminderService();
    tearDown(() => reminders.status.value = null);

    testWidgets('says that the phone blocks reminders, below the card', (
      tester,
    ) async {
      seedUsedBefore();
      await home.pump(tester);
      expect(find.byType(StatusCard), findsNothing);

      reminders.status.value = const ReminderStatus(
        planned: 2,
        isBlocked: true,
      );
      await tester.pump();
      final notice = find.text('Notifications are turned off');
      expect(notice, findsOneWidget);
      expect(
        tester.getTopLeft(notice).dy,
        greaterThan(tester.getBottomLeft(find.byType(MedicationCard)).dy),
      );
      expect(
        tester.getTopLeft(notice).dy,
        lessThan(tester.getTopLeft(find.byType(MotionCoachCard)).dy),
      );
    });

    testWidgets('asks to choose again after a sign-in, until an answer', (
      tester,
    ) async {
      final focus = CareFocusStore.shared;
      seedUsedBefore();
      unawaited(focus.setAsksAgain(true));
      await home.pump(tester);
      expect(find.text('Set up Home'), findsOneWidget);
      expect(
        find.text('What would you like to see first on Home?'),
        findsOneWidget,
      );

      // One notice at a time, and the blocked reminders come first.
      reminders.status.value = const ReminderStatus(
        planned: 2,
        isBlocked: true,
      );
      await tester.pump();
      expect(find.byType(StatusCard), findsOneWidget);
      expect(find.text('Set up Home'), findsNothing);
      reminders.status.value = null;
      await tester.pump();
      expect(find.text('Set up Home'), findsOneWidget);

      await tester.tap(find.text('Dismiss'));
      await tester.pump();
      expect(find.byType(StatusCard), findsNothing);
      expect(focus.asksAgain, isFalse);

      unawaited(focus.setAsksAgain(true));
      await tester.pump();
      expect(find.byType(StatusCard), findsOneWidget);
      home.choose({CareFocus.speech}, first: CareFocus.speech);
      await tester.pump();
      expect(find.byType(StatusCard), findsNothing);
    });

    test('the question survives a restart and leaves nothing behind', () async {
      final focus = CareFocusStore.shared;
      // The bench clears the store without waiting for it.
      await focus.clear();
      await focus.setAsksAgain(true);
      await focus.load();
      expect(focus.asksAgain, isTrue);
      await focus.clear();
      await focus.load();
      expect(focus.asksAgain, isFalse);
      expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
    });

    testWidgets('does not ask a person without records', (tester) async {
      unawaited(CareFocusStore.shared.setAsksAgain(true));
      await home.pump(tester);
      expect(find.text('Set up Home'), findsNothing);
      expect(find.text('Add a medication'), findsOneWidget);
    });
  });

  group('the way on', () {
    testWidgets('a session has the words of the practice history', (
      tester,
    ) async {
      home.addVideo(at(8, 5), isSpeech: false);
      home.addVideo(at(8, 6), isSpeech: true);
      home.addCoachSession(at(8, 7));
      home.store.recoverySessions.add({
        'id': 'walk',
        'type': 'physical',
        'video_id': motionVideoId(otherMovementId('Walk')),
        'title': 'Walk',
        'completed_at': at(8, 8).toUtc().toIso8601String(),
      });
      await home.pump(tester);
      final entries = RecoverySnapshot.read(home.store).entries;
      expect(
        [for (final entry in entries) entry.kind.label],
        [
          'Other physical activity',
          'Motion Coach exercise',
          'Speech video',
          'Movement video',
        ],
      );
      for (final entry in entries) {
        expect(home.inDay(find.text(entry.title)), findsOneWidget);
        expect(home.inDay(find.text(entry.kind.label)), findsOneWidget);
        expect(home.inDay(find.byIcon(entry.kind.icon)), findsOneWidget);
      }
    });

    testWidgets('a session of the day opens the practice history', (
      tester,
    ) async {
      home.addVideo(at(8), isSpeech: false);
      await home.pump(tester);
      await tester.tap(home.inDay(find.text('Seated workout')));
      await tester.pump();
      expect(home.store.page, AppTab.practice);
      expect(home.store.takeView(AppTab.practice), TabView.practiceHistory);
    });

    testWidgets('a Motion Coach session opens its result', (tester) async {
      final history = MotionSessionHistory.shared;
      await tester.runAsync(
        () => history.add(
          MotionSessionRecord(
            id: 'coach',
            completedAt: at(8),
            routineId: 'seated_foundation',
            routineName: 'Seated foundation',
            engineVersion: '0.3.0',
            overallScore: 81,
            assessedSteps: 1,
            totalSteps: 1,
            strengths: const [],
            focusAreas: const [],
            steps: const [],
          ),
        ),
      );
      addTearDown(() => tester.runAsync(history.clear));
      home.addCoachSession(at(8));
      home.addCoachSession(at(8, 30), id: 'on another phone');
      home.store.page = AppTab.home;
      await home.pump(tester);

      final sessions = home.inDay(find.text(seatedArmRaiseExercise.shortTitle));
      expect(sessions, findsNWidgets(2));
      await tester.tap(sessions.first);
      await tester.pumpAndSettle();
      expect(find.byType(MotionRoutineResultsScreen), findsOneWidget);
      expect(home.store.page, AppTab.home);
      await tester.pageBack();
      await tester.pumpAndSettle();

      // This phone does not have the other result.
      await tester.tap(sessions.last);
      await tester.pumpAndSettle();
      expect(find.byType(MotionRoutineResultsScreen), findsNothing);
      expect(home.store.takeView(AppTab.practice), TabView.practiceHistory);
    });

    testWidgets('each row of the week opens its full view', (tester) async {
      seedUsedBefore();
      await home.pump(tester);
      for (final (label, view) in const [
        ('Doses', TabView.medications),
        ('Symptoms', TabView.symptoms),
        ('Movement practice', TabView.practicePlan),
        ('Speech practice', TabView.practicePlan),
      ]) {
        await tester.tap(find.text(label));
        await tester.pump();
        expect(home.store.page, view.tab);
        expect(home.store.takeView(view.tab), view, reason: label);
      }
    });

    testWidgets('movement videos open the videos and not Motion Coach', (
      tester,
    ) async {
      seedUsedBefore();
      await home.pump(tester, size: usualPhone);
      await tester.ensureVisible(find.text('Movement videos'));
      await tester.tap(find.text('Movement videos'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(ExerciseScreen), findsOneWidget);
    });

    testWidgets('Motion Coach names the next exercise once it was used', (
      tester,
    ) async {
      home.addSymptom(at(7), 'Tremor');
      await home.pump(tester);
      expect(find.text('Choose an exercise'), findsOneWidget);
      expect(find.textContaining('next:'), findsNothing);

      home.addCoachSession(at(8));
      await home.pump(tester);
      expect(
        find.text('Suggested next: ${suggestedExercises[1].shortTitle}'),
        findsOneWidget,
      );
      expect(
        find.text('Completed today: ${seatedArmRaiseExercise.shortTitle}'),
        findsOneWidget,
      );
      expect(find.text('All exercises'), findsOneWidget);
    });
  });

  testWidgets('a note is no part of the latest symptom', (tester) async {
    home.addSymptom(at(8, 30), 'Tremor: left hand');
    home.choose({CareFocus.symptoms}, first: CareFocus.symptoms);
    await home.pump(tester);
    expect(find.text('Latest: Tremor, mild, 8:30\u00A0AM'), findsOneWidget);
    expect(find.textContaining('left hand'), findsNothing);
  });

  testWidgets('the latest symptom says a severity in own words or that there '
      'is none', (tester) async {
    home.choose({CareFocus.symptoms}, first: CareFocus.symptoms);
    for (final (severity, words) in [
      ('Worse than usual', '“Worse than usual”'),
      ('4', '“4”'),
      ('', 'not rated'),
    ]) {
      home.addSymptom(at(8, 30), 'Tremor', severity);
      await home.pump(tester);
      expect(
        find.text('Latest: Tremor, $words, 8:30\u00A0AM'),
        findsOneWidget,
        reason: severity,
      );
      expect(
        find.textContaining(severity.isEmpty ? 'Not rated' : words),
        findsNWidgets(severity.isEmpty ? 1 : 2),
        reason: 'The list of today says the same.',
      );
      home.store.log.clear();
      home.store.logIDs.clear();
    }
  });

  testWidgets('Home is empty of notices and errors on a wide screen', (
    tester,
  ) async {
    seedUsedBefore();
    await home.pump(tester, size: const Size(1032, 1376));
    expect(tester.takeException(), isNull);
    expect(find.byType(HomeScreen), findsOneWidget);
  });
}
