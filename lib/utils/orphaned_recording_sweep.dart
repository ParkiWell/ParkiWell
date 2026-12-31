import 'dart:async';
import 'dart:io';

import '../services/exported_file.dart'
    show isExportedFile, sharedFileReadingTime;
import 'temporary_folders.dart';

const Set<String> _mediaExtensions = {
  '.mp4', '.mov', '.temp', //
  '.jpg', '.jpeg', '.png', '.heic', '.heif', '.webp', '.gif',
};

/// The names of the recordings that an open page plays.
final Set<String> _inUse = <String>{};

/// Keeps the sweep away from the recording at [path] until [releaseRecording].
/// The page can be below others while a sweep runs.
void holdRecording(String path) => _inUse.add(_nameOf(path));

void releaseRecording(String path) => _inUse.remove(_nameOf(path));

/// Deletes the videos, photos, and exported files that are left in the temporary
/// folders.
///
/// Recordings are normally deleted when their screen disposes, but a
/// mid-session process death leaves an unencrypted video of the patient there.
/// The system camera and the pickers also keep a file of their own beside the
/// one that they hand over: a video that was just recorded, the full size of a
/// profile photo, and a backup file that was opened.
///
/// This runs when the app starts, after the camera and the photo picker were
/// used, and when a person signs out or erases their data. [keeping] is the path
/// of a file that a page is about to open.
///
/// A file that was just shared stays for [sharedFileReadingTime], because the
/// other app can still be reading it. It is deleted after that.
///
/// The search includes subfolders. The iOS camera records into
/// `camera/videos`, and on Android the video picker and the share sheet each
/// copy a file into a folder of their own.
Future<int> sweepOrphanedRecordings({String? keeping}) async {
  // The same file can have two paths on an iPhone, so the names are compared.
  final kept = keeping == null ? null : _nameOf(keeping);
  final now = DateTime.now();
  final shared = <File>[];
  var removed = 0;
  for (final dir in await temporaryFolders()) {
    if (!await dir.exists()) continue;
    final entities = dir.list(recursive: true, followLinks: false).handleError((
      Object _,
    ) {
      // An unreadable folder must not end the sweep of the others.
    });
    await for (final entity in entities) {
      if (entity is! File) continue;
      final name = _nameOf(entity.path);
      if (name == kept || _inUse.contains(name)) continue;
      final dot = name.lastIndexOf('.');
      final isMedia =
          dot != -1 && _mediaExtensions.contains(name.substring(dot));
      final isExport = isExportedFile(name);
      if (!isMedia && !isExport) continue;
      try {
        if ((isExport || _isShared(entity)) &&
            now.difference(await entity.lastModified()) <
                sharedFileReadingTime) {
          shared.add(entity);
          continue;
        }
        await entity.delete();
        removed++;
      } catch (_) {
        // Locked or already gone; the next launch retries.
      }
    }
  }
  if (shared.isNotEmpty) {
    Timer(sharedFileReadingTime, () => unawaited(_deleteAll(shared)));
  }
  return removed;
}

/// Android gives another app a copy in this folder.
bool _isShared(File file) =>
    file.parent.uri.pathSegments.lastWhere((part) => part.isNotEmpty) ==
    'share_plus';

Future<void> _deleteAll(List<File> files) async {
  for (final file in files) {
    try {
      if (await file.exists()) await file.delete();
    } on FileSystemException {
      // The next launch retries.
    }
  }
}

String _nameOf(String path) => File(path).uri.pathSegments.last.toLowerCase();
