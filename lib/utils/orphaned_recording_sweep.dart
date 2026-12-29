import 'dart:io';

import 'package:path_provider/path_provider.dart';

const Set<String> _videoExtensions = {'.mp4', '.mov', '.temp'};

/// Whether the file [name] is a backup file or a health summary. Both are
/// written unencrypted for the share sheet, and the file picker leaves a copy
/// of a backup file that was opened.
bool _isExport(String name) =>
    name.startsWith('parkiwell-backup') && name.endsWith('.json') ||
    name.endsWith('parkiwell-summary.txt');

/// Deletes exercise recordings stranded by a crash or OS kill, plus exported
/// files that were not removed after sharing.
///
/// Recordings are normally deleted when their screen disposes, but a
/// mid-session process death leaves an unencrypted video of the patient in
/// the cache directory. This sweep runs at startup, off the critical path.
///
/// The search includes subfolders. The iOS camera records into
/// `camera/videos`, and on Android the video picker and the share sheet each
/// copy a file into a folder of their own.
Future<int> sweepOrphanedRecordings() async {
  var removed = 0;
  for (final dir in await _candidateDirectories()) {
    if (!await dir.exists()) continue;
    final entities = dir.list(recursive: true, followLinks: false).handleError((
      Object _,
    ) {
      // An unreadable folder must not end the sweep of the others.
    });
    await for (final entity in entities) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last.toLowerCase();
      final dot = name.lastIndexOf('.');
      final isVideo =
          dot != -1 && _videoExtensions.contains(name.substring(dot));
      if (!isVideo && !_isExport(name)) continue;
      try {
        await entity.delete();
        removed++;
      } catch (_) {
        // Locked or already gone; the next launch retries.
      }
    }
  }
  return removed;
}

Future<List<Directory>> _candidateDirectories() async {
  final dirs = <Directory>[];
  try {
    dirs.add(await getTemporaryDirectory());
  } catch (_) {}
  try {
    dirs.add(await getApplicationCacheDirectory());
  } catch (_) {}
  return dirs;
}
