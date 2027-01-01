/// Pictures that are compressed before the `pdf` package gets them.
///
/// The image class of the package takes raw pixels and keeps all of them until
/// the document is written. A long report with notes in another script would
/// then need more memory than a phone has.
library;

// The objects of the file format are in the `src` folder of the package, so its
// version is pinned.
// ignore_for_file: implementation_imports
import 'dart:isolate' show TransferableTypedData;
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/src/pdf/format/base.dart';
import 'package:pdf/src/pdf/format/dict.dart';
import 'package:pdf/src/pdf/format/dict_stream.dart';
import 'package:pdf/src/pdf/format/num.dart';
import 'package:pdf/src/pdf/obj/object.dart';
import 'package:pdf/widgets.dart' as pw;

import 'foreign_text.dart';
import 'pdf_tags.dart' show writeToPage;

/// The data of the pictures that this isolate has taken over. It can be taken
/// over once, and a document can be laid out more than once.
final Expando<Uint8List> _taken = Expando();

Uint8List _bytesOf(TransferableTypedData data) =>
    _taken[data] ??= data.materialize().asUint8List();

/// A [ForeignPicture] in a document. It is stored once and drawn as often as it
/// is needed.
class StoredPicture {
  StoredPicture(PdfDocument document, ForeignPicture picture)
    : _object = _store(
        document,
        width: picture.colors == null ? 1 : picture.pixelWidth,
        height: picture.colors == null ? 1 : picture.pixelHeight,
        bits: 8,
        space: '/DeviceRGB',
        // One pixel is enough for one color, because the shape has its own size.
        data: switch (picture.colors) {
          final colors? => _bytesOf(colors),
          null => Uint8List.fromList([
            for (final shift in const [16, 8, 0]) picture.color >> shift & 0xFF,
          ]),
        },
        isCompressed: picture.colors != null,
        more: {
          '/SMask': _store(
            document,
            width: picture.pixelWidth,
            height: picture.pixelHeight,
            bits: 4,
            space: '/DeviceGray',
            data: _bytesOf(picture.shape),
          ).ref(),
        },
      );

  final PdfObject<PdfDictStream> _object;

  static PdfObject<PdfDictStream> _store(
    PdfDocument document, {
    required int width,
    required int height,
    required int bits,
    required String space,
    required Uint8List data,
    bool isCompressed = true,
    Map<String, PdfDataType> more = const {},
  }) => PdfObject<PdfDictStream>(
    document,
    params: PdfDictStream(
      // The data goes into the file as it is.
      compress: false,
      data: data,
      values: {
        '/Type': const PdfName('/XObject'),
        '/Subtype': const PdfName('/Image'),
        '/Width': PdfNum(width),
        '/Height': PdfNum(height),
        '/BitsPerComponent': PdfNum(bits),
        '/ColorSpace': PdfName(space),
        if (isCompressed) '/Filter': const PdfName('/FlateDecode'),
        ...more,
      },
    ),
  );

  /// Draws the picture with its lower left corner at [x] and [y].
  void draw(
    pw.Context context,
    double x,
    double y,
    double width,
    double height,
  ) {
    final name = '/Picture${_object.objser}';
    final page = context.page.params;
    final resources = page['/Resources'] ??= PdfDict<PdfDataType>();
    final pictures = (resources as PdfDict)['/XObject'] ??=
        PdfDict<PdfDataType>();
    (pictures as PdfDict)[name] = _object.ref();
    String number(double value) => value.toStringAsFixed(3);
    writeToPage(
      context,
      'q ${number(width)} 0 0 ${number(height)} ${number(x)} ${number(y)} cm '
      '$name Do Q\n',
    );
  }
}
