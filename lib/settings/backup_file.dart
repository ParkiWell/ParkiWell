import 'dart:convert';

import 'package:flutter/material.dart';

import '../services/exported_file.dart';
import '../singleton.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_feedback.dart';

/// Shares a file with every record, after a warning about what it contains.
///
/// [context] must stay mounted while the share sheet is open.
Future<void> saveBackupFile(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  // The confirmation comes first because the file holds the full health
  // record in readable form.
  final confirmed = await showChoiceDialog<bool>(
    context,
    title: 'Export a backup file?',
    message:
        'The file contains your profile, weekly goals, custom symptoms, symptom '
        'entries, medications, dose records, practice sessions, and Motion '
        'Coach results. You can restore them from it later. It does not '
        'contain your photo or app settings.\n\n'
        '${Singleton().hasUnopenedRecords ? "Some earlier records or changes "
                  "can't be opened right now and are not in the file. To "
                  'include them, restart your device and open ParkiWell again '
                  'before you export.\n\n' : ''}'
        'The file is not encrypted, so anyone who has it can read it. '
        'Keep it somewhere private, and share it only with people you trust.',
    primary: const DialogChoice('Export file', true),
  );
  if (confirmed != true || !context.mounted) return;
  HapticUtils.lightImpact();

  // An iPad anchors the share sheet to a rectangle and fails without one.
  final box = context.findRenderObject() as RenderBox?;
  final origin = box == null || !box.hasSize
      ? null
      : Rect.fromCenter(
          center: box.localToGlobal(box.size.center(Offset.zero)),
          width: 2,
          height: 2,
        );

  try {
    final payload = await Singleton().exportBackupJson();
    await ExportedFile(
      name: backupFileName(DateTime.now()),
      mimeType: 'application/json',
      bytes: utf8.encode(payload),
    ).share(subject: 'ParkiWell records', origin: origin);
  } catch (_) {
    HapticUtils.error();
    showAppMessageOn(
      messenger,
      "Couldn't export the backup file. Your records are unchanged. Try "
      'again.',
    );
  }
}

/// "parkiwell-backup-2026-12-29.json".
String backupFileName(DateTime day) {
  String two(int number) => number.toString().padLeft(2, '0');
  return '$backupFilePrefix-${day.year}-${two(day.month)}-${two(day.day)}.json';
}
