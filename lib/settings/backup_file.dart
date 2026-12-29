import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../singleton.dart';
import '../utils/haptic_utils.dart';
import 'settings_widgets.dart';

/// Shares a file with every record, after a warning about what it holds.
///
/// [context] must stay mounted while the share sheet is open.
Future<void> saveBackupFile(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  // The confirmation comes first because the file holds the full health
  // record in readable form.
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      scrollable: true,
      actionsOverflowButtonSpacing: 8,
      title: const Text('Save a copy of your records?'),
      content: const Text(
        'The file holds your symptoms, medications, practice, and profile. '
        'It is not locked, so anyone who gets it can read it.\n\n'
        'Keep it somewhere private, and share it only with people you '
        'trust.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(c, true),
          child: const Text('Save a copy'),
        ),
      ],
    ),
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
    // A file, and not plain text: shared text lands in clipboard histories
    // and message previews.
    final directory = await getTemporaryDirectory();
    final file = File('${directory.path}/parkiwell-backup.json');
    await file.writeAsString(payload);
    final result = await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path)],
        subject: 'ParkiWell records',
        sharePositionOrigin: origin,
      ),
    );
    // On Android share() can return before the receiving app has read the
    // file. A dismissal without a pick deletes it at once. After a pick the
    // receiver gets two minutes, and the sweep at launch removes the file
    // if the process ends first.
    if (result.status == ShareResultStatus.dismissed) {
      await _deleteQuietly(file);
    } else {
      Timer(const Duration(minutes: 2), () => _deleteQuietly(file));
    }
  } catch (_) {
    HapticUtils.error();
    showSettingsMessage(
      messenger,
      'The copy could not be saved. Your records are unchanged.',
    );
  }
}

Future<void> _deleteQuietly(File file) async {
  try {
    if (await file.exists()) await file.delete();
  } catch (_) {
    // The sweep at launch removes it.
  }
}

/// What a copied backup holds, shown before anything is replaced.
@immutable
class BackupSummary {
  final DateTime? savedAt;
  final int symptoms;
  final int medications;
  final int sessions;

  const BackupSummary({
    required this.savedAt,
    required this.symptoms,
    required this.medications,
    required this.sessions,
  });

  bool get isEmpty => symptoms + medications + sessions == 0;

  /// Reads [text], or returns null when it is not a complete backup.
  static BackupSummary? tryParse(String text) {
    try {
      final decoded = jsonDecode(text);
      if (decoded is! Map || decoded['snapshot'] is! Map) return null;
      final snapshot = decoded['snapshot'] as Map;
      final progress = snapshot['recovery_progress'];
      int length(Object? value) => value is List ? value.length : 0;
      return BackupSummary(
        savedAt: DateTime.tryParse(
          decoded['exported_at']?.toString() ?? '',
        )?.toLocal(),
        symptoms: length(snapshot['logs']),
        medications: length(snapshot['schedules']),
        sessions: length(progress is Map ? progress['sessions'] : null),
      );
    } on FormatException {
      return null;
    }
  }
}
