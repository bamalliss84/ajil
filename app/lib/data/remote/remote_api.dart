import 'dart:convert';
import 'dart:typed_data';

import 'package:ajil_core/ajil_core.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config.dart';
import '../device_identity.dart';

/// نتيجة رفع حركة واحدة
class PushResult {
  final String id;
  final String status; // accepted | duplicate | rejected
  final int? serverSeq;
  final String? error;
  const PushResult(this.id, this.status, this.serverSeq, this.error);
}

class PushResponse {
  final List<PushResult> results;
  final List<int> gaps;
  const PushResponse(this.results, this.gaps);
}

/// رصيد زبون في فرع بعملة كما يحسبه الخادم
class BranchBalance {
  final String customerId;
  final String branchId;
  final String currency;
  final String balance;
  final int serverSeq;
  const BranchBalance(this.customerId, this.branchId, this.currency, this.balance, this.serverSeq);

  factory BranchBalance.fromJson(Map<String, dynamic> j) => BranchBalance(
        j['customer_id'] as String,
        j['branch_id'] as String,
        j['currency'] as String,
        '${j['balance']}',
        (j['server_seq'] as num).toInt(),
      );
}

class PullPage {
  final List<Customer> customers;
  final List<LedgerTx> transactions;
  final List<PaymentPromise> promises;
  final int maxSeq;

  /// رصيد الزبائن في كل فرع (الزبون في كل الفروع)
  final List<BranchBalance> balances;

  /// أسماء فروع البقالة {id: name} — null من خادم قديم
  final Map<String, String>? branches;

  /// إعداد البقالة: الزبائن مشتركة بين الفروع — null من خادم قديم
  final bool? sharedCustomers;

  const PullPage(this.customers, this.transactions, this.promises, this.maxSeq,
      {this.balances = const [], this.branches, this.sharedCustomers});
  bool get isEmpty => customers.isEmpty && transactions.isEmpty && promises.isEmpty && balances.isEmpty;
}

class Fingerprint {
  final String customerId;
  final String currency;
  final int count;
  final String sum;
  const Fingerprint(this.customerId, this.currency, this.count, this.sum);
}

/// واجهة الخادم — مجردة حتى يُختبر محرك المزامنة بخادم وهمي
abstract class RemoteApi {
  Future<PushResponse> pushTransactions(String deviceId, List<Map<String, dynamic>> rows);
  Future<void> saveCustomer(Customer c, {required bool isNew});
  Future<void> savePromise(PaymentPromise p, {required bool isNew});
  Future<PullPage> pull(String branchId, int since, {int limit = 500});
  Future<List<Fingerprint>> fingerprints(String branchId);

  /// سجل رسائل الأرصدة: رفع رسالة (آمن عند التكرار) وجلب ما أرسلته الأجهزة الأخرى
  Future<void> saveNotice(Map<String, dynamic> row);
  Future<List<Map<String, dynamic>>> recentNotices(String branchId, DateTime since);
}

/// إثبات ملكية رقم البقالة: التحقق العكسي عبر واتساب (الأساس، DECISIONS §7) أو رمز SMS (احتياط)
class PhoneProof {
  final String? waRequest;
  final String? waSecret;
  final String? otp;
  const PhoneProof.whatsapp(String request, String secret)
      : waRequest = request,
        waSecret = secret,
        otp = null;
  const PhoneProof.otp(String code)
      : waRequest = null,
        waSecret = null,
        otp = code;

  bool get isWhatsapp => waRequest != null;

  /// الحقول في جسم الطلب — [otpField] اسم حقل الرمز في تلك الدالة
  Map<String, dynamic> toBody({String otpField = 'code'}) =>
      isWhatsapp ? {'wa_request': waRequest, 'wa_secret': waSecret} : {otpField: otp};
}

/// طلب تحقق عبر واتساب: الرسالة الجاهزة ورقم المنصة، والسر الذي يثبت أن هذا الجوال هو الطالب
class WaRequest {
  final String id;
  final String secret;
  final String text;
  final String number;
  final String link;
  final DateTime expiresAt;
  const WaRequest(this.id, this.secret, this.text, this.number, this.link, this.expiresAt);
}

