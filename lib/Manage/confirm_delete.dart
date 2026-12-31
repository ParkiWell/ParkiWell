import 'package:flutter/material.dart';

import '../widgets/app_feedback.dart';

/// Asks before something is deleted. Returns true to delete.
///
/// The answer that keeps it, [keepLabel], comes first and is filled, so the
/// largest target is the safe one for a hand with a tremor.
Future<bool> confirmDelete(
  BuildContext context, {
  required String title,
  required String message,
  required String keepLabel,
  String deleteLabel = 'Delete',
}) async =>
    await showChoiceDialog<bool>(
      context,
      title: title,
      message: message,
      primary: DialogChoice(keepLabel, false),
      others: [DialogChoice(deleteLabel, true, isDestructive: true)],
      cancelLabel: null,
    ) ??
    false;
