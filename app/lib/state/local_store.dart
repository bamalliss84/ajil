import 'dart:convert';

import 'package:ajil_core/ajil_core.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// بقالة أُنشئت على هذا الجوال بدون إنترنت (docs/DECISIONS.md §3):
/// معرّفات البقالة والفرع والمالك والجهاز تُولَّد هنا (UUID) وتبقى نفسها عند الشراء أو الترقية لاحقاً.
/// يُحفظ في الخزنة الآمنة؛ أما بيانات الدفتر والتجربة فداخل القاعدة المشفّرة.
class LocalStoreProfile {
  final String storeId;
  final String branchId;
  final String ownerId;
  final String deviceId;
  final String storeName;
  final String storePhone;
  final String ownerName;
  final String currency;
  final String? googleEmail;
  final DateTime createdAt;

  const LocalStoreProfile({
    required this.storeId,
    required this.branchId,
    required this.ownerId,
    required this.deviceId,
    required this.storeName,
    required this.storePhone,
    required this.ownerName,
    required this.currency,
    required this.createdAt,
    this.googleEmail,
  });

  static const branchCode = 'B1';
  static const branchName = 'الفرع الرئيسي';

  /// العملات المفعّلة: نفس افتراض الخادم (ريال يمني وسعودي) + عملة البقالة
  List<String> get currencies => {currency, 'YER', 'SAR'}.toList();

  WorkSession toSession() => WorkSession(
        storeId: storeId,
        storeName: storeName,
        storePhone: storePhone,
        appUserId: ownerId,
        userNo: 1,
        displayName: ownerName,
        isOwner: true,
        branch: Branch(branchId, branchCode, branchName),
        deviceId: deviceId,
        deviceLetter: 'A',
        enabledCurrencies: currencies,
        defaultCurrency: currency,
        local: true,
      );

  LocalStoreProfile withPhone(String phone) => LocalStoreProfile(
        storeId: storeId,
        branchId: branchId,
        ownerId: ownerId,
        deviceId: deviceId,
        storeName: storeName,
        storePhone: phone,
        ownerName: ownerName,
        currency: currency,
        createdAt: createdAt,
        googleEmail: googleEmail,
      );

  /// ما يُرسل للخادم عند الشراء (local-activate)
  Map<String, dynamic> toClaim() => {
        'store_id': storeId,
        'branch_id': branchId,
        'owner_id': ownerId,
        'device_id': deviceId,
        'name': storeName,
        'owner_name': ownerName,
        'currency': currency,
      };

  /// بعد نقل الاشتراك: نفس البقالة بمعرّف جهاز جديد (الترخيص مربوط بالجهاز)
  LocalStoreProfile withDevice(String id) => LocalStoreProfile(
        storeId: storeId,
        branchId: branchId,
        ownerId: ownerId,
        deviceId: id,
        storeName: storeName,
        storePhone: storePhone,
        ownerName: ownerName,
        currency: currency,
        createdAt: createdAt,
        googleEmail: googleEmail,
      );

  LocalStoreProfile withEmail(String? email) => LocalStoreProfile(
        storeId: storeId,
        branchId: branchId,
        ownerId: ownerId,
        deviceId: deviceId,
        storeName: storeName,
        storePhone: storePhone,
        ownerName: ownerName,
        currency: currency,
        createdAt: createdAt,
        googleEmail: email == null || email.trim().isEmpty ? null : email.trim(),
      );

  Map<String, dynamic> toJson() => {
        'store_id': storeId,
        'branch_id': branchId,
        'owner_id': ownerId,
        'device_id': deviceId,
        'store_name': storeName,
        'store_phone': storePhone,
        'owner_name': ownerName,
        'currency': currency,
        'google_email': googleEmail,
        'created_at': createdAt.toUtc().toIso8601String(),
      };

  factory LocalStoreProfile.fromJson(Map<String, dynamic> j) => LocalStoreProfile(
        storeId: j['store_id'],
        branchId: j['branch_id'],
        ownerId: j['owner_id'],
        deviceId: j['device_id'],
        storeName: j['store_name'],
        storePhone: j['store_phone'],
        ownerName: j['owner_name'],
        currency: j['currency'],
        googleEmail: j['google_email'],
        createdAt: DateTime.parse(j['created_at']),
      );

  static const _key = 'ajil.local_store';

  static Future<LocalStoreProfile?> read(FlutterSecureStorage s) async {
    try {
      final raw = await s.read(key: _key);
      return raw == null ? null : LocalStoreProfile.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  static Future<void> clear(FlutterSecureStorage s) => s.delete(key: _key);

  Future<void> write(FlutterSecureStorage s) => s.write(key: _key, value: jsonEncode(toJson()));

  /// بريد Google صحيح الشكل (اختياري)
  static bool validEmail(String v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v.trim());
}
