import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

import 'errors.dart';

/// غلاف النسخة الاحتياطية: يُقرأ بلا مفتاح لعرض النسخ قبل الاسترجاع (DECISIONS §5):
/// التاريخ والوقت، عدد الزبائن والحركات، إجمالي الأرصدة، اسم الجوال.
class BackupMeta {
  static const currentVersion = 1;

  final int version;
  final String storeId;
  final String storeName;
  final String storePhone;
  final String ownerName;
  final String currency;
  final DateTime createdAt;
  final String deviceLabel;
  final int customers;
  final int transactions;

  /// صافي الأرصدة لكل عملة (نص Decimal، موجب = على الزبائن)
  final Map<String, String> balances;

  /// نسخة مخطط القاعدة المحلية التي أُخذت منها
  final int schema;

  const BackupMeta({
    this.version = currentVersion,
    required this.storeId,
    required this.storeName,
    required this.storePhone,
    required this.ownerName,
    required this.currency,
    required this.createdAt,
    required this.deviceLabel,
    required this.customers,
    required this.transactions,
    required this.balances,
    required this.schema,
  });

  Map<String, dynamic> toJson() => {
        'v': version,
        'store_id': storeId,
        'store_name': storeName,
        'store_phone': storePhone,
        'owner_name': ownerName,
        'currency': currency,
        'created_at': createdAt.toUtc().toIso8601String(),
        'device': deviceLabel,
        'customers': customers,
        'transactions': transactions,
        'balances': balances,
        'schema': schema,
      };

  factory BackupMeta.fromJson(Map<String, dynamic> j) => BackupMeta(
        version: j['v'] as int,
        storeId: j['store_id'] as String,
        storeName: j['store_name'] as String,
        storePhone: j['store_phone'] as String,
        ownerName: j['owner_name'] as String,
        currency: j['currency'] as String,
        createdAt: DateTime.parse(j['created_at'] as String),
        deviceLabel: j['device'] as String,
        customers: j['customers'] as int,
        transactions: j['transactions'] as int,
        balances: (j['balances'] as Map).map((k, v) => MapEntry(k as String, v as String)),
        schema: j['schema'] as int,
      );
}

/// ملف النسخة (.ajil): «AJILBK1\n» + طول الغلاف (4 بايت) + الغلاف JSON + nonce (12) + المحتوى مشفّراً.
/// التشفير AES-256-GCM بمفتاح البقالة (يُحفظ في الخادم ولا يُعطى إلا بعد التحقق من المالك).
/// الغلاف مكشوف لكنه موثَّق (AAD): تعديل أي حرف فيه يُفسد فك النسخة.
class BackupFile {
  static final _magic = ascii.encode('AJILBK1\n');
  static const extension = 'ajil';

  static Uint8List newKey() => _random(32);

  static Uint8List _random(int n) {
    final r = Random.secure();
    return Uint8List.fromList(List<int>.generate(n, (_) => r.nextInt(256)));
  }

  static Uint8List seal(BackupMeta meta, Uint8List payload, Uint8List key, {Uint8List? nonce}) {
    if (key.length != 32) throw ArgumentError('backup key must be 32 bytes');
    final header = utf8.encode(jsonEncode(meta.toJson()));
    final aad = BytesBuilder()
      ..add(_magic)
      ..add(_u32(header.length))
      ..add(header);
    final aadBytes = aad.toBytes();
    final iv = nonce ?? _random(12);
    final cipher = _gcm(true, key, iv, aadBytes);
    return (BytesBuilder()
          ..add(aadBytes)
          ..add(iv)
          ..add(cipher.process(payload)))
        .toBytes();
  }

  /// يقرأ الغلاف بلا مفتاح
  static BackupMeta readMeta(Uint8List file) => BackupMeta.fromJson(_split(file).meta);

  /// يفك المحتوى — خطأ `backup_key_wrong` إن كان المفتاح خطأ أو عُدّل الملف
  static Uint8List open(Uint8List file, Uint8List key) {
    final p = _split(file);
    if (p.meta['v'] is! int || (p.meta['v'] as int) > BackupMeta.currentVersion) {
      throw const AjilError('backup_version', 'النسخة من إصدار أحدث — حدّث التطبيق');
    }
    try {
      return _gcm(false, key, p.nonce, p.aad).process(p.body);
    } on InvalidCipherTextException {
      throw const AjilError('backup_key_wrong', 'تعذّر فك النسخة — المفتاح لا يطابق أو الملف معدَّل');
    } on ArgumentError {
      throw const AjilError('backup_key_wrong', 'تعذّر فك النسخة — المفتاح لا يطابق أو الملف معدَّل');
    }
  }

  static ({Map<String, dynamic> meta, Uint8List aad, Uint8List nonce, Uint8List body}) _split(Uint8List f) {
    const corrupt = AjilError('backup_corrupt', 'الملف ليس نسخة آجِل أو تالف');
    if (f.length < _magic.length + 4 + 12 + 16) throw corrupt;
    for (var i = 0; i < _magic.length; i++) {
      if (f[i] != _magic[i]) throw corrupt;
    }
    final len = ByteData.sublistView(f, _magic.length, _magic.length + 4).getUint32(0);
    final start = _magic.length + 4;
    if (len <= 0 || start + len + 12 + 16 > f.length) throw corrupt;
    final Map<String, dynamic> meta;
    try {
      meta = jsonDecode(utf8.decode(f.sublist(start, start + len))) as Map<String, dynamic>;
    } catch (_) {
      throw corrupt;
    }
    final end = start + len;
    return (
      meta: meta,
      aad: Uint8List.sublistView(f, 0, end),
      nonce: Uint8List.sublistView(f, end, end + 12),
      body: Uint8List.sublistView(f, end + 12),
    );
  }

  static GCMBlockCipher _gcm(bool encrypt, Uint8List key, Uint8List iv, Uint8List aad) =>
      GCMBlockCipher(AESEngine())..init(encrypt, AEADParameters(KeyParameter(key), 128, iv, aad));

  static Uint8List _u32(int v) => (ByteData(4)..setUint32(0, v)).buffer.asUint8List();
}

/// محتوى النسخة: صفوف كل جدول كما هي (أسماء الأعمدة في SQLite). الاسترجاع يأخذ الأعمدة المشتركة
/// فقط، فتعمل نسخة قديمة على تطبيق أحدث.
class BackupPayload {
  final Map<String, List<Map<String, Object?>>> tables;
  const BackupPayload(this.tables);

  Uint8List encode() => Uint8List.fromList(utf8.encode(jsonEncode({'tables': tables})));

  factory BackupPayload.decode(Uint8List bytes) {
    final j = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    final t = (j['tables'] as Map<String, dynamic>).map((k, v) => MapEntry(
        k, (v as List).map((r) => (r as Map).map((c, x) => MapEntry(c as String, x as Object?))).toList()));
    return BackupPayload(t);
  }
}
