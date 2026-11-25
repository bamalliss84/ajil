import 'dart:convert';

import 'package:ajil_core/ajil_core.dart';
import 'package:webcrypto/webcrypto.dart';

import '../core/config.dart';

/// يتحقق من توقيع ترخيص الباقة المحلية بالمفتاح العام المضمَّن في التطبيق — بلا نت.
/// null = توقيع خاطئ أو صيغة خاطئة أو التطبيق بُني بلا مفتاح (LICENSE_PUBLIC_KEY).
class LicenseVerifier {
  static Future<License?> verify(String token, {String publicKey = AppConfig.licensePublicKey}) async {
    if (publicKey.isEmpty) return null;
    final parts = License.split(token);
    if (parts == null) return null;
    try {
      final key = await EcdsaPublicKey.importSpkiKey(base64Decode(publicKey), EllipticCurve.p256);
      final ok = await key.verifyBytes(parts.signature, parts.message, Hash.sha256);
      return ok ? License.parse(token) : null;
    } catch (_) {
      return null;
    }
  }
}
