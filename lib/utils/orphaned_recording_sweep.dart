import 'dart:io';

import 'package:path_provider/path_provider.dart';

const Set<String> _videoExtensions = {'.mp4', '.mov', '.temp'};

/// Plaintext backup exports left for share targets to read; stale copies
/// are cleared on the next launch (see settings export flow).
const String _backupFileName = 'parkiwell-backup.json';

/// Deletes exercise recordings stranded by a crash or OS kill, plus any
/// stale plaintext backup export.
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
      final name = entity.path.toLowerCase();
      final isBackup = name.endsWith(_backupFileName);
      final dot = name.lastIndexOf('.');
      final isVideo =
          dot != -1 && _videoExtensions.contains(name.substring(dot));
      if (!isBackup && !isVideo) continue;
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
