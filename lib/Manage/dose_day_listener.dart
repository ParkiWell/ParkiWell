import 'dart:async';

import 'package:flutter/widgets.dart';

import '../home/dose_recorder.dart';
import '../services/today_plan.dart';
import 'health_records.dart';
import 'medication_day.dart';

/// Holds the doses of the day for a screen, and keeps them right as the
/// records change and as time passes.
mixin DoseDayListener<T extends StatefulWidget> on HealthRecordsListener<T> {
  final DoseRecorder recorder = DoseRecorder();
  late final AppLifecycleListener _lifecycle;
  Timer? _clock;

  MedicationDay day = const MedicationDay([]);

  /// The doses on the main card. While a new record settles, the card keeps
  /// the doses it is confirming, and [settled] holds their answer.
  DoseMoment? moment;
  DoseMark? settled;

  /// The keys of the doses that the main card asks for with its own button.
  Set<String> get dosesOnCard => {
    if (moment case final shown? when shown.isWaiting)
      for (final dose in shown.doses) dose.key,
  };

  /// The doses this screen shows out of the whole day.
  Iterable<PlannedDose> selectDoses(MedicationDay all) => all.doses;

  @override
  void initState() {
    super.initState();
    recorder.addListener(_refresh);
    // Timers stop while the app is suspended.
    _lifecycle = AppLifecycleListener(onResume: _refresh);
  }

  @override
  void dispose() {
    _clock?.cancel();
    _lifecycle.dispose();
    recorder.dispose();
    super.dispose();
  }

  void _refresh() => updateWhenShown();

  /// Reads the day. A screen calls this from [readRecords].
  void readDoses() {
    final now = DateTime.now();
    final all = MedicationDay.of(singleton, now);
    day = MedicationDay(
      List.unmodifiable(selectDoses(all)),
      date: all.date,
      week: all.week,
      unlisted: all.unlisted,
      anytime: all.anytime,
    );
    _clock?.cancel();
    _clock = Timer(day.nextChange(now).difference(now), _refresh);

    final shown = moment;
    if (shown == null || !recorder.isSettling) {
      moment = doseMomentOf(day.doses, now);
      settled = null;
      return;
    }
    final saved = [
      for (final dose in shown.doses)
        day.doses
            .where(
              (current) =>
                  current.scheduleId == dose.scheduleId &&
                  current.slot == dose.slot &&
                  !current.isOpen,
            )
            .firstOrNull,
    ];
    settled = saved.contains(null)
        ? null
        : (saved.first!.isTaken ? DoseMark.taken : DoseMark.skipped);
  }
}
