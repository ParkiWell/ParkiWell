import 'package:flutter/material.dart';

import '../services/today_plan.dart';
import 'home_clock.dart';

/// When a dose is planned: "Scheduled for 8:00 AM". A null [slot] belongs to
/// a medication without set times.
String scheduledLabel(BuildContext context, DateTime? slot, DateTime now) {
  if (slot == null) return 'Any time today';
  final time = 'Scheduled for ${clockTime(context, slot)}';
  return DateUtils.isSameDay(slot, now) ? time : '$time yesterday';
}

/// What the app knows about a dose. An open dose is "Not recorded", because
/// the app cannot tell whether it was taken.
String doseStatus(BuildContext context, PlannedDose dose, DateTime now) {
  switch (dose.phaseAt(now)) {
    case DosePhase.taken:
      final at = dose.record?.takenAt;
      return at == null ? 'Taken' : 'Taken at ${clockTime(context, at)}';
    case DosePhase.skipped:
      return 'Skipped';
    case DosePhase.overdue || DosePhase.anytime:
      return 'Not recorded';
    case DosePhase.due || DosePhase.later:
      return 'Scheduled';
  }
}

/// The recorded outcomes of a day: "4 doses taken, 1 skipped".
String doseCounts({required int taken, required int skipped}) {
  String doses(int count) => count == 1 ? '1 dose' : '$count doses';
  if (taken == 0) return '${doses(skipped)} skipped';
  final text = '${doses(taken)} taken';
  return skipped == 0 ? text : '$text, $skipped skipped';
}
