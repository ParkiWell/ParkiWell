import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the app asked the system to do with a file, and what was in the file.
typedef ExportCall = ({
  String method,
  Uint8List content,
  Map<Object?, Object?> arguments,
});

/// Stands in for the share sheet, the save dialog, and the print dialog. The
/// files are real and in a folder of their own.
class ExportChannels {
  ExportChannels._();

  static const _paths = MethodChannel('plugins.flutter.io/path_provider');
  static const _share = MethodChannel('dev.fluttercommunity.plus/share');
  static const _documents = MethodChannel('parkiwell/documents');

  final Directory folder = Directory.systemTemp.createTempSync('exports');
  final List<ExportCall> calls = [];

  /// The answer of the next dialogs. An empty text is a share sheet that was
  /// closed.
  Object? Function() answer = () => '';
  bool canPrint = true;

  static void _handle(
    MethodChannel channel,
    Future<Object?> Function(MethodCall call)? handler,
  ) => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, handler);

  /// Works until the end of the test.
  static ExportChannels install() {
    final channels = ExportChannels._();
    _handle(_paths, (_) async => channels.folder.path);
    _handle(_share, channels._onShare);
    _handle(_documents, channels._onDocument);
    addTearDown(() {
      for (final channel in [_paths, _share, _documents]) {
        _handle(channel, null);
      }
      channels.folder.deleteSync(recursive: true);
    });
    return channels;
  }

  void removeDocuments() => _handle(_documents, null);

  List<File> get filesLeft {
    while (true) {
      try {
        return folder.listSync(recursive: true).whereType<File>().toList();
      } on PathNotFoundException {
        // A folder went away while it was read.
      }
    }
  }

  Future<Object?> _onShare(MethodCall call) async {
    final arguments = call.arguments as Map<Object?, Object?>;
    final source = File((arguments['paths']! as List).single as String);
    // Android copies a shared file to a folder of the plugin.
    final copy =
        File('${folder.path}/share_plus/${source.uri.pathSegments.last}')
          ..createSync(recursive: true)
          ..writeAsBytesSync(source.readAsBytesSync());
    calls.add((
      method: call.method,
      content: copy.readAsBytesSync(),
      arguments: arguments,
    ));
    return answer();
  }

  Future<Object?> _onDocument(MethodCall call) async {
    if (call.method == 'canPrint') return canPrint;
    final arguments = call.arguments as Map<Object?, Object?>;
    calls.add((
      method: call.method,
      content: File(arguments['path']! as String).readAsBytesSync(),
      arguments: arguments,
    ));
    return answer();
  }
}
