import 'dart:async';

import 'package:ajil_core/ajil_core.dart';
import 'package:drift/drift.dart';

import '../core/config.dart';
import '../data/local/mappers.dart';
import '../state/session_controller.dart';

/// رابط كشف الحساب العام للزبون: STATEMENT_BASE_URL + '#' + token
/// السحابية: الـ token يُنشأ على الخادم (أونلاين فقط) ويُحفظ محلياً بعد أول جلب،
/// فتعمل رسائل واتساب بالرابط حتى بدون نت. بدون رابط محفوظ وبدون نت ← الرسالة بلا رابط.
/// المحلية (إضافة «رابط الكشف»): الـ token يُنشأ في الجوال، ويُرفع معه صورة الكشف (طلب موقّع)،
/// وتُحدَّث الصور عند كل إرسال وبعد النسخة اليومية.
class StatementLinks {
  static const _prefix = 'statement_link:';
  static String _key(String customerId) => '$_prefix$customerId';

  static bool get configured => AppConfig.statementBaseUrl.isNotEmpty;

  static String url(String token) => '${AppConfig.statementBaseUrl}#$token';

  /// الـ token المحفوظ على الجوال (بدون اتصال)
  static Future<String?> cachedToken(SessionController s, String customerId) async =>
      s.db?.kvGet(_key(customerId));

  /// يجلب الـ token من الخادم (أو يجدده) ويحفظه محلياً
  static Future<String> fetch(SessionController s, String customerId, {bool regenerate = false}) async {
    if (s.isLocal) return _fetchLocal(s, customerId, regenerate: regenerate); // المحلية: نجرّب الاتصال مباشرة
    if (!s.online) {
      throw const AjilError('offline', 'رابط الكشف يحتاج اتصالاً بالإنترنت');
    }
    final token = await s.api.statementLink(customerId, regenerate: regenerate);
    await s.db?.kvSet(_key(customerId), token);
    return token;
  }

  /// الرابط الكامل لرسالة واتساب: المحفوظ، وإلا يُجلب إن وُجد اتصال، وإلا null
  static Future<String?> linkFor(SessionController s, String customerId) async {
    if (!configured) return null;
    final cached = await cachedToken(s, customerId);
    if (cached != null) {
      // المحلية: الرسالة تحمل الرصيد الآن، فنحدّث الصورة على الخادم (بلا انتظار)
      if (s.isLocal) unawaited(_upload(s, {customerId: cached}).catchError((_) => 0));
      return url(cached);
    }
    if (!s.online && !s.isLocal) return null;
    try {
      return url(await fetch(s, customerId).timeout(const Duration(seconds: 8)));
    } catch (_) {
      return null; // تُرسل الرسالة بدون رابط
    }
  }

  // ------------------------------------------------------------ المحلية
  static Future<String> _fetchLocal(SessionController s, String customerId, {bool regenerate = false}) async {
    if (s.license == null || s.local == null) {
      throw const AjilError('addon_required', 'رابط الكشف يحتاج تفعيل الباقة المحلية وإضافة «رابط الكشف» من الدعم');
    }
    final old = regenerate ? null : await cachedToken(s, customerId);
    final token = old ?? StatementSnapshot.newToken();
    await _upload(s, {customerId: token});
    await s.db!.kvSet(_key(customerId), token);
    return token;
  }

  /// يرفع صور كشوف الزبائن المعطاة {customerId: token}
  static Future<int> _upload(SessionController s, Map<String, String> tokens) async {
    final db = s.db!;
    final items = <Map<String, dynamic>>[];
    for (final e in tokens.entries) {
      final c = await (db.select(db.localCustomers)..where((t) => t.id.equals(e.key))).getSingleOrNull();
      if (c == null) continue;
      final txs = await (db.select(db.localTxs)
            ..where((t) => t.customerId.equals(e.key))
            ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
          .get();
      final promises = await (db.select(db.localPromises)..where((p) => p.customerId.equals(e.key))).get();
      final customer = c.toModel();
      items.add({
        'token': e.value,
        'customer_key': customer.id,
        'customer_name': customer.name,
        'branch_name': s.session?.branch.name,
        if (customer.status == CustomerStatus.archived) 'revoked': true,
        'data': StatementSnapshot.data(txs.map((t) => t.toModel()), promises: promises.map((p) => p.toModel())),
      });
    }
    if (items.isEmpty) return 0;
    final r = await s.api.statementSnapshot(s.local!.deviceId, items);
    return (r['saved'] as num?)?.toInt() ?? items.length;
  }

  /// بعد النسخة اليومية: تحديث كل الروابط المنشأة (المحلية فقط). لا شيء بلا روابط أو بلا ترخيص.
  static Future<void> refreshAll(SessionController s) async {
    if (!s.isLocal || s.license == null || s.db == null || !configured) return;
    final db = s.db!;
    final rows = await (db.select(db.keyValues)..where((t) => t.key.like('$_prefix%'))).get();
    if (rows.isEmpty) return;
    final all = {for (final r in rows) r.key.substring(_prefix.length): r.value};
    final keys = all.keys.toList();
    for (var i = 0; i < keys.length; i += 200) {
      await _upload(s, {for (final k in keys.skip(i).take(200)) k: all[k]!});
    }
  }
}
