/// Writes a document of the `pdf` package with little memory.
///
/// The package copies the whole file each time that it grows by 64 KB, and it
/// copies the document to one more isolate before that. For a report of many
/// pages this needs several times the memory of the file.
library;

// The objects of the file format are in the `src` folder of the package, so its
// version is pinned.
// ignore_for_file: implementation_imports
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/src/pdf/format/array.dart';
import 'package:pdf/src/pdf/format/stream.dart';
import 'package:pdf/src/pdf/format/string.dart';
import 'package:pdf/src/pdf/format/xref.dart';

/// The bytes of [document], which has no signature and no password.
Uint8List writePdf(PdfDocument document) {
  final table = PdfXrefTable(lastObjectId: document.objser);
  for (final object in document.objects.where((object) => object.inUse)) {
    object.prepare();
    if (object is PdfInfo) table.params['/Info'] = object.ref();
    table.objects.add(object);
  }
  final id = PdfString(
    document.documentID,
    format: PdfStringFormat.binary,
    encrypted: false,
  );
  table.params['/ID'] = PdfArray([id, id]);
  final output = _Parts();
  table.output(document.catalog, output);
  return output.output();
}

/// A stream that keeps what it gets in parts and joins them once.
class _Parts extends PdfStream {
  final BytesBuilder _parts = BytesBuilder(copy: false);

  /// The short writes, which would make too many parts.
  final Uint8List _short = Uint8List(1 << 16);
  int _used = 0;

  void _endShort() {
    if (_used == 0) return;
    _parts.add(_short.sublist(0, _used));
    _used = 0;
  }

  @override
  int get offset => _parts.length + _used;

  @override
  void putByte(int s) {
    if (_used == _short.length) _endShort();
    _short[_used++] = s;
  }

  @override
  void putBytes(List<int> s) {
    // The data of a picture stays where it is.
    if (s.length > 1 << 10) {
      _endShort();
      _parts.add(s);
      return;
    }
    if (s.length > _short.length - _used) _endShort();
    _short.setAll(_used, s);
    _used += s.length;
  }

  @override
  Uint8List output() {
    _endShort();
    return _parts.takeBytes();
  }
}
