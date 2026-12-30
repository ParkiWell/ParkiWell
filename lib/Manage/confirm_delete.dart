import 'package:flutter/material.dart';

import '../widgets/app_feedback.dart';

/// Asks before a record is deleted for good. Returns true to delete.
Future<bool> confirmDelete(
  BuildContext context, {
  required String title,
  required String message,
}) async =>
    await showChoiceDialog<bool>(
      context,
      title: title,
      message: message,
      primary: const DialogChoice('Delete', true, isDestructive: true),
    ) ??
    false;
