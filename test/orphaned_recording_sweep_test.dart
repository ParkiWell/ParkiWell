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
    final File picture = file('0b7c/profile.jpg');

    expect(await sweepOrphanedRecordings(), 4);
    expect(videos.where((File video) => video.existsSync()), isEmpty);
    expect(picture.existsSync(), isTrue);
  });
}
