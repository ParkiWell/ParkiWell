import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/services/exported_file.dart';
import 'package:parkiwell/utils/orphaned_recording_sweep.dart';
import 'package:parkiwell/utils/temporary_folders.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // On an iPhone the camera writes beside the folders that path_provider names.
  test(
    'removes a stranded video from the temporary folder of an iPhone',
    () async {
      final Directory root = Directory.systemTemp.createTempSync('sweep');
      addTearDown(() => root.deleteSync(recursive: true));
      const MethodChannel channel = MethodChannel(
        'plugins.flutter.io/path_provider',
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => '${root.path}/Library/Caches',
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      debugPhoneTemporaryFolder = Directory('${root.path}/tmp');
      addTearDown(() => debugPhoneTemporaryFolder = null);

      final File video = File('${root.path}/tmp/camera/videos/REC_1.mp4')
        ..createSync(recursive: true);
      final File kept = File('${root.path}/Documents/holiday.mp4')
        ..createSync(recursive: true);
      expect(await sweepOrphanedRecordings(), 1);
      expect(video.existsSync(), isFalse);
      expect(kept.existsSync(), isTrue);
    },
  );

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

    // A shared file stays for a while, see below.
    final DateTime earlier = DateTime.now().subtract(
      const Duration(minutes: 3),
    );
    File file(String name) => File('${root.path}/$name')
      ..createSync(recursive: true)
      ..setLastModifiedSync(earlier);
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
    // The picker keeps the full size of a photo beside the one it hands over.
    final List<File> photos = <File>[
      file('0b7c/profile.jpg'),
      file('image_picker_1A2B.HEIC'),
    ];
    final List<File> others = <File>[
      file('settings.json'),
      file('parkiwell-backup-x1/notes.txt'),
    ];

    final File inUse = file('image_picker_3C.MOV');
    expect(await sweepOrphanedRecordings(keeping: inUse.path), 10);
    expect(inUse.existsSync(), isTrue);
    expect(
      videos
          .followedBy(exports)
          .followedBy(photos)
          .where((File file) => file.existsSync()),
      isEmpty,
    );
    expect(others.every((File file) => file.existsSync()), isTrue);
  });

  testWidgets('leaves what an app or a page still reads', (tester) async {
    final Directory root = Directory.systemTemp.createTempSync('sweep');
    addTearDown(() => root.deleteSync(recursive: true));
    const MethodChannel channel = MethodChannel(
      'plugins.flutter.io/path_provider',
    );
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (_) async => root.path,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    File file(String name) =>
        File('${root.path}/$name')..createSync(recursive: true);
    final List<File> justShared = <File>[
      file('share_plus/parkiwell-backup-2026-12-29.json'),
      file('share_plus/REC_1.mp4'),
      file('parkiwell-export-1/ParkiWell health summary.pdf'),
    ];
    final File played = file('REC2.mp4');
    final File left = file('REC3.mp4');
    bool there(File file) => file.existsSync();

    holdRecording(played.path);
    await tester.runAsync(() async {
      expect(await sweepOrphanedRecordings(), 1);
    });
    expect(there(left), isFalse);
    expect(there(played), isTrue);
    expect(justShared.every(there), isTrue);

    releaseRecording(played.path);
    for (final File file in justShared) {
      file.setLastModifiedSync(
        DateTime.now().subtract(sharedFileReadingTime * 2),
      );
    }
    await tester.runAsync(() async {
      expect(await sweepOrphanedRecordings(), 4);
    });
    expect(justShared.any(there), isFalse);
  });
}
