import 'dart:convert';

import 'package:crypto/crypto.dart';

/// ترخيص الباقة المحلية الموقّع من الخادم (docs/DECISIONS.md §4)
/// الصيغة: base64url(JSON) "." base64url(توقيع ECDSA P-256/SHA-256 بصيغة r||s) — مثل supabase/functions/_shared/license.ts.
/// هنا التحليل والقواعد فقط؛ التحقق من التوقيع في التطبيق (webcrypto) بالمفتاح العام المضمَّن فيه.
class License {
  /// بعد الانتهاء: مهلة 7 أيام ثم «قراءة فقط» (نفس قاعدة الاشتراك)
  static const graceDays = 7;

  final String storeId;
  final String deviceId;
  final String deviceKey;

  /// sha256 (hex) لنص المفتاح العام للجهاز (SPKI base64)
  final String devicePubHash;
  final String plan;
  final DateTime expiresAt;
  final DateTime issuedAt;

  /// النص الكامل كما جاء من الخادم (يُحفظ كما هو)
  final String token;

  const License({
    required this.storeId,
    required this.deviceId,
    required this.deviceKey,
    required this.devicePubHash,
    required this.plan,
    required this.expiresAt,
    required this.issuedAt,
    required this.token,
  });

  /// يفصل الترخيص: النص الموقَّع (الجزء الأول كما هو) والتوقيع. null إن كانت الصيغة خاطئة.
  static ({List<int> message, List<int> signature})? split(String token) {
    final parts = token.split('.');
    if (parts.length != 2 || parts[0].isEmpty || parts[1].isEmpty) return null;
    try {
      return (message: ascii.encode(parts[0]), signature: base64Url.decode(base64Url.normalize(parts[1])));
    } catch (_) {
      return null;
    }
  }

  /// يقرأ محتوى الترخيص (بعد التحقق من التوقيع)
  static License? parse(String token) {
    final parts = token.split('.');
    if (parts.length != 2) return null;
    try {
      final j = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[0])))) as Map<String, dynamic>;
      if (j['v'] != 1) return null;
      return License(
        storeId: j['store'] as String,
        deviceId: j['device'] as String,
        deviceKey: j['dkey'] as String,
        devicePubHash: j['dpk'] as String,
        plan: j['plan'] as String,
        expiresAt: DateTime.parse(j['exp'] as String),
        issuedAt: DateTime.parse(j['iat'] as String),
        token: token,
      );
    } catch (_) {
      return null;
    }
  }

  /// بصمة المفتاح العام كما يحسبها الخادم
  static String pubHash(String publicKeySpkiB64) => sha256.convert(utf8.encode(publicKeySpkiB64)).toString();

  /// الترخيص لهذه البقالة وهذا الجهاز ومفتاحه فقط — نسخه لجوال آخر لا ينفع
  bool boundTo({required String storeId, required String deviceId, required String deviceKey, required String publicKeySpkiB64}) =>
      this.storeId == storeId &&
      this.deviceId == deviceId &&
      this.deviceKey == deviceKey &&
      devicePubHash == pubHash(publicKeySpkiB64);

  DateTime get readOnlyAt => expiresAt.add(const Duration(days: graceDays));

  /// [now] هو الوقت المعتمد (لا يرجع للوراء — LocalTrial.effectiveNow)
  LicenseState stateAt(DateTime now) {
    if (now.isBefore(expiresAt)) return LicenseState.active;
    if (now.isBefore(readOnlyAt)) return LicenseState.grace;
    return LicenseState.expired;
  }

  /// الأيام المتبقية حتى الانتهاء (تقريب للأعلى؛ 0 بعده)
  int daysLeft(DateTime now) {
    final left = expiresAt.difference(now);
    if (left.isNegative || left == Duration.zero) return 0;
    return (left.inMinutes / (24 * 60)).ceil();
  }

  /// يُحدَّث من الخادم إن مرّ أسبوع على الإصدار (أو اقترب الانتهاء) والنت متوفر
  bool shouldRefresh(DateTime now) =>
      now.difference(issuedAt) > const Duration(days: 7) || expiresAt.difference(now) < const Duration(days: 30);
}

enum LicenseState { active, grace, expired }
