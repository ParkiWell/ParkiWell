import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Main/home.dart';
import 'package:parkiwell/home/medication_card.dart';
import 'package:parkiwell/home/today_timeline.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/services/care_focus.dart';
import 'package:parkiwell/services/practice_week.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/utils/log_timestamp.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'phone.dart';

/// Every selection of areas, each without a first area and with each of its
/// members as the first one.
Iterable<Priorities> everyChoice() sync* {
  for (var bits = 0; bits < 1 << CareFocus.values.length; bits++) {
    final chosen = {
      for (final area in CareFocus.values)
        if (bits & (1 << area.index) != 0) area,
    };
    yield Priorities(chosen: chosen);
    for (final first in chosen) {
      yield Priorities(chosen: chosen, first: first);
    }
  }
}

/// Home on a phone, with the records and the clock that a test sets.
///
/// Create it in `setUp`. It clears the records that all tests share.
class HomeBench {
  HomeBench() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    store = Singleton();
    clear();
    // Tests wait for a change of the version, so each one starts with a new one.
    unawaited(store.setTherapyGoals(weeklySpeech: 0, weeklyPhysical: 0));
    unawaited(CareFocusStore.shared.clear());
  }

  late final Singleton store;

  /// A Wednesday.
  DateTime now = DateTime(2026, 12, 23, 7, 20);

  /// Tall enough to build every section at once.
  static const Size tall = Size(402, 2400);

  void clear() {
    store
      ..log.clear()
      ..logIDs.clear()
      ..schedule.clear()
      ..scheduleIDs.clear()
      ..medicationEvents.clear()
      ..recoverySessions.clear();
  }

  void choose(Set<CareFocus> areas, {CareFocus? first}) =>
      unawaited(CareFocusStore.shared.save(areas, first: first));

  void addMedication(
    String id,
    String name, [
    String times = '',
    String details = '1 tablet',
  ]) {
    store.schedule.add([
      name,
      details,
      'Everyday',
      if (times.isNotEmpty) times,
    ]);
    store.scheduleIDs.add(id);
  }

  void addDose(
    String id,
    String name,
    DateTime at, {
    String status = 'taken',
  }) => store.medicationEvents.add({
    'id': '$id-$at',
    'schedule_id': id,
    'medication_name': name,
    'scheduled_at': at.toUtc().toIso8601String(),
    'taken_at': status == 'taken' ? at.toUtc().toIso8601String() : null,
    'status': status,
  });

  void addSymptom(DateTime at, String symptom, [String severity = 'Mild']) {
    store.log.add([formatLogTimestamp(at), symptom, severity]);
    store.logIDs.add('l${store.log.length}');
  }

  void addVideo(DateTime at, {required bool isSpeech}) =>
      store.recoverySessions.add({
        'id': 'v${store.recoverySessions.length}',
        'type': isSpeech ? 'speech' : 'physical',
        'video_id': isSpeech ? 'AZV3_NfcpVs' : '4wB43bbSdm8',
        'title': isSpeech ? 'Voice warm-up' : 'Seated workout',
        'completed_at': at.toUtc().toIso8601String(),
      });

  void addCoachSession(DateTime at, {String id = 'coach'}) =>
      store.recoverySessions.add({
        'id': id,
        'type': 'physical',
        'video_id': motionVideoId('check:${seatedArmRaiseExercise.exerciseId}'),
        'title': 'Motion Coach: ${seatedArmRaiseExercise.title}',
        'completed_at': at.toUtc().toIso8601String(),
      });

  List<Object?> get statuses => [
    for (final event in store.medicationEvents) event['status'],
  ];

  Future<void> pump(
    WidgetTester tester, {
    Size size = tall,
    double textScale = 1,
    bool dark = false,
    bool highContrast = false,
    bool reduceMotion = false,
  }) async {
    await tester.pumpWidget(const SizedBox());
    await pumpOnPhone(
      tester,
      Scaffold(body: HomeScreen(readClock: () => now)),
      size: size,
      textScale: textScale,
      dark: dark,
      highContrast: highContrast,
      reduceMotion: reduceMotion,
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 900));
  }

  Finder inCard(Finder finder) => _Visible(
    find.descendant(of: find.byType(MedicationCard), matching: finder),
  );

  Finder inDay(Finder finder) =>
      find.descendant(of: find.byType(TodayTimeline), matching: finder);

  bool shows(String text) => visible(text).evaluate().isNotEmpty;

  Finder visible(String text) => _Visible(find.text(text));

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

  /// Lets [time] pass on both clocks, because a pause can start on either one.
  Future<void> wait(WidgetTester tester, Duration time) async {
    await tester.runAsync(() => Future<void>.delayed(time));
    await tester.pump(time);
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> tapAndSave(WidgetTester tester, Finder target) async {
    final position = tester.getCenter(target);
    await tester.runAsync(() => tester.tapAt(position));
  }
}

/// Leaves out what the card lays out without showing it, to reserve the height.
class _Visible extends ChainedFinder {
  _Visible(super.parent);

  @override
  String get description => '$parent, visible';

  @override
  Iterable<Element> filter(Iterable<Element> parentCandidates) =>
      parentCandidates.where((element) {
        var isVisible = true;
        element.visitAncestorElements((ancestor) {
          final widget = ancestor.widget;
          if (widget is Visibility && !widget.visible) isVisible = false;
          return isVisible;
        });
        return isVisible;
      });
}
