import 'dart:convert';

import 'package:ajil_core/ajil_core.dart';
import 'package:drift/drift.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:intl/intl.dart' as intl;

import '../data/local/db.dart';
import '../data/local/mappers.dart';
import '../state/local_store.dart';

/// مراحل «نسخ الآن» لشريط التقدم
enum BackupStep { prepare, server, drive, done }

/// النسخ الاحتياطي للباقة المحلية (docs/DECISIONS.md §5):
/// صفوف القاعدة المحلية + ملف البقالة ← BackupFile مشفّر AES-256-GCM بمفتاح البقالة.
/// المفتاح يولَّد على الجوال مرة واحدة ويُرسل للخادم مع أول نسخة (لا يُعطى إلا بعد التحقق من المالك).
class LocalBackup {
  LocalBackup(this.db, this.storage);
  final AppDatabase db;
  final FlutterSecureStorage storage;

  /// الجداول المنسوخة. أرصدة الفروع الأخرى لا تخص الباقة المحلية.
  static const tables = ['local_customers', 'local_txs', 'local_promises', 'local_notices', 'key_values'];

  /// قيم لا تنتقل لجوال آخر: الترخيص مربوط بمفتاح الجهاز القديم، ومؤشرات المزامنة
  static bool _portableKv(String key) =>
      !key.startsWith('cursor:') && !{'license', 'license_revoked', 'backup_key'}.contains(key);

  static const profileTable = '_profile';
  static const lastBackupKey = 'backup_last_at';
  static const lastUploadKey = 'backup_last_upload_at';

  /// مظهر المالك (اختياره محفوظ في الخزنة الآمنة لكل مستخدم، لا في القاعدة) — ينتقل مع النسخة
  static const ownerThemeKey = 'owner_theme';

  static String _keyName(String storeId) => 'ajil.backup_key.$storeId';

  /// اسم ملف النسخة: آجل-<البقالة>-<التاريخ>.ajil
  static String fileName(BackupMeta m) {
    final safe = m.storeName.replaceAll(RegExp(r'[\\/:*?"<>|\s]+'), '-');
    return 'آجل-$safe-${intl.DateFormat('yyyy-MM-dd-HHmm', 'en').format(m.createdAt.toLocal())}.${BackupFile.extension}';
  }

  /// مفتاح النسخ (base64) — في الخزنة الآمنة وفي القاعدة المشفّرة
  Future<String> key(String storeId) async {
    final k = await storage.read(key: _keyName(storeId)) ?? await db.kvGet('backup_key') ?? base64Encode(BackupFile.newKey());
    await storage.write(key: _keyName(storeId), value: k);
    await db.kvSet('backup_key', k);
    return k;
  }

  static Future<void> saveKey(FlutterSecureStorage storage, String storeId, String key) =>
      storage.write(key: _keyName(storeId), value: key);

  /// [extraKv]: قيم من خارج القاعدة تنتقل مع النسخة (مثل مظهر المالك)
  Future<({Uint8List file, BackupMeta meta})> create(
    LocalStoreProfile p, {
    required String deviceLabel,
    Map<String, String> extraKv = const {},
  }) async {
    final out = <String, List<Map<String, Object?>>>{};
    for (final t in tables) {
      final rows = await db.customSelect('SELECT * FROM $t').get();
      out[t] = [
        for (final r in rows)
          if (t != 'key_values' ||
              (_portableKv(r.data['key'] as String) && !extraKv.containsKey(r.data['key'])))
            Map<String, Object?>.from(r.data),
      ];
    }
    out['key_values']!.addAll([for (final e in extraKv.entries) {'key': e.key, 'value': e.value}]);
    out[profileTable] = [p.toJson()];

    final txs = (await db.select(db.localTxs).get()).map((r) => r.toModel()).toList();
    final balances = Ledger.balances(txs).map((c, b) => MapEntry(c, b.balance.toString()));
    final meta = BackupMeta(
      storeId: p.storeId,
      storeName: p.storeName,
      storePhone: p.storePhone,
      ownerName: p.ownerName,
      currency: p.currency,
      createdAt: DateTime.now(),
      deviceLabel: deviceLabel,
      customers: out['local_customers']!.length,
      transactions: txs.length,
      balances: balances,
      schema: db.schemaVersion,
    );
    final file = BackupFile.seal(meta, BackupPayload(out).encode(), base64Decode(await key(p.storeId)));
    await db.kvSet(lastBackupKey, DateTime.now().toUtc().toIso8601String());
    return (file: file, meta: meta);
  }

