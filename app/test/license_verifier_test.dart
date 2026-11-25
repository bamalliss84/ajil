import 'dart:convert';

import 'package:ajil/services/license_verifier.dart';
import 'package:ajil_core/ajil_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webcrypto/webcrypto.dart';

// مفتاح وترخيص للاختبار فقط، موقّعان بنفس طريقة supabase/functions/_shared/license.ts (WebCrypto، r||s)
const _spki =
    'MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAE1J2ZcCYKpkGth9fbk/oXcKnnMWQSAUGjHKOzJa5xUN9c0YDJPBLPacaWSR/xOFHLfk8xx5o3SyrK6VO+05pbvw==';
const _token =
    'eyJ2IjoxLCJzdG9yZSI6InMxIiwiZGV2aWNlIjoiZDEiLCJka2V5IjoiazEiLCJkcGsiOiJjMTA5NTg4Nzc0ZWU0ODliZDE3YWY5NDcxNDBhZmU1NGNiMThmODFiOGVhM2I3YWEyNGI5YzJlMjQ5YjE3MzA5IiwicGxhbiI6ImxvY2FsIiwiZXhwIjoiMjAyNy0xMS0yNVQwMDowMDowMC4wMDBaIiwiaWF0IjoiMjAyNi0xMS0yNVQwMDowMDowMC4wMDBaIn0.QiFhq6J6TTZ4Yy5YH4GeWJck2uSplanihi600BO_99zJ8EyO0uOI_0NgSaiXPZxZAn9RBgCeSS6NdbBkE0GS_A';

/// webcrypto يحتاج مكتبة أصلية (`flutter pub run webcrypto:setup` + cmake) خارج الجوال
Future<bool> _webcryptoReady() async {
  try {
    await EcdsaPublicKey.importSpkiKey(base64Decode(_spki), EllipticCurve.p256);
    return true;
  } catch (_) {
    return false;
  }
}

void main() {
  late bool ready;
  setUpAll(() async => ready = await _webcryptoReady());

  test('ترخيص الخادم يُقبل بالمفتاح العام ويرتبط بالجهاز', () async {
    if (!ready) return markTestSkipped('webcrypto غير مجهّز لـ flutter test (يحتاج cmake) — يُختبر على الجوال');
    final l = await LicenseVerifier.verify(_token, publicKey: _spki);
    expect(l, isNotNull);
    expect(l!.plan, 'local');
    expect(l.boundTo(storeId: 's1', deviceId: 'd1', deviceKey: 'k1', publicKeySpkiB64: 'DEVPUB'), isTrue);
  });

  test('تعديل الانتهاء أو التوقيع أو غياب المفتاح يُرفض', () async {
    expect(await LicenseVerifier.verify(_token, publicKey: ''), isNull);
    if (!ready) return markTestSkipped('webcrypto غير مجهّز لـ flutter test (يحتاج cmake) — يُختبر على الجوال');
    final parts = _token.split('.');
    final forgedHead = parts[0].replaceFirst('MjAyNy', 'MjA5OS'); // 2027 ← 2099
    expect(await LicenseVerifier.verify('$forgedHead.${parts[1]}', publicKey: _spki), isNull);
    expect(await LicenseVerifier.verify('${parts[0]}.${parts[1].replaceRange(0, 4, 'AAAA')}', publicKey: _spki), isNull);
    expect(await LicenseVerifier.verify(_token, publicKey: ''), isNull);
    expect(await LicenseVerifier.verify('garbage', publicKey: _spki), isNull);
    expect(License.parse(_token)!.expiresAt.year, 2027);
  });
}
