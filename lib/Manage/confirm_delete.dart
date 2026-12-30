import 'package:flutter/material.dart';

import '../widgets/app_feedback.dart';

/// Asks before a record is deleted. Returns true to delete. The answer that
/// keeps the record, [keepLabel], comes first.
Future<bool> confirmDelete(
  BuildContext context, {
  required String title,
  required String message,
  required String keepLabel,
}) async =>
    await showChoiceDialog<bool>(
      context,
      title: title,
      message: message,
      primary: DialogChoice(keepLabel, false),
      others: const [DialogChoice('Delete', true, isDestructive: true)],
      cancelLabel: null,
    ) ??
    false;
