/// Files with readable health records that a person takes out of the app: the
/// health summary, its spreadsheet, and a backup.
///
/// Such a file is not encrypted. It is written when a person asks for it, and
/// every copy that the app or a plugin made is deleted again.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Names of the files that [isExportedFile] has to recognize.
const String backupFilePrefix = 'parkiwell-backup';
const String summaryFilePrefix = 'ParkiWell health summary';

/// Whether [name] is one of these files. The sweep at launch deletes what a
/// closed app left behind. The system can add a number to a name, and earlier
/// versions wrote the summary as a text file.
bool isExportedFile(String name) {
  final lower = name.toLowerCase();
  bool matches(String prefix, List<String> endings) =>
      lower.startsWith(prefix.toLowerCase()) && endings.any(lower.endsWith);
  return matches(backupFilePrefix, const ['.json']) ||
      matches(summaryFilePrefix, const ['.pdf', '.csv']) ||
      lower.endsWith('parkiwell-summary.txt');
}

/// How long a receiving app may read a file after it was shared. On Android the
/// share sheet closes before that app has read it.
const Duration sharedFileReadingTime = Duration(minutes: 2);

/// One file that leaves the app.
class ExportedFile {
  const ExportedFile({
    required this.name,
    required this.mimeType,
    required this.bytes,
  });

  final String name;
  final String mimeType;
  final Uint8List bytes;

  static const MethodChannel _channel = MethodChannel('parkiwell/documents');

  /// The last share of each name, so that the end of an earlier one does not
  /// delete the copy of a later one.
  static final Map<String, Object> _lastShare = {};

  /// Opens the share sheet of the system. Returns when it closes, and throws
  /// when it cannot open. A closed sheet does not tell whether anything was
  /// sent. [origin] is the button, which an iPad needs for its place.
  Future<void> share({required String subject, Rect? origin}) async {
    final share = _lastShare[name] = Object();
    final file = await _write();
    // Android gets a copy in the folder of the plugin.
    final copy = File('${file.parent.parent.path}/share_plus/$name');
    Future<void> delete() async {
      await _delete(file.parent);
      if (_lastShare[name] == share) await _delete(copy);
    }

    try {
      final result = await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: mimeType)],
          subject: subject,
          sharePositionOrigin: origin,
        ),
      );
      if (result.status == ShareResultStatus.dismissed) {
        await delete();
      } else {
        Timer(sharedFileReadingTime, delete);
      }
    } catch (_) {
      await delete();
      rethrow;
    }
  }

  /// Asks where to keep the file and puts it there. Returns false when the
  /// person canceled, and throws when the file could not be written.
  Future<bool> save() async {
    final file = await _write();
    try {
      final saved = await _channel.invokeMethod<bool>('save', {
        'path': file.path,
        'name': name,
        'mimeType': mimeType,
      });
      return saved ?? false;
    } finally {
      await _delete(file.parent);
    }
  }

  /// Opens the print dialog of the system for a PDF with this many [pages].
  /// Returns when it closes, and throws when printing failed. A closed dialog
  /// does not tell whether a page came out.
  Future<void> print({required int pages, Rect? origin}) async {
    final file = await _write();
    try {
      await _channel.invokeMethod<void>('print', {
        'path': file.path,
        'name': name,
        'pages': pages,
        if (origin != null)
          'origin': [origin.left, origin.top, origin.width, origin.height],
      });
    } finally {
      await _delete(file.parent);
    }
  }

  /// Whether this device can print.
  static Future<bool> canPrint() async {
    try {
      return await _channel.invokeMethod<bool>('canPrint') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Writes the file to a folder of its own, so that two of them never mix.
  Future<File> _write() async {
    final temporary = await getTemporaryDirectory();
    final folder = await temporary.createTemp('parkiwell-export-');
    try {
      return await File(
        '${folder.path}/$name',
      ).writeAsBytes(bytes, flush: true);
    } catch (_) {
      await _delete(folder);
      rethrow;
    }
  }

  static Future<void> _delete(FileSystemEntity entity) async {
    try {
      if (await entity.exists()) await entity.delete(recursive: true);
    } catch (_) {
      // The sweep at launch removes it.
    }
  }
}
