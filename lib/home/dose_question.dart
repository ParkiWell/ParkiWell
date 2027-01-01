import 'package:flutter/material.dart';

import '../services/dose_changes.dart' show TakenNearby;
import '../services/today_plan.dart';
import '../utils/date_words.dart';
import '../widgets/app_feedback.dart';
import 'dose_recorder.dart';
import 'dose_words.dart';

/// Saves [mark] for [doses]. When a medication is already recorded as taken near
/// that time, the person first says whether this is one more dose.
///
/// Returns null when there is nothing more to say: the answer was ignored, or
/// the person kept the records as they were.
Future<DoseReport?> saveDoses(
  BuildContext context,
  DoseRecorder recorder,
  List<PlannedDose> doses,
  DoseMark mark, {
  required DateTime now,
  DateTime? takenAt,
}) async {
  final report = await recorder.save(doses, mark, now: now, takenAt: takenAt);
  final question = report?.question;
  // Without a screen to ask on, the report says what was not recorded.
  if (report == null || question == null || !context.mounted) return report;

  final isAnother = await _askIfAnother(context, question, now);
  if (isAnother ?? false) {
    final rest = await recorder.confirm(question);
    return DoseReport(
      receipt: rest.receipt,
      refused: joinRefused(report.refused, rest.refused),
    );
  }
  // A question that was closed without an answer changes nothing.
  final (kept, open) = isAnother == null
      ? (null, const <PlannedDose>[])
      : await recorder.keepOne(question);
  if (report.receipt != null || report.refused.isNotEmpty) {
    return DoseReport(
      receipt: report.receipt?.withKept(kept),
      refused: report.refused,
    );
  }
  if (context.mounted) {
    final messenger = ScaffoldMessenger.of(context);
    final message = _keptMessage(context, question, kept, open, now);
    kept == null
        ? showAppMessageOn(messenger, message)
        : showUndoMessage(messenger, message, kept);
  }
  return null;
}

/// Says which dose the one record stands for now, or which dose is still
/// without one.
String _keptMessage(
  BuildContext context,
  DoseQuestion question,
  DoseReceipt? kept,
  List<PlannedDose> open,
  DateTime now,
) {
  String timeOf(PlannedDose dose) {
    if (dose.slot case final slot?) return clockTime(context, slot);
    final day = dose.day ?? now;
    return daysFrom(now, day).abs() < 2
        ? relativeDay(day, now)
        : calendarDay(day, now);
  }

  if (open.isNotEmpty) {
    return 'No new dose was added. ${doseNames(open)} '
        '${open.length == 1 ? 'is' : 'are'} still not recorded for '
        '${timeOf(open.first)}.';
  }
  if (kept == null) return "Your dose records haven't changed.";
  if (kept.doses.length > 1) {
    return 'Your existing records are now linked to the scheduled doses.';
  }
  final dose = kept.doses.single;
  final taken = clockTime(context, question.takenNearby[dose]!.at);
  return dose.slot == null
      ? 'Your $taken record of ${dose.name} is now linked to the scheduled dose.'
      : 'Your $taken record of ${dose.name} is now linked to the scheduled '
            '${timeOf(dose)} dose.';
}

/// Returns true for one more dose, false for the one that is recorded, and null
/// without an answer.
Future<bool?> _askIfAnother(
  BuildContext context,
  DoseQuestion question,
  DateTime now,
) {
  String describe(PlannedDose dose, TakenNearby near) {
    final name = near.details.isEmpty
        ? dose.name
        : '${dose.name} (${near.details})';
    final day = DateUtils.isSameDay(near.at, now)
        ? ''
        : ' on ${shortDate(near.at, now)}';
    return 'You already recorded $name as taken at '
        '${clockTime(context, near.at)}$day.';
  }

  final isOne = question.takenNearby.length == 1;
  return showChoiceDialog<bool>(
    context,
    title: isOne ? 'Is this a separate dose?' : 'Are these separate doses?',
    message: [
      for (final MapEntry(key: dose, value: near)
          in question.takenNearby.entries)
        describe(dose, near),
    ].join('\n'),
    primary: const DialogChoice('Keep one record', false),
    others: [
      DialogChoice(
        isOne ? 'Record a separate dose' : 'Record separate doses',
        true,
      ),
    ],
    cancelLabel: null,
  );
}
