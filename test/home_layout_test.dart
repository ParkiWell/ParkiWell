import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/services/care_focus.dart';
import 'package:parkiwell/services/home_layout.dart';
import 'package:parkiwell/utils/app_tab.dart';
import 'package:parkiwell/services/today_plan.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'home_bench.dart' show everyChoice;

import 'symptoms.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // A Wednesday.
  DateTime at(int hour, [int minute = 0, int day = 23]) =>
      DateTime(2026, 12, day, hour, minute);

  Map<String, dynamic> dose(int hour, {String status = 'taken'}) => {
    'id': '$hour',
    'schedule_id': 'm0',
    'medication_name': 'Levodopa',
    'scheduled_at': at(hour).toUtc().toIso8601String(),
    'taken_at': status == 'taken' ? at(hour).toUtc().toIso8601String() : null,
    'status': status,
  };
  Map<String, dynamic> session(String type) => {
    'type': type,
    'video_id': 'AZV3_NfcpVs',
    'title': 'Session',
    'completed_at': at(8, 30).toIso8601String(),
  };

  TodayPlan plan(
    Priorities priorities, {
    bool hasMedication = true,
    List<Map<String, dynamic>> doses = const [],
    bool symptom = false,
    List<Map<String, dynamic>> sessions = const [],
    int goal = 0,
  }) => TodayPlan.build(
    schedule: [
      if (hasMedication) ['Levodopa', '', 'Everyday', '08:00,13:00'],
    ],
    scheduleIds: [if (hasMedication) 'm0'],
    doses: DoseLog.read(doses),
    symptoms: symptomsOf([
      if (symptom) ['08:10, 23 December 2026', 'Tremor', 'Mild'],
    ]),
    recoverySessions: sessions,
    movementGoal: goal,
    speechGoal: goal,
    priorities: priorities,
    now: at(9),
  );

  String describe(HomeLayout layout) => [
    layout.lead.name,
    layout.hasMotionCoachCard,
    for (final tile in layout.tiles) tile.name,
    for (final area in layout.weekRows) area.name,
    for (final area in layout.practiceKinds) area.name,
    layout.healthView.name,
  ].join(' ');

  test('an area is offered beside the first one only when it changes Home', () {
    const areas = CareFocus.values;
    for (final first in areas) {
      final offered = HomeLayout.othersBeside(
        Priorities(chosen: {first}, first: first),
      );
      expect(offered, isNot(contains(first)));
      for (final area in areas) {
        if (area == first) continue;
        final alone = HomeLayout.of(Priorities(chosen: {first}, first: first));
        final both = HomeLayout.of(
          Priorities(chosen: {first, area}, first: first),
        );
        final changes =
            describe(alone) != describe(both) ||
            alone.detailsNextDose != both.detailsNextDose;
        expect(offered.contains(area), changes, reason: '$first and $area');

        // The areas also chosen come right after the first one.
        expect(both.weekRows.take(2), [first, area]);
        final tiles = both.tiles.map((tile) => tile.area);
        if (tiles.contains(area)) {
          expect(tiles.where((other) => other != first).first, area);
        }
      }
    }
    const medications = CareFocus.medications;
    expect(
      HomeLayout.othersBeside(
        const Priorities(chosen: {medications}, first: medications),
      ),
      [CareFocus.movement, CareFocus.speech],
    );
    // One that is chosen already stays, so that it can be turned off.
    expect(
      HomeLayout.othersBeside(
        const Priorities(
          chosen: {medications, CareFocus.symptoms},
          first: medications,
        ),
      ),
      [CareFocus.symptoms, CareFocus.movement, CareFocus.speech],
    );
  });

  group('for every choice of priorities', () {
    test('the events of the day move nothing', () {
      for (final choice in everyChoice()) {
        final places = {
          for (final goal in [0, 4])
            for (final day in [
              plan(choice, goal: goal),
              plan(choice, goal: goal, hasMedication: false),
              plan(choice, goal: goal, doses: [dose(8)]),
              plan(choice, goal: goal, doses: [dose(8), dose(13)]),
              plan(choice, goal: goal, doses: [dose(8)], symptom: true),
              plan(
                choice,
                goal: goal,
                symptom: true,
                doses: [dose(8), dose(13)],
                sessions: [session('physical'), session('speech')],
              ),
            ])
              describe(HomeLayout.of(day.priorities)),
        };
        expect(places, hasLength(1), reason: '${choice.chosen}');
      }
    });

    test('every action stays on Home, once', () {
      for (final choice in everyChoice()) {
        final layout = HomeLayout.of(choice);
        final actions = [
          for (final tile in layout.tiles) tile.name,
          if (layout.hasMotionCoachCard) 'motionCoach',
          switch (layout.lead) {
            HomeLead.movement => 'motionCoach',
            HomeLead.symptoms => HomeTile.logSymptom.name,
            HomeLead.speech => HomeTile.speechVideos.name,
            HomeLead.medications => null,
          },
        ].nonNulls;
        expect(actions.toList()..sort(), [
          'logSymptom',
          'motionCoach',
          'movementVideos',
          'speechVideos',
        ], reason: '${choice.chosen} ${choice.first}');
        expect(layout.weekRows.toSet(), CareFocus.values.toSet());
        expect(layout.practiceKinds, hasLength(2));
      }
    });

    test('the medications say the same', () {
      for (final choice in everyChoice()) {
        final waiting = plan(choice).medicationSlotAt(at(9));
        expect((waiting as DosesWaiting).moment.slot, at(8));

        for (final (symptom, sessions) in [
          (false, <Map<String, dynamic>>[]),
          (true, [session('physical')]),
        ]) {
          final recorded = plan(
            choice,
            doses: [dose(8)],
            symptom: symptom,
            sessions: sessions,
          );
          final next = recorded.medicationSlotAt(at(9)) as NextDoseToday;
          expect((next.next.slot, next.recorded, next.total), (at(13), 1, 2));
        }

        final complete = plan(
          choice,
          doses: [
            dose(8),
            dose(13, status: 'skipped'),
          ],
        ).medicationSlotAt(at(20));
        complete as DosesComplete;
        expect((complete.taken, complete.skipped), (1, 1));
        expect(complete.next!.at, at(8, 0, 24));
      }
    });

    test('practice is offered once a day, with or without a goal', () {
      for (final choice in everyChoice()) {
        for (final goal in [0, 4]) {
          for (final (isSpeech, type) in [
            (false, 'physical'),
            (true, 'speech'),
          ]) {
            expect(
              plan(choice, goal: goal).wantsPractice(isSpeech: isSpeech),
              isTrue,
              reason: '${choice.chosen} ${choice.first}, goal $goal',
            );
            final done = plan(choice, goal: goal, sessions: [session(type)]);
            expect(done.wantsPractice(isSpeech: isSpeech), isFalse);
            expect(done.wantsPractice(isSpeech: !isSpeech), isTrue);
          }
        }
      }
    });
  });

  test('a missing medication or symptom holds nothing back', () {
    const all = Priorities(
      chosen: {...CareFocus.values},
      first: CareFocus.movement,
    );
    final first = plan(all, hasMedication: false);
    expect((first.medicationSlotAt(at(9)) as NoMedications).isCard, isFalse);
    expect(first.wantsPractice(isSpeech: false), isTrue);

    // The card is for a new person. One record of any kind makes it a row.
    final fresh = plan(Priorities.none, hasMedication: false);
    expect((fresh.medicationSlotAt(at(9)) as NoMedications).isCard, isTrue);
    final used = plan(Priorities.none, hasMedication: false, symptom: true);
    expect((used.medicationSlotAt(at(9)) as NoMedications).isCard, isFalse);
    expect(used.wantsPractice(isSpeech: false), isTrue);
  });

  test('each first area has its place on every page', () {
    HomeLayout of(CareFocus? first, [Set<CareFocus> also = const {}]) =>
        HomeLayout.of(Priorities(chosen: {?first, ...also}, first: first));

    final none = of(null);
    expect(none.lead, HomeLead.movement);
    expect(none.tiles, HomeTile.values);
    expect(none.weekRows, CareFocus.values);
    expect(none.healthView, TabView.medications);
    expect(none.leadsWithSpeech, isFalse);

    final speech = of(CareFocus.speech, {CareFocus.symptoms});
    expect(speech.lead, HomeLead.speech);
    expect(speech.tiles, [HomeTile.logSymptom, HomeTile.movementVideos]);
    expect(speech.weekRows, [
      CareFocus.speech,
      CareFocus.symptoms,
      CareFocus.medications,
      CareFocus.movement,
    ]);
    expect(speech.practiceKinds.first, CareFocus.speech);

    final symptoms = of(CareFocus.symptoms, {CareFocus.speech});
    expect(symptoms.tiles, [HomeTile.speechVideos, HomeTile.movementVideos]);
    expect(symptoms.healthView, TabView.symptoms);
    expect(symptoms.practiceKinds.first, CareFocus.speech);
    expect(symptoms.leadsWithSpeech, isFalse);
  });

  group('the saved choice', () {
    Future<CareFocus?> firstOf(List<String> names, [String? first]) async {
      SharedPreferences.setMockInitialValues({
        CareFocusStore.storageKey: names,
        CareFocusStore.firstKey: ?first,
      });
      await CareFocusStore.shared.load();
      return CareFocusStore.shared.first;
    }

    test('one stored area comes first, and several have no order', () async {
      expect(await firstOf([]), isNull);
      expect(await firstOf(['speech']), CareFocus.speech);
      // The stored order is the order of the taps, and no answer.
      expect(await firstOf(['speech', 'medications']), isNull);
      expect(await firstOf([for (final a in CareFocus.values) a.name]), isNull);
    });

    test('a first area counts only while it is chosen', () async {
      expect(
        await firstOf(['medications', 'speech'], 'speech'),
        CareFocus.speech,
      );
      expect(await firstOf(['medications', 'movement'], 'speech'), isNull);
      expect(await firstOf(['medications', 'movement'], 'balance'), isNull);
    });

    test('it is read back, and clearing leaves neither key', () async {
      SharedPreferences.setMockInitialValues({});
      final store = CareFocusStore.shared;
      await store.save({
        CareFocus.medications,
        CareFocus.speech,
      }, first: CareFocus.speech);
      await store.load();
      expect(store.first, CareFocus.speech);
      expect(store.selected, {CareFocus.medications, CareFocus.speech});

      await store.save(store.selected);
      await store.load();
      expect(store.first, isNull);

      await store.save({CareFocus.speech}, first: CareFocus.speech);
      await store.clear();
      expect(store.first, isNull);
      expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
    });
  });
}
