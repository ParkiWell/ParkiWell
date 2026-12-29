import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/utils/orphaned_recording_sweep.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('removes stranded videos in every folder and nothing else', () async {
    final Directory root = Directory.systemTemp.createTempSync('sweep');
    addTearDown(() => root.deleteSync(recursive: true));
    const MethodChannel channel = MethodChannel(
      'plugins.flutter.io/path_provider',
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => root.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    File file(String name) =>
        File('${root.path}/$name')..createSync(recursive: true);
    // The iOS camera, an Android recording, a picked copy, and a shared copy.
    final List<File> videos = <File>[
      file('camera/videos/REC_1.mp4'),
      file('REC2.mp4'),
      file('0b7c/picked.MOV'),
      file('share_plus/REC_1.mp4'),
    ];
    // Exports with a readable health record, and a picked copy of one.
    final List<File> exports = <File>[
      file('parkiwell-backup-x1/parkiwell-backup-2026-12-29.json'),
      file('parkiwell-backup.json'),
      file('0b7c/parkiwell-backup-2026-12-29 (1).json'),
      file('parkiwell-summary-x1/parkiwell-summary.txt'),
    ];
    final List<File> others = <File>[
      file('0b7c/profile.jpg'),
      file('settings.json'),
      file('parkiwell-backup-x1/notes.txt'),
    ];

    expect(await sweepOrphanedRecordings(), 8);
    expect(
      videos.followedBy(exports).where((File file) => file.existsSync()),
      isEmpty,
    );
    expect(others.every((File file) => file.existsSync()), isTrue);
  });
}
