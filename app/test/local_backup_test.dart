// النسخ الاحتياطي والاسترجاع للباقة المحلية: قاعدة ← ملف مشفّر ← قاعدة فارغة على «جوال جديد»
import 'dart:convert';

import 'package:ajil/data/local/db.dart';
import 'package:ajil/data/repository.dart';
import 'package:ajil/services/local_backup.dart';
import 'package:ajil/state/local_store.dart';
import 'package:ajil_core/ajil_core.dart';
import 'package:decimal/decimal.dart';
import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

Decimal d(String s) => Decimal.parse(s);

void main() {
  final profile = LocalStoreProfile(
    storeId: 'st-1', branchId: 'br-1', ownerId: 'ow-1', deviceId: 'dv-1', storeName: 'بقالة النور',
    storePhone: '777123456', ownerName: 'سالم', currency: 'YER', createdAt: DateTime.utc(2026, 11, 1),
  );

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('نسخة ثم استرجاع على جوال جديد: نفس الزبائن والحركات والأرصدة', () async {
    const storage = FlutterSecureStorage();
    final db = AppDatabase(NativeDatabase.memory());
    final repo = LedgerRepository(db, profile.toSession());
    final c = await repo.addCustomer(name: 'محمد', currency: 'YER', openingBalance: d('1000'));
    final t = await repo.addTx(customerId: c.id, kind: TxKind.debt, amount: d('500.50'), currency: 'YER');
    await repo.voidTx(t, 'خطأ في المبلغ', alreadyVoided: {});
    await repo.addTx(customerId: c.id, kind: TxKind.payment, amount: d('20'), currency: 'SAR');
    await db.kvSet('trial_started_at', '2026-11-01T00:00:00.000Z');
    await db.kvSet('license', 'old-phone-license');
    await db.kvSet('cursor:main', '42');
    final seq = await db.kvGet('device_seq');

    final backup = LocalBackup(db, storage);
    final r = await backup.create(profile, deviceLabel: 'جوال سالم');
    expect(r.meta.customers, 1);
    expect(r.meta.transactions, 4); // رصيد افتتاحي + دين + إلغاؤه + سداد
    expect(r.meta.balances['YER'], '1000');
    expect(r.meta.balances['SAR'], '-20');
    expect(await backup.lastBackupAt(), isNotNull);

    // الجوال الجديد: المفتاح من الخادم بعد التحقق
    final key = await backup.key(profile.storeId);
    final decoded = LocalBackup.decode(r.file, key);
    expect(decoded.profile.storeId, 'st-1');
    expect(decoded.profile.deviceId, 'dv-1');

    final fresh = AppDatabase(NativeDatabase.memory());
    await LocalBackup.writeInto(fresh, decoded.payload);
    final repo2 = LedgerRepository(fresh, decoded.profile.toSession());
    final customers = await repo2.watchCustomers().first;
    expect(customers.single.customer.name, 'محمد');
    expect(customers.single.balanceIn('YER'), d('1000'));
    expect(customers.single.balanceIn('SAR'), d('-20'));
    final txs = await repo2.watchTxs(c.id).first;
    expect(txs.length, 4);
    expect(txs.any((x) => x.amount == d('500.50')), isTrue, reason: 'المبالغ نصوص Decimal بلا تقريب');

    expect(await fresh.kvGet('trial_started_at'), '2026-11-01T00:00:00.000Z', reason: 'التجربة لا تبدأ من جديد');
    expect(await fresh.kvGet('device_seq'), seq, reason: 'عدّاد الجهاز يستمر');
    expect(await fresh.kvGet('license'), isNull, reason: 'الترخيص مربوط بالجوال القديم');
    expect(await fresh.kvGet('cursor:main'), isNull);

    // لا استرجاع فوق دفتر موجود
    expect(() => LocalBackup.writeInto(fresh, decoded.payload),
        throwsA(isA<AjilError>().having((e) => e.code, 'code', 'restore_not_empty')));
    await db.close();
    await fresh.close();
  });

  test('مفتاح آخر لا يفك النسخة، والمفتاح ثابت للبقالة', () async {
    const storage = FlutterSecureStorage();
    final db = AppDatabase(NativeDatabase.memory());
    final backup = LocalBackup(db, storage);
    final k1 = await backup.key(profile.storeId);
    expect(await backup.key(profile.storeId), k1);
    expect(base64Decode(k1).length, 32);
    final r = await backup.create(profile, deviceLabel: 'x');
    expect(() => LocalBackup.decode(r.file, base64Encode(BackupFile.newKey())),
        throwsA(isA<AjilError>().having((e) => e.code, 'code', 'backup_key_wrong')));
    await db.close();
  });

  test('المظهر ينتقل مع النسخة، و«آخر نسخة/رفع» بعد الاسترجاع = وقت النسخة', () async {
    const storage = FlutterSecureStorage();
    final db = AppDatabase(NativeDatabase.memory());
    await db.kvSet(LocalBackup.lastBackupKey, '2026-11-20T10:41:00.000Z');
    await db.kvSet(LocalBackup.lastUploadKey, '2026-11-20T10:41:00.000Z');
    await db.kvSet(LocalBackup.ownerThemeKey, 'classic'); // قيمة قديمة يغلبها الحالي
    final backup = LocalBackup(db, storage);
    final r = await backup.create(profile, deviceLabel: 'x', extraKv: {LocalBackup.ownerThemeKey: 'ocean'});
    final decoded = LocalBackup.decode(r.file, await backup.key(profile.storeId));

    final fresh = AppDatabase(NativeDatabase.memory());
    await LocalBackup.writeInto(fresh, decoded.payload);
    expect(await fresh.kvGet(LocalBackup.ownerThemeKey), 'ocean');
    expect(await fresh.kvGet(LocalBackup.lastBackupKey), '2026-11-20T10:41:00.000Z', reason: 'الوقت القديم داخل النسخة');

    await LocalBackup.stampRestored(fresh, decoded.meta, fromServer: true);
    final at = decoded.meta.createdAt.toUtc().toIso8601String();
    expect(await fresh.kvGet(LocalBackup.lastBackupKey), at);
    expect(await fresh.kvGet(LocalBackup.lastUploadKey), at);

    // من ملف: «آخر رفع» لا يتغير (لا نعرف أن الخادم عنده هذه النسخة)
    final fromFile = AppDatabase(NativeDatabase.memory());
    await LocalBackup.writeInto(fromFile, decoded.payload);
    await LocalBackup.stampRestored(fromFile, decoded.meta, fromServer: false);
    expect(await fromFile.kvGet(LocalBackup.lastBackupKey), at);
    expect(await fromFile.kvGet(LocalBackup.lastUploadKey), '2026-11-20T10:41:00.000Z');
    await db.close();
    await fresh.close();
    await fromFile.close();
  });
}