/// التنفيذ الحقيقي على Supabase
class SupabaseRemoteApi implements RemoteApi {
  SupabaseRemoteApi(this.client, this.identity);
  final SupabaseClient client;
  final DeviceIdentity identity;

  SupabaseQueryBuilder _t(String table) => client.schema('app').from(table);
  PostgrestFilterBuilder<T> _rpc<T>(String fn, [Map<String, dynamic>? params]) =>
      client.schema('app').rpc<T>(fn, params: params);

  Never _rethrow(Object e) => throw AjilError.parse(e is PostgrestException ? e.message : e);

  // ---------------- الدخول والسياق ----------------
  Future<void> signIn(String storePhone, int userNo, String password) async {
    try {
      await client.auth.signInWithPassword(email: Identity.derivedEmail(storePhone, userNo), password: password);
    } catch (e) {
      _rethrow(e);
    }
  }

  Future<Map<String, dynamic>> claims() async {
    final token = client.auth.currentSession?.accessToken;
    if (token == null) throw const AjilError('not_authenticated', 'سجّل الدخول أولاً');
    final part = token.split('.')[1];
    return jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(part))));
  }

  Future<Map<String, dynamic>> myStore() async =>
      await _t('stores').select('id, name, owner_phone, default_currency, enabled_currencies, status').single();

  Future<List<Branch>> myBranches() async {
    final rows = await _t('branches').select('id, code, name').eq('is_active', true).order('code');
    return rows.map(Branch.fromJson).toList();
  }

  Future<Map<String, dynamic>> me(String appUserId) async =>
      await _t('app_users').select('id, user_no, display_name, role, theme').eq('id', appUserId).single();

  /// ساعة الجوال قد تتأخر عن الخادم: اشتراك بدأ «الآن» على الخادم يُعدّ سارياً (لا «قادماً»)
  static DateTime _serverNowAllowance() => DateTime.now().toUtc().add(const Duration(minutes: 10));

  Future<Map<String, dynamic>?> currentSubscription(String storeId) async {
    final rows = await _t('subscriptions')
        .select('plan_code, expires_at, plans(name_ar, branches_included, users_limit, devices_limit, is_cloud)')
        .eq('store_id', storeId)
        .lte('starts_at', _serverNowAllowance().toIso8601String())
        // آخر تفعيل هو الساري (مثل app.current_subscription) — الترقية من المحلية تسري فوراً
        .order('starts_at', ascending: false)
        .order('created_at', ascending: false)
        .limit(1);
    return rows.isEmpty ? null : rows.first;
  }

  /// الاشتراك القادم (اشتُري أثناء باقة سارية فيبدأ بعد انتهائها، مثل الشراء أثناء التجربة)
  Future<Map<String, dynamic>?> upcomingSubscription(String storeId) async {
    try {
      final rows = await _t('subscriptions')
          .select('plan_code, starts_at, expires_at, plans(name_ar)')
          .eq('store_id', storeId)
          .gt('starts_at', _serverNowAllowance().toIso8601String())
          .order('starts_at')
          .limit(1);
      return rows.isEmpty ? null : rows.first;
    } catch (e) {
      _rethrow(e);
    }
  }

  /// باقتي: الاسم والحدود والمستخدم منها {limits: {branches, users, devices}, used: {...}} — بلا أسعار
  // ---------------- حذف الحساب (Google Play) ----------------
  Future<Map<String, dynamic>?> myDeletionRequest() async {
    try {
      return await _rpc<Map<String, dynamic>?>('my_deletion_request');
    } catch (e) {
      _rethrow(e);
    }
  }

  Future<void> requestAccountDeletion(String? reason) async {
    try {
      await _rpc('request_account_deletion', {'p_reason': reason});
    } catch (e) {
      _rethrow(e);
    }
  }

  Future<void> cancelAccountDeletion() async {
    try {
      await _rpc('cancel_account_deletion');
    } catch (e) {
      _rethrow(e);
    }
  }

  /// الباقات المفعّلة وحدودها (بلا أسعار — الأسعار للإدارة فقط)
  Future<List<Map<String, dynamic>>> plans() async {
    try {
      return List<Map<String, dynamic>>.from(
          await _t('plans').select('code, name_ar, branches_included, users_limit, devices_limit').eq('is_active', true));
    } catch (e) {
      _rethrow(e);
    }
  }

  Future<Map<String, dynamic>> myPlan() async {
    try {
      return await _rpc<Map<String, dynamic>>('my_plan');
    } catch (e) {
      _rethrow(e);
    }
  }

  Future<Map<String, dynamic>> registerDevice(String label) async {
    try {
      final r = await _rpc<Map<String, dynamic>>('register_device_v2', {
        'p_device_key': identity.deviceKey,
        'p_public_key': identity.publicKeySpkiB64,
        'p_label': label,
      });
      return r;
    } catch (e) {
      _rethrow(e);
    }
  }

  // ---------------- Edge Functions (بدون جلسة) ----------------
  Future<Map<String, dynamic>> _fn(String name, Map<String, dynamic> body, {bool auth = false}) async {
    final res = await http.post(
      Uri.parse('${AppConfig.supabaseUrl}/functions/v1/$name'),
      headers: {
        'content-type': 'application/json',
        'apikey': AppConfig.supabaseAnonKey,
        'authorization': 'Bearer ${auth ? client.auth.currentSession?.accessToken : AppConfig.supabaseAnonKey}',
      },
      body: jsonEncode(body),
    );
    final data = res.body.isEmpty ? <String, dynamic>{} : jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    if (res.statusCode >= 400) throw AjilError.parse(data);
    return data;
  }

  Future<String?> sendOtp(String phone, String purpose) async =>
      (await _fn('send-otp', {'phone': phone, 'purpose': purpose}))['dev_code'] as String?;

  /// التحقق العكسي عبر واتساب: يرجع الرسالة الجاهزة ورابط wa.me (DECISIONS §7)
  Future<WaRequest> waStart(String phone, String purpose) async {
    final r = await _fn('wa-verify-start', {'phone': phone, 'purpose': purpose});
    return WaRequest(r['request_id'], r['secret'], r['text'], r['wa_number'], r['wa_link'], DateTime.parse(r['expires_at']));
  }

  /// pending | verified | consumed | expired
  Future<String> waStatus(String id, String secret) async =>
      (await _fn('wa-verify-status', {'request_id': id, 'secret': secret}))['status'] as String;

  Future<void> registerStore({
    required String phone,
    required PhoneProof proof,
    required String storeName,
    required String ownerName,
    required String password,
    String currency = 'YER',
  }) async {
    final r = await _fn('register-store', {
      'phone': phone,
      ...proof.toBody(),
      'store_name': storeName,
      'owner_name': ownerName,
      'password': password,
      'device_key': identity.deviceKey,
      'currency': currency,
    });
    final refresh = (r['session'] as Map?)?['refresh_token'] as String?;
    if (refresh != null) await client.auth.setSession(refresh);
  }

  Future<void> resetOwnerPassword(String phone, PhoneProof proof, String newPassword) =>
      _fn('reset-password', {'mode': 'owner', 'phone': phone, ...proof.toBody(), 'new_password': newPassword});

  Future<void> changeMyPassword(String newPassword) async {
    await _fn('reset-password', {'mode': 'self', 'new_password': newPassword}, auth: true);
    await client.auth.refreshSession(); // تحديث must_change_password في الجلسة
  }

  Future<String> resetEmployeePassword(String userId) async =>
      (await _fn('reset-password', {'mode': 'employee', 'user_id': userId}, auth: true))['temp_password'];

  Future<({int userNo, String tempPassword})> addEmployee(String name, List<String> branchIds) async {
    final r = await _fn('add-employee', {'name': name, 'branches': branchIds}, auth: true);
    return (userNo: r['user_no'] as int, tempPassword: r['temp_password'] as String);
  }

  // ---------------- ترخيص الباقة المحلية: طلبات موقّعة بمفتاح الجهاز، بلا جلسة ----------------
  Future<Map<String, dynamic>> _signedFn(String path, String deviceId, Map<String, dynamic> payload) async {
    final body = jsonEncode(payload);
    final ts = DateTime.now().millisecondsSinceEpoch.toString();
    final nonce = DeviceIdentity.nonce();
    final sig = await identity.sign(canonicalString(
        method: 'POST', path: path, deviceId: deviceId, timestamp: ts, nonce: nonce, body: body));
    final http.Response res;
    try {
      res = await http
          .post(
            Uri.parse('${AppConfig.supabaseUrl}/functions/v1/$path'),
            headers: {
              'content-type': 'application/json',
              'apikey': AppConfig.supabaseAnonKey,
              'authorization': 'Bearer ${AppConfig.supabaseAnonKey}',
              'x-ajil-device': deviceId,
              'x-ajil-ts': ts,
              'x-ajil-nonce': nonce,
              'x-ajil-sig': sig,
            },
            body: body,
          )
          .timeout(const Duration(seconds: 25));
    } catch (e) {
      throw AjilError.parse(e);
    }
    final data = res.body.isEmpty ? <String, dynamic>{} : jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    if (res.statusCode >= 400) throw AjilError.parse(data);
    return data;
  }

  /// شراء الباقة المحلية: تسجيل البقالة بمعرّفات الجوال ← {license, phone}
  Future<Map<String, dynamic>> activateLocal({
    required Map<String, dynamic> store,
    required String phone,
    required PhoneProof proof,
    required String password,
    required String code,
    bool cloud = false,
  }) =>
      _signedFn('local-activate', store['device_id'] as String, {
        'phone': phone,
        ...proof.toBody(otpField: 'otp'),
        'password': password,
        'code': code,
        if (cloud) 'cloud': true,
        'public_key': identity.publicKeySpkiB64,
        'device_key': identity.deviceKey,
        'store': store,
      });

  /// رفع نسخة احتياطية مشفّرة (الباقة المحلية): أول مرة تسجّل البقالة ومفتاح النسخ
  Future<void> backupUpload({
    required String storeId,
    required Map<String, dynamic> register,
    required Map<String, dynamic> meta,
    required Uint8List file,
  }) =>
      _signedFn('backup-upload', storeId, {'register': register, 'meta': meta, 'data': base64Encode(file)});

  /// «استعادة بقالتي»: بعد التحقق عبر واتساب ← {token, stores: [{store_id, store_name, backup_key, backups[]}]}
  Future<Map<String, dynamic>> restoreOpen(String phone, PhoneProof proof) =>
      _fn('backup-restore', {'action': 'open', 'phone': phone, ...proof.toBody()});

  Future<Uint8List> restoreDownload(String token, String backupId) async =>
      base64Decode((await _fn('backup-restore', {'action': 'download', 'token': token, 'backup_id': backupId}))['data']);

  Future<String> restoreKey(String token, String storeId) async =>
      (await _fn('backup-restore', {'action': 'key', 'token': token, 'store_id': storeId}))['backup_key'] as String;

  /// الجوال الجديد يصير صاحب رفع النسخ
  Future<void> restoreRebind(String token, String storeId) => _fn('backup-restore', {
        'action': 'rebind',
        'token': token,
        'store_id': storeId,
        'device_key': identity.deviceKey,
        'public_key': identity.publicKeySpkiB64,
      });

  /// نقل اشتراك الباقة المحلية لهذا الجوال (بعد التحقق عبر واتساب) ← {license, transfers_left}
  /// [newPassword] بدل [password] فقط مع إذن من الدعم «بلا كلمة مرور» (نسيها)
  Future<Map<String, dynamic>> localTransfer({
    required String deviceId,
    required String token,
    required String storeId,
    String? password,
    String? newPassword,
    DateTime? lostAt,
  }) =>
      _signedFn('local-transfer', deviceId, {
        'token': token,
        'store_id': storeId,
        if (password != null) 'password': password,
        if (newPassword != null) 'new_password': newPassword,
        if (lostAt != null) 'lost_at': lostAt.toUtc().toIso8601String(),
        'public_key': identity.publicKeySpkiB64,
        'device_key': identity.deviceKey,
      });

  /// رابط الكشف للباقة المحلية: رفع صور كشوف الزبائن (إضافة مدفوعة) ← {saved}
  Future<Map<String, dynamic>> statementSnapshot(String deviceId, List<Map<String, dynamic>> items) =>
      _signedFn('statement-snapshot', deviceId, {'items': items});

  /// تحديث الترخيص أو تجديده بكود ← {license} | {revoked: true} | {cloud: true}
  Future<Map<String, dynamic>> licenseRefresh(String deviceId, {String? code}) =>
      _signedFn('license', deviceId, {if (code != null && code.trim().isNotEmpty) 'code': code.trim()});

  // ---------------- المزامنة ----------------
  @override
  Future<PushResponse> pushTransactions(String deviceId, List<Map<String, dynamic>> rows) async {
    final body = jsonEncode({'rows': rows});
    final ts = DateTime.now().millisecondsSinceEpoch.toString();
    final nonce = DeviceIdentity.nonce();
    final sig = await identity.sign(canonicalString(
        method: 'POST', path: 'sync-push', deviceId: deviceId, timestamp: ts, nonce: nonce, body: body));
    final res = await http.post(
      Uri.parse('${AppConfig.supabaseUrl}/functions/v1/sync-push'),
      headers: {
        'content-type': 'application/json',
        'apikey': AppConfig.supabaseAnonKey,
        'authorization': 'Bearer ${client.auth.currentSession?.accessToken}',
        'x-ajil-device': deviceId,
        'x-ajil-ts': ts,
        'x-ajil-nonce': nonce,
        'x-ajil-sig': sig,
      },
      body: body,
    );
    final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    if (res.statusCode >= 400) throw AjilError.parse(data);
    return PushResponse(
      (data['results'] as List)
          .map((r) => PushResult(r['id'], r['status'], r['server_seq'], r['error']))
          .toList(),
      (data['gaps'] as List).cast<num>().map((n) => n.toInt()).toList(),
    );
  }

  @override
  Future<void> saveCustomer(Customer c, {required bool isNew}) async {
    try {
      if (isNew) {
        try {
          await _t('customers').insert(c.toServer());
          return;
        } on PostgrestException catch (e) {
          if (e.code != '23505') rethrow; // أُدخل سابقاً وضاع الرد — نكمل بالتعديل
        }
      }
      final row = c.toServer()..removeWhere((k, _) => const {'id', 'store_id', 'branch_id'}.contains(k));
      await _t('customers').update(row).eq('id', c.id);
    } catch (e) {
      _rethrow(e);
    }
  }

  @override
  Future<void> savePromise(PaymentPromise p, {required bool isNew}) async {
    try {
      if (isNew) {
        try {
          await _t('promises').insert(p.toServer());
          return;
        } on PostgrestException catch (e) {
          if (e.code != '23505') rethrow;
        }
      }
      final row = p.toServer()
        ..removeWhere((k, _) => const {'id', 'store_id', 'branch_id', 'customer_id'}.contains(k));
      await _t('promises').update(row).eq('id', p.id);
    } catch (e) {
      _rethrow(e);
    }
  }

  @override
  Future<PullPage> pull(String branchId, int since, {int limit = 500}) async {
    try {
      final r = await _rpc<Map<String, dynamic>>(
          'pull_changes', {'p_branch': branchId, 'p_since': since, 'p_limit': limit});
      return PullPage(
        (r['customers'] as List).map((j) => Customer.fromJson(j)).toList(),
        (r['transactions'] as List).map((j) => LedgerTx.fromJson(j)).toList(),
        (r['promises'] as List).map((j) => PaymentPromise.fromJson(j)).toList(),
        (r['max_seq'] as num).toInt(),
        balances: ((r['balances'] as List?) ?? const []).map((j) => BranchBalance.fromJson(j)).toList(),
        branches: r['branches'] == null
            ? null
            : {for (final b in (r['branches'] as List).cast<Map<String, dynamic>>()) b['id'] as String: b['name'] as String},
        sharedCustomers: r['shared_customers'] as bool?,
      );
    } catch (e) {
      _rethrow(e);
    }
  }

  @override
  Future<void> saveNotice(Map<String, dynamic> row) async {
    try {
      await _t('balance_notices').insert(row);
    } on PostgrestException catch (e) {
      if (e.code == '23505') return; // رُفعت سابقاً وضاع الرد
      _rethrow(e);
    } catch (e) {
      _rethrow(e);
    }
  }

  @override
  Future<List<Map<String, dynamic>>> recentNotices(String branchId, DateTime since) async {
    try {
      final r = await _t('balance_notices')
          .select('id, branch_id, customer_id, batch_id, as_of, balances, sent_by, sent_at')
          .eq('branch_id', branchId)
          .gte('sent_at', since.toUtc().toIso8601String())
          .order('sent_at')
          .limit(5000);
      return List<Map<String, dynamic>>.from(r);
    } catch (e) {
      _rethrow(e);
    }
  }

  @override
  Future<List<Fingerprint>> fingerprints(String branchId) async {
    final rows = await _rpc<List<dynamic>>('customer_fingerprints', {'p_branch': branchId});
    return rows
        .map((r) => Fingerprint(r['customer_id'], r['currency'], (r['tx_count'] as num).toInt(), r['tx_sum'].toString()))
        .toList();
  }

  // ---------------- التحصيل والإعدادات ----------------
  Future<List<Map<String, dynamic>>> dueToday(String branchId) async =>
      List<Map<String, dynamic>>.from(await _rpc<List<dynamic>>('due_today', {'p_branch': branchId}));

  Future<Map<String, dynamic>> settings(String storeId) async =>
      await _t('store_settings').select().eq('store_id', storeId).single();

  Future<void> updateSettings(String storeId, Map<String, dynamic> values) async {
    try {
      await _t('store_settings').update(values).eq('store_id', storeId);
    } catch (e) {
      _rethrow(e);
    }
  }

  Future<void> updateStore(String storeId, Map<String, dynamic> values) async {
    try {
      await _t('stores').update(values).eq('id', storeId);
    } catch (e) {
      _rethrow(e);
    }
  }

  /// الترقية من «آجِل جوال»: يتأكد أن الباقة السارية سحابية ويسجّل وقت الترقية ← {plan_code, plan_name, expires_at}
  Future<Map<String, dynamic>> startCloudUpgrade() async {
    try {
      return await _rpc<Map<String, dynamic>>('start_cloud_upgrade');
    } catch (e) {
      _rethrow(e);
    }
  }

  Future<Map<String, dynamic>> redeemCode(String code) async {
    try {
      return await _rpc<Map<String, dynamic>>('redeem_code', {'p_code': code});
    } catch (e) {
      _rethrow(e);
    }
  }

  Future<List<Map<String, dynamic>>> devices() async =>
      List<Map<String, dynamic>>.from(await _t('devices').select().order('created_at'));

  // ---- الجوال المسروق أو المفقود (DECISIONS §9ب) ----
  Future<Map<String, dynamic>> reportStolen(String deviceId, DateTime lostAt) async {
    try {
      return Map<String, dynamic>.from(
          await _rpc('report_stolen', {'p_device': deviceId, 'p_lost_at': lostAt.toUtc().toIso8601String()}));
    } catch (e) {
      _rethrow(e);
    }
  }

  // ---- الإنذار المبكر (للمالك) ----
  Future<List<Map<String, dynamic>>> securityFlags({int days = 7}) async {
    try {
      return List<Map<String, dynamic>>.from(await _rpc('security_flags', {'p_days': days}));
    } catch (e) {
      _rethrow(e);
    }
  }

  Future<List<Map<String, dynamic>>> activityLog({int days = 7}) async {
    try {
      return List<Map<String, dynamic>>.from(await _rpc('activity_log', {'p_days': days}));
    } catch (e) {
      _rethrow(e);
    }
  }

  Future<Map<String, dynamic>> stolenReview(String deviceId) async {
    try {
      return Map<String, dynamic>.from(await _rpc('stolen_review', {'p_device': deviceId}));
    } catch (e) {
      _rethrow(e);
    }
  }

  /// ← {accepted, rejected, failed}
  Future<Map<String, dynamic>> quarantineDecide(List<String> ids, {required bool accept}) async {
    try {
      return Map<String, dynamic>.from(await _rpc('quarantine_decide', {'p_ids': ids, 'p_accept': accept}));
    } catch (e) {
      _rethrow(e);
    }
  }

  Future<Map<String, dynamic>> quarantineSplit(String deviceId) async {
    try {
      return Map<String, dynamic>.from(await _rpc('quarantine_split', {'p_device': deviceId}));
    } catch (e) {
      _rethrow(e);
    }
  }

  Future<int> voidAfterLoss(String deviceId) async {
    try {
      return (await _rpc<int>('void_after_loss', {'p_device': deviceId}));
    } catch (e) {
      _rethrow(e);
    }
  }

  Future<void> setDevice(String id, {bool approve = false, bool revoke = false}) async {
    try {
      await _rpc('set_device_state', {'p_device': id, 'p_approve': approve, 'p_revoke': revoke});
    } catch (e) {
      _rethrow(e);
    }
  }

  Future<List<Map<String, dynamic>>> users() async =>
      List<Map<String, dynamic>>.from(await _t('app_users').select('*, user_branches(branch_id)').order('user_no'));

  Future<void> setEmployee(String id, bool active, {List<String>? branches}) async {
    try {
      await _rpc('set_employee', {'p_user': id, 'p_active': active, 'p_branches': branches});
    } catch (e) {
      _rethrow(e);
    }
  }

  /// مظهر المستخدم الحالي فقط (classic | ocean) — الخادم يرفض غيرهما
  Future<void> setMyTheme(String theme) async {
    try {
      await _rpc('set_my_theme', {'p_theme': theme});
    } catch (e) {
      _rethrow(e);
    }
  }

  /// المالك: الزبون يظهر في كل الفروع (يرفض الإيقاف بـ shared_in_use إذا استُخدم)
  Future<bool> setSharedCustomers(bool shared) async {
    try {
      return await _rpc<bool>('set_shared_customers', {'p_shared': shared});
    } catch (e) {
      _rethrow(e);
    }
  }

  Future<Branch> addBranch(String name) async {
    try {
      return Branch.fromJson(await _rpc<Map<String, dynamic>>('add_branch', {'p_name': name}));
    } catch (e) {
      _rethrow(e);
    }
  }

  /// رابط كشف الحساب العام: يرجع الـ token الحالي أو ينشئه (regenerate يُبطل القديم)
  Future<String> statementLink(String customerId, {bool regenerate = false}) async {
    try {
      return await _rpc<String>('statement_link', {'p_customer': customerId, 'p_regenerate': regenerate});
    } catch (e) {
      _rethrow(e);
    }
  }

  /// قناة Realtime: أي حركة جديدة في الفرع ← مزامنة فورية،
  /// وتغيّر رصيد/زبون في أي فرع من البقالة (الزبون في كل الفروع)
  RealtimeChannel subscribeBranch(String branchId, void Function() onChange, {String? storeId}) {
    final ch = client.channel('branch:$branchId');
    if (storeId != null) {
      for (final table in const ['customer_balances', 'customers']) {
        ch.onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'app',
          table: table,
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'store_id', value: storeId),
          callback: (_) => onChange(),
        );
      }
    }
    for (final table in [if (storeId == null) 'customers', 'transactions', 'promises']) {
      ch.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'app',
        table: table,
        filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'branch_id', value: branchId),
        callback: (_) => onChange(),
      );
    }
    return ch..subscribe();
  }
}
