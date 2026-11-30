import 'dart:io';
import 'dart:typed_data';

import 'package:ajil/services/pdf_fonts.dart';
import 'package:bidi/bidi.dart' as bidi;
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';

void main() {
  // كل الحروف العربية بأشكالها الأربعة كما يخرجها المشكّل
  const letters = 'ءآأؤإئابةتثجحخدذرزسشصضطظعغفقكلمنهوىي';
  final words = <String>['شاي', 'علي', 'مستشفى', 'لا', 'سلام'];
  for (final l in letters.split('')) {
    words.addAll([l, 'ب$l', '$lب', 'ب$lب']);
  }

  for (final file in ['Tajawal-Regular', 'Tajawal-Bold']) {
    test('$file: كل أشكال الحروف العربية لها رسم في PDF', () {
      final bytes = File('assets/fonts/$file.ttf').readAsBytesSync();
      final font = TtfParser(ByteData.view(Uint8List.fromList(bytes).buffer));
      fixPresentationForms(font);
      final missing = <String>{};
      for (final w in words) {
        for (final c in bidi.BidiString.fromLogical(w).paragraphs.first.bidiText) {
          if (font.charToGlyphIndexMap[c] == null) missing.add('$w:U+${c.toRadixString(16).toUpperCase()}');
        }
      }
      expect(missing, isEmpty);
      // «ي» و«ى» المنفصلتان لا تتبادلان
      expect(font.charToGlyphIndexMap[0xFEF1], font.charToGlyphIndexMap[0x064A]);
      expect(font.charToGlyphIndexMap[0xFEEF], font.charToGlyphIndexMap[0x0649]);
    });
  }

  test('ArabicTtfFont يطبّق الإصلاح على خط المستند', () {
    final bytes = File('assets/fonts/Tajawal-Regular.ttf').readAsBytesSync();
    final f = ArabicTtfFont(ByteData.view(Uint8List.fromList(bytes).buffer)).buildFont(PdfDocument()) as PdfTtfFont;
    expect(f.font.charToGlyphIndexMap[0xFEF1], isNotNull);
    expect(f.font.charToGlyphIndexMap[0xFEF1], f.font.charToGlyphIndexMap[0x064A]);
  });
}
