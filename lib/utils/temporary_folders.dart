import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Stands in for the `tmp` folder of an iPhone. Tests set it, because the
/// temporary folder of a computer belongs to every program on it.
@visibleForTesting
Directory? debugPhoneTemporaryFolder;

/// Every folder in which the app and its plugins put files for a short time.
///
/// On iOS, both functions of `path_provider` name the caches folder. The camera
/// and the photo picker write into `tmp` beside it, which only
/// [Directory.systemTemp] names. A folder that cannot be found is left out.
Future<List<Directory>> temporaryFolders() async {
  final folders = <Directory>[];
  for (final folder in [getTemporaryDirectory, getApplicationCacheDirectory]) {
    try {
      folders.add(await folder());
    } catch (_) {}
  }
  final phone =
      debugPhoneTemporaryFolder ??
      (Platform.isIOS ? Directory.systemTemp : null);
  if (phone != null) folders.add(phone);
  return folders;
}
