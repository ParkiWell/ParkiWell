import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// One element of the structure of a PDF, as a screen reader meets it. The text of
/// a figure is its description, and not the labels that are drawn in it.
typedef PdfElement = ({String type, String text, int page});

/// Reads the files that `summary_pdf.dart` writes. It knows only the forms that
/// the `pdf` package uses.
class PdfReader {
  PdfReader(this.bytes) {
    final source = latin1.decode(bytes);
    for (final match in RegExp(r'(\d+) 0 obj\s').allMatches(source)) {
      final body = source.substring(
        match.end,
        source.indexOf('endobj', match.end),
      );
      final stream = body.indexOf('>>stream\n');
      final isStream = stream >= 0;
      final id = int.parse(match[1]!);
      _objects[id] = isStream ? body.substring(0, stream + 2) : body;
      if (!isStream) continue;
      final length = int.parse(
        RegExp(r'/Length (\d+)').firstMatch(_objects[id]!)![1]!,
      );
      final start = match.end + stream + 9;
      final data = Uint8List.sublistView(bytes, start, start + length);
      _streams[id] = _objects[id]!.contains('/FlateDecode')
          ? zlib.decode(data)
          : data;
    }
    for (final id in _refsAfter('/Kids[', _objects.values.first)) {
      _readPage(id);
    }
    _readElements();
  }

  final Uint8List bytes;
  final Map<int, String> _objects = {};
  final Map<int, List<int>> _streams = {};
  final Map<int, Map<int, int>> _letters = {};

  /// The text of each marked part, by page and number.
  final Map<(int, int), String> _marked = {};
  final List<int> _pages = [];

  /// What is drawn as decoration on each page, such as its foot.
  final List<String> decoration = [];

  /// In reading order.
  final List<PdfElement> elements = [];

  int get pages => _pages.length;

  /// Every text of the document, without the decoration.
  String get text => elements.map((element) => element.text).join('\n');

  /// Every byte of the file, with the compressed parts opened. A name could
  /// hide in any of them.
  List<List<int>> get everything => [bytes, ..._streams.values];

  /// The entries about the file, such as its title.
  String get information =>
      _objects.values.firstWhere((object) => object.contains('/CreationDate'));

  String get catalog =>
      _objects.values.firstWhere((object) => object.contains('/Type/Catalog'));

  /// The size of the paper in points.
  (double, double) get paper {
    final box = RegExp(
      r'/MediaBox\[0 0 ([\d.]+) ([\d.]+)\]',
    ).firstMatch(_objects[_pages.first]!)!;
    return (double.parse(box[1]!), double.parse(box[2]!));
  }

  static Iterable<int> _refsAfter(String key, String object) {
    final start = object.indexOf(key);
    if (start < 0) return const [];
    final end = object.indexOf(']', start);
    return RegExp(r'(\d+) 0 R')
        .allMatches(object.substring(start, end))
        .map((match) => int.parse(match[1]!));
  }

  static int _ref(String key, String object) =>
      int.parse(RegExp('$key (\\d+) 0 R').firstMatch(object)![1]!);

  /// The letter of each code of a font.
  Map<int, int> _lettersOf(int font) => _letters[font] ??= {
    for (final match in RegExp(
      r'^<([0-9A-F]{4})> <([0-9A-F]+)>$',
      multiLine: true,
    ).allMatches(latin1.decode(_streams[_ref('/ToUnicode', _objects[font]!)]!)))
      int.parse(match[1]!, radix: 16): int.parse(match[2]!, radix: 16),
  };

  void _readPage(int id) {
    final object = _objects[id]!;
    final fonts = {
      for (final match in RegExp(r'/(F\d+) (\d+) 0 R').allMatches(object))
        match[1]!: int.parse(match[2]!),
    };
    final content = latin1.decode(_streams[_ref('/Contents', object)]!);
    final decorated = StringBuffer();
    int? mark;
    var font = 0;
    for (final match in RegExp(
      r'/(F\d+) [\d.]+ Tf|/MCID (\d+)>> BDC|/Artifact BMC|<([0-9a-f]+)>\]?\s*T[jJ]',
    ).allMatches(content)) {
      if (match[1] case final name?) {
        font = fonts[name]!;
      } else if (match[2] case final number?) {
        mark = int.parse(number);
        _marked[(id, mark)] = '';
      } else if (match[3] case final codes?) {
        final letters = _lettersOf(font);
        final text = String.fromCharCodes([
          for (var i = 0; i < codes.length; i += 4)
            letters[int.parse(codes.substring(i, i + 4), radix: 16)]!,
        ]);
        if (mark == null) {
          decorated.write(text);
        } else {
          _marked[(id, mark)] = _marked[(id, mark)]! + text;
        }
      } else {
        mark = null;
      }
    }
    _pages.add(id);
    decoration.add(decorated.toString());
  }

  void _readElements() {
    for (final object in _objects.values) {
      final type = RegExp(r'/Type/StructElem/S/(\w+)').firstMatch(object);
      final number = RegExp(r'/K\[(\d+)\]').firstMatch(object);
      if (type == null || number == null) continue;
      final page = _ref('/Pg', object);
      final description = RegExp(r'/Alt\(([^)]*)\)').firstMatch(object);
      elements.add((
        type: type[1]!,
        text: description?[1] ?? _marked[(page, int.parse(number[1]!))]!,
        page: _pages.indexOf(page) + 1,
      ));
    }
  }
}

/// Whether [text] is in [bytes] in any of the forms that a PDF writes it in.
bool holdsText(List<int> bytes, String text) => [
  utf8.encode(text),
  [
    for (final unit in text.codeUnits) ...[unit >> 8, unit & 0xFF],
  ],
  [
    for (final unit in text.codeUnits) ...[unit & 0xFF, unit >> 8],
  ],
].any((form) => _indexOf(bytes, form) >= 0);

int _indexOf(List<int> bytes, List<int> part) {
  for (var i = 0; i + part.length <= bytes.length; i++) {
    var matched = 0;
    while (matched < part.length && bytes[i + matched] == part[matched]) {
      matched++;
    }
    if (matched == part.length) return i;
  }
  return -1;
}