  Future<DateTime?> lastBackupAt() async => DateTime.tryParse(await db.kvGet(lastBackupKey) ?? '');
  Future<DateTime?> lastUploadAt() async => DateTime.tryParse(await db.kvGet(lastUploadKey) ?? '');
  Future<void> markUploaded() => db.kvSet(lastUploadKey, DateTime.now().toUtc().toIso8601String());

  /// بعد الاسترجاع: «آخر نسخة» = وقت هذه النسخة (تُكتب الأوقات بعد أخذ النسخة فلا تكون فيها)،
  /// و«آخر رفع» كذلك إن جاءت من خادم آجِل
  static Future<void> stampRestored(AppDatabase db, BackupMeta meta, {required bool fromServer}) async {
    final at = meta.createdAt.toUtc();
    DateTime? old(String? v) => DateTime.tryParse(v ?? '');
    final lb = old(await db.kvGet(lastBackupKey));
    if (lb == null || lb.isBefore(at)) await db.kvSet(lastBackupKey, at.toIso8601String());
    if (fromServer) {
      final lu = old(await db.kvGet(lastUploadKey));
      if (lu == null || lu.isBefore(at)) await db.kvSet(lastUploadKey, at.toIso8601String());
    }
  }

  /// يفك النسخة ويرجع ملف البقالة ومحتواها — قبل لمس أي قاعدة
  static ({LocalStoreProfile profile, BackupPayload payload, BackupMeta meta}) decode(Uint8List file, String keyB64) {
    final meta = BackupFile.readMeta(file);
    final payload = BackupPayload.decode(BackupFile.open(file, base64Decode(keyB64)));
    final prof = payload.tables[profileTable];
    if (prof == null || prof.isEmpty) throw const AjilError('backup_corrupt', 'النسخة ناقصة — لا توجد بيانات البقالة');
    final profile = LocalStoreProfile.fromJson(Map<String, dynamic>.from(prof.first));
    if (profile.storeId != meta.storeId) throw const AjilError('backup_corrupt', 'النسخة تالفة');
    return (profile: profile, payload: payload, meta: meta);
  }

  /// يكتب الصفوف في قاعدة فارغة: الأعمدة المشتركة فقط (نسخة قديمة تعمل على تطبيق أحدث)
  static Future<void> writeInto(AppDatabase db, BackupPayload payload) async {
    await db.transaction(() async {
      for (final t in tables) {
        final rows = payload.tables[t] ?? const [];
        if (rows.isEmpty) continue;
        final cols = (await db.customSelect('PRAGMA table_info($t)').get()).map((r) => r.data['name'] as String).toSet();
        final existing = (await db.customSelect('SELECT count(*) AS n FROM $t').getSingle()).data['n'] as int;
        if (existing > 0 && t != 'key_values') {
          throw const AjilError('restore_not_empty', 'توجد بيانات على هذا الجوال — لا يمكن الاسترجاع فوقها');
        }
        for (final r in rows) {
          final keys = r.keys.where(cols.contains).toList();
          if (keys.isEmpty) continue;
          await db.customStatement(
            'INSERT OR REPLACE INTO $t (${keys.join(', ')}) VALUES (${List.filled(keys.length, '?').join(', ')})',
            [for (final k in keys) r[k]],
          );
        }
      }
    });
    // تُعاد قراءة كل الجداول في الشاشات
    db.notifyUpdates({for (final t in db.allTables) TableUpdate.onTable(t)});
  }
}
