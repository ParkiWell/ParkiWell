import 'dart:async';

import 'package:flutter/material.dart';

import '../services/today_plan.dart';
import '../utils/date_words.dart';
import '../widgets/app_feedback.dart';
import 'dose_recorder.dart';

/// How long the question ignores answers after it opens. The second tap of a
/// tremor lands on it while the person is not reading it yet.
const Duration _unread = Duration(milliseconds: 600);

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

  if (await _isAnotherDose(context, question, now)) {
    final rest = await recorder.confirm(question);
    return DoseReport(
      receipt: rest.receipt,
      refused: {
        for (final reason in {...report.refused.keys, ...rest.refused.keys})
          reason: [...?report.refused[reason], ...?rest.refused[reason]],
      },
    );
  }
  if (report.receipt != null || report.refused.isNotEmpty) {
    return DoseReport(receipt: report.receipt, refused: report.refused);
  }
  if (context.mounted) showAppMessage(context, 'No other dose was recorded.');
  return null;
}

Future<bool> _isAnotherDose(
  BuildContext context,
  DoseQuestion question,
  DateTime now,
) async {
  final recorded = [
    for (final MapEntry(key: dose, value: time) in question.takenNearby.entries)
      '${dose.name} is already recorded as taken at ${clockTime(context, time)}'
          '${DateUtils.isSameDay(time, now) ? '' : ' on ${shortDate(time, now)}'}.',
  ];
  while (context.mounted) {
    var isRead = false;
    final reading = Timer(_unread, () => isRead = true);
    final answer = await showChoiceDialog<bool>(
      context,
      title: 'Record another dose?',
      message: recorded.join('\n'),
      primary: const DialogChoice('Keep one record', false),
      others: const [DialogChoice('Record another dose', true)],
      cancelLabel: null,
    );
    reading.cancel();
    if (isRead) return answer ?? false;
  }
  return false;
}
