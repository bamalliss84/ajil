import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

/// خط Tajawal لملفات PDF (مضمّن في التطبيق حتى يعمل بدون إنترنت، وGoogle Fonts احتياطاً على الويب).
///
/// مكتبة pdf تشكّل العربي بأشكال العرض (FExx) وتعتمد على وجودها في الخط. Tajawal لا يحوي
/// «ي» المنفصلة (U+FEF1)، والمكتبة تربط «ي» خطأً بـ U+FEEF («ى» المنفصلة)، فتختفي الياء في
/// آخر كلمة مثل «شاي». [fixPresentationForms] يكمل الأشكال الناقصة من الحرف الأساسي.
class PdfFonts {
  static pw.ThemeData? _cached;

  static Future<pw.ThemeData> theme() async {
    final c = _cached;
    if (c != null) return c;
    ByteData regular, bold;
    try {
      regular = await rootBundle.load('assets/fonts/Tajawal-Regular.ttf');
      bold = await rootBundle.load('assets/fonts/Tajawal-Bold.ttf');
    } catch (_) {
      regular = (await PdfGoogleFonts.tajawalRegular() as pw.TtfFont).data;
      bold = (await PdfGoogleFonts.tajawalBold() as pw.TtfFont).data;
    }
    return _cached = pw.ThemeData.withFont(base: ArabicTtfFont(regular), bold: ArabicTtfFont(bold));
  }
}

/// الأشكال المنفصلة التي قد تنقص من الخط ← الحرف الأساسي الذي له نفس الرسم
const isolatedFallbacks = <int, int>{
  0xFEF1: 0x064A, // ي
  0xFEEF: 0x0649, // ى
};

/// يكمل في جدول الخط ما ينقصه من [isolatedFallbacks] (لا يغيّر ما هو موجود)
void fixPresentationForms(TtfParser font) {
  final map = font.charToGlyphIndexMap;
  // المكتبة تكتب فوق «ى» المنفصلة رسم «ي»؛ نعيدها لرسم «ى» إن وُجد
  final maksura = map[0x0649];
  if (maksura != null) map[0xFEEF] = maksura;
  isolatedFallbacks.forEach((form, base) {
    final g = map[base];
    if (g != null && (map[form] == null || form == 0xFEEF)) map[form] = g;
  });
}

class ArabicTtfFont extends pw.TtfFont {
  ArabicTtfFont(super.data);

  @override
  PdfFont buildFont(PdfDocument pdfDocument) {
    final f = super.buildFont(pdfDocument);
    if (f is PdfTtfFont) fixPresentationForms(f.font);
    return f;
  }
}
