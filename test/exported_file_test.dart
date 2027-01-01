import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/services/exported_file.dart';
import 'package:parkiwell/settings/backup_file.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/utils/orphaned_recording_sweep.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'export_channels.dart';
import 'phone.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ExportChannels channels;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    Singleton();
    channels = ExportChannels.install();
  });

  final file = ExportedFile(
    name: '$summaryFilePrefix 2026-12-01 to 2026-12-30.pdf',
    mimeType: 'application/pdf',
    bytes: utf8.encode('the report'),
  );

  /// Works with real files, so it cannot run on the clock of the test.
  Future<void> run(WidgetTester tester, Future<void> Function() work) async {
    await tester.runAsync(work);
  }

  group('sharing', () {
    testWidgets('a dismissed sheet leaves no copy', (tester) async {
      await run(tester, () async {
        await file.share(
          subject: 'Subject',
          origin: const Rect.fromLTWH(1, 2, 3, 4),
        );
        expect(channels.filesLeft, isEmpty);
      });
      final (:method, :content, :arguments) = channels.calls.single;
      expect(method, 'share');
      expect(utf8.decode(content), 'the report');
      expect(arguments['subject'], 'Subject');
      expect(arguments['originWidth'], 3);
      expect(arguments['mimeTypes'], ['application/pdf']);
      expect(arguments, isNot(contains('text')));
    });

    testWidgets('a failure leaves no copy and is reported', (tester) async {
      channels.answer = () => throw PlatformException(code: 'no');
      await run(tester, () async {
        await expectLater(
          file.share(subject: 'Subject'),
          throwsA(isA<PlatformException>()),
        );
        expect(channels.filesLeft, isEmpty);
      });
    });

    testWidgets('the receiving app has two minutes', (tester) async {
      channels.answer = () => 'com.example.mail';
      // Only the files are real here. The timer runs on the clock of the test.
      Future<void> letFilesWork(bool Function() isDone) async {
        for (var i = 0; i < 200 && !isDone(); i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
          await tester.pump();
        }
      }

      var isShared = false;
      final share = file.share(subject: 'Subject').then((_) => isShared = true);
      await letFilesWork(() => isShared);
      await share;
      // The file of the app and the copy of the plugin.
      expect(channels.filesLeft, hasLength(2));
      await tester.pump(const Duration(minutes: 1, seconds: 59));
      expect(channels.filesLeft, hasLength(2));
      await tester.pump(const Duration(seconds: 2));
      await letFilesWork(() => channels.filesLeft.isEmpty);
      expect(channels.filesLeft, isEmpty);
    });
  });

  group('saving', () {
    for (final isSaved in [true, false]) {
      testWidgets('answers $isSaved and deletes the file', (tester) async {
        channels.answer = () => isSaved;
        await run(tester, () async {
          expect(await file.save(), isSaved);
          expect(channels.filesLeft, isEmpty);
        });
        final (:method, :content, :arguments) = channels.calls.single;
        expect(method, 'save');
        expect(utf8.decode(content), 'the report');
        expect(arguments['name'], file.name);
        expect(arguments['mimeType'], 'application/pdf');
      });
    }

    testWidgets('a failed write is no save', (tester) async {
      channels.answer = () => throw PlatformException(code: 'document_failed');
      await run(tester, () async {
        await expectLater(file.save(), throwsA(isA<PlatformException>()));
        expect(channels.filesLeft, isEmpty);
      });
    });
  });

  group('printing', () {
    testWidgets('deletes the file when the dialog closes', (tester) async {
      channels.answer = () => null;
      await run(tester, () async {
        await file.print(pages: 6, origin: const Rect.fromLTWH(1, 2, 3, 4));
        expect(channels.filesLeft, isEmpty);
      });
      final (:method, :content, :arguments) = channels.calls.single;
      expect(method, 'print');
      expect(utf8.decode(content), 'the report');
      expect(arguments['pages'], 6);
      expect(arguments['origin'], [1, 2, 3, 4]);
    });

    testWidgets('is not offered where it does not work', (tester) async {
      await run(tester, () async {
        expect(await ExportedFile.canPrint(), isTrue);
        channels.canPrint = false;
        expect(await ExportedFile.canPrint(), isFalse);
        channels.removeDocuments();
        expect(await ExportedFile.canPrint(), isFalse);
      });
    });
  });

  test('the sweep knows every name that an export can have', () async {
    final names = [
      file.name,
      '$summaryFilePrefix 2026-12-01 to 2026-12-30.csv',
      '$summaryFilePrefix 2026-12-01 to 2026-12-30 (1).pdf',
      backupFileName(DateTime(2026, 12, 30)),
    ];
    final root = channels.folder.path;
    for (final (index, name) in names.indexed) {
      for (final place in ['parkiwell-export-$index', 'share_plus']) {
        File('$root/$place/$name')
          ..createSync(recursive: true)
          ..setLastModifiedSync(
            DateTime.now().subtract(sharedFileReadingTime * 2),
          );
      }
    }
    final other = File('$root/share_plus/community post.txt')..createSync();
    expect(await sweepOrphanedRecordings(), names.length * 2);
    expect(channels.filesLeft.map((file) => file.path), [other.path]);
  });

  testWidgets('a backup leaves no copy after the sheet was closed', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => saveBackupFile(context),
              child: const Text('Export'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Export'));
    await tester.pumpAndSettle();
    await tester.runAsync(() => tester.tap(find.text('Export file')));
    await waitUntil(
      tester,
      () => channels.calls.isNotEmpty && channels.filesLeft.isEmpty,
    );
    final (:method, :content, :arguments) = channels.calls.single;
    expect(method, 'share');
    expect(
      (jsonDecode(utf8.decode(content)) as Map)['backup_version'],
      isNotNull,
    );
    expect(arguments['subject'], 'ParkiWell records');
    expect(arguments['mimeTypes'], ['application/json']);
    expect(
      (arguments['paths'] as List).single,
      endsWith('/${backupFileName(DateTime.now())}'),
    );
    expect(channels.filesLeft, isEmpty);
    await tester.pumpAndSettle();
  });
}
