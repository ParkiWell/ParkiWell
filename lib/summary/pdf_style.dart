/// The colors and sizes of the PDF, in points. Text stays readable for older
/// people on paper, and every color stays apart from the others in grayscale.
library;

import 'package:pdf/pdf.dart';

const PdfColor ink = PdfColor.fromInt(0xFF0F172A);
const PdfColor softInk = PdfColor.fromInt(0xFF475569);

/// For what is hardly worth a look, such as a zero. It still has a contrast of
/// 4.7:1 on white.
const PdfColor quietInk = PdfColor.fromInt(0xFF64748B);
const PdfColor accent = PdfColor.fromInt(0xFF1949B8);
const PdfColor headFill = PdfColor.fromInt(0xFFEBF1FF);
const PdfColor rule = PdfColor.fromInt(0xFFCBD5E1);
const PdfColor strongRule = PdfColor.fromInt(0xFF7789A6);

const double titleSize = 23;
const double sectionSize = 15;
const double partSize = 11.5;
const double bodySize = 10.5;
const double figureSize = 17;
const double tableSize = 10;
const double noteSize = 9.5;
const double denseSize = 9;
const double footerSize = 9;
