import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../singleton.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_feedback.dart';
import '../widgets/status_card.dart';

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
        'You can restore your records from this file later.'
        '${Singleton().hasUnopenedRecords ? '\n\nSome earlier records or '
                  "changes can't be opened right now, so they won't be in the "
                  'file. To include them, restart your device and open '
                  'ParkiWell again before you export.' : ''}',
    details: const [
      DialogList('Included:', [
        'Symptom entries and custom symptoms',
        'Medications and dose records',
        'Practice sessions and Motion Coach results',
        'Your profile and weekly goals',
      ]),
      DialogList('Not included:', [
        'Your photo',
        'Health priorities and app settings',
      ]),
      StatusCard(
        title: "This file isn't encrypted",
        tone: StatusTone.attention,
        lines: [
          'Anyone who has it can read it. Keep it somewhere private, and share '
              'it only with people you trust.',
        ],
      ),
    ],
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

  Directory? folder;
  try {
    final payload = await Singleton().exportBackupJson();
    // A file, and not plain text: shared text lands in clipboard histories
    // and message previews. Each export gets a folder of its own, so the
    // cleanup of one never removes the file of another.
    final temporary = await getTemporaryDirectory();
    folder = await temporary.createTemp('parkiwell-backup-');
    final file = File('${folder.path}/${backupFileName(DateTime.now())}');
    await file.writeAsString(payload, flush: true);
    final result = await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'application/json')],
        subject: 'ParkiWell records',
        sharePositionOrigin: origin,
      ),
    );
    // On Android share() can return before the receiving app has read the
    // file. A dismissal without a pick deletes it at once. After a pick the
    // receiver gets two minutes, and the sweep at launch removes the file
    // if the process ends first.
    if (result.status == ShareResultStatus.dismissed) {
      await _deleteQuietly(folder);
    } else {
      final shared = folder;
      Timer(const Duration(minutes: 2), () => _deleteQuietly(shared));
    }
  } catch (_) {
    if (folder != null) await _deleteQuietly(folder);
    HapticUtils.error();
    showAppMessageOn(messenger, "Couldn't export the backup file. Try again.");
  }
}

/// "parkiwell-backup-2026-12-29.json". The sweep at launch finds the file by
/// the first part of this name.
String backupFileName(DateTime day) {
  String two(int number) => number.toString().padLeft(2, '0');
  return 'parkiwell-backup-${day.year}-${two(day.month)}-${two(day.day)}.json';
}

Future<void> _deleteQuietly(Directory folder) async {
  try {
    if (await folder.exists()) await folder.delete(recursive: true);
  } catch (_) {
    // The sweep at launch removes it.
  }
}
