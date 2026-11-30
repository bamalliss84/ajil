import 'dart:async';
import 'dart:convert';

import 'package:ajil_core/ajil_core.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:drift/drift.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../core/config.dart';
import '../data/device_identity.dart';
import '../data/local/db.dart';
import '../data/local/db_key.dart';
import '../data/remote/remote_api.dart';
import '../data/repository.dart';
import '../data/sync_engine.dart';
import '../security/app_lock.dart';
import '../services/statement_links.dart';
import '../services/notifications.dart';
import '../data/local/mappers.dart';
import '../services/license_verifier.dart';
import '../services/drive_backup.dart';
import '../services/local_backup.dart';
import 'local_store.dart';
import 'theme_controller.dart';

/// ما يحفظه الجوال لشاشة الدخول: رقم البقالة، رقم المستخدم، الفروع، آخر فرع
class LoginMemory {
  final String storePhone;
  final int userNo;
  final List<Branch> branches;
  final String? lastBranchId;
  const LoginMemory(this.storePhone, this.userNo, this.branches, this.lastBranchId);

  Map<String, dynamic> toJson() => {
        'phone': storePhone,
        'user_no': userNo,
        'branches': branches.map((b) => b.toJson()).toList(),
        'last': lastBranchId,
      };
  factory LoginMemory.fromJson(Map<String, dynamic> j) => LoginMemory(
        j['phone'],
        j['user_no'],
        (j['branches'] as List).map((b) => Branch.fromJson(Map<String, dynamic>.from(b))).toList(),
        j['last'],
      );
}

enum SessionStage { loggedOut, needsPin, locked, ready, pendingDeviceApproval }

/// يدير: الدخول، اختيار الفرع، تسجيل الجهاز، القاعدة المحلية، المزامنة الدورية، القفل
class SessionController extends ChangeNotifier {
  SessionController(
      {required this.supabase,
      required this.storage,
      required this.identity,
      required this.lock,
      this.notifications,
      this.theme}) {
    lock.addListener(_onLock);
    theme?.push = (t) => api.setMyTheme(t);
  }

  final SupabaseClient supabase;
  final FlutterSecureStorage storage;
  final DeviceIdentity identity;
  final AppLock lock;
  final Notifications? notifications;
  final ThemeController? theme;
  Map<String, dynamic>? settings;

  late final SupabaseRemoteApi api = SupabaseRemoteApi(supabase, identity);
  late final DbKey _dbKey = DbKey(storage);

  WorkSession? session;
  AppDatabase? db;
  LedgerRepository? repo;
  SyncEngine? sync;
  LoginMemory? memory;
  SessionStage stage = SessionStage.loggedOut;
  bool online = true;
  int pending = 0;
  DateTime? lastSync;
  AjilError? lastSyncError;
  Map<String, dynamic>? subscription;

  /// فُتح من النسخة المحفوظة لأن الخادم لم يُوصل إليه — تُحدَّث البيانات بعد أول مزامنة ناجحة
  bool openedOffline = false;

  /// البقالة المحلية (بدون إنترنت) والتجربة — null للبقالة السحابية
  LocalStoreProfile? local;
  LocalTrial? trial;
  Timer? _clockTimer;

  /// ترخيص الباقة المحلية بعد الشراء (null أثناء التجربة)، وإيقاف الجهاز من الخادم
  License? license;
  bool licenseRevoked = false;

  /// الخادم يقول إن باقة البقالة صارت سحابية (فعّلها الدعم، أو سُجّلت بكود سحابة) ولم يُرفع الدفتر بعد:
  /// «أكمل الترقية لسحابية» بكلمة مرور البقالة فقط
  bool cloudReady = false;

  /// النسخ الاحتياطي للباقة المحلية (DECISIONS §5)
  LocalBackup? backup;
  DriveBackup? drive;
  String? driveEmail;
  DateTime? lastDriveAt;

  /// البريد مسجّل لكن دخول Google ضاع (مسح البيانات، الاسترجاع): لا رفع لـ Drive حتى يُربط من جديد
  bool driveNeedsReconnect = false;
  DateTime? lastBackupAt;
  bool _backupRunning = false;

  /// بقالة على هذا الجوال فقط: لا خادم ولا مزامنة
  bool get isLocal => session?.local == true;

  Timer? _timer;
  RealtimeChannel? _channel;
  StreamSubscription? _conn;
  StreamSubscription? _syncSub;

  static const _kMemory = 'ajil.login_memory';
  static const _kSession = 'ajil.session_cache';

  void _onLock() {
    if (stage == SessionStage.ready && lock.locked) {
      stage = SessionStage.locked;
      notifyListeners();
    } else if (stage == SessionStage.locked && !lock.locked) {
      stage = SessionStage.ready;
      notifyListeners();
    }
  }

  /// عند فتح التطبيق: إن كانت هناك جلسة محفوظة نذهب لشاشة القفل مباشرة
  Future<void> restore() async {
    // البقالة المحلية أولاً: تفتح دائماً بدون نت ولا حساب
    final lp = kIsWeb ? null : await LocalStoreProfile.read(storage);
    if (lp != null) {
      try {
        await _openLocal(lp);
        stage = await lock.hasPin() ? SessionStage.locked : SessionStage.needsPin;
      } catch (_) {
        stage = SessionStage.loggedOut;
      }
      notifyListeners();
      return;
    }
    final raw = await storage.read(key: _kMemory);
    if (raw != null) memory = LoginMemory.fromJson(jsonDecode(raw));
    if (supabase.auth.currentSession != null && memory?.lastBranchId != null) {
      try {
        // الجوال يعمل بدون نت: إن لم يُوصل للخادم نفتح من آخر جلسة محفوظة
        await _openSession(memory!.lastBranchId!, allowCache: !kIsWeb);
        lock.attach(session!.appUserId);
        stage = await lock.hasPin() ? SessionStage.locked : SessionStage.needsPin;
      } catch (_) {
        stage = SessionStage.loggedOut;
      }
    }
    notifyListeners();
  }

  /// إنشاء بقالة على الجوال بدون إنترنت: تجربة 30 يوماً، ثم رمز PIN
  Future<void> createLocalStore({
    required String storeName,
    required String storePhone,
    required String ownerName,
    required String currency,
    String? googleEmail,
  }) async {
    if (kIsWeb) throw const AjilError('local_web', 'صفحة الويب تحتاج حساباً سحابياً');
    if (await LocalStoreProfile.read(storage) != null) {
      throw const AjilError('local_exists', 'توجد بقالة على هذا الجوال');
    }
    if (storeName.trim().isEmpty || ownerName.trim().isEmpty) {
      throw const AjilError('x', 'اكتب اسم البقالة واسمك');
    }
    final email = googleEmail?.trim() ?? '';
    if (email.isNotEmpty && !LocalStoreProfile.validEmail(email)) {
      throw const AjilError('x', 'بريد Google غير صحيح — اتركه فارغاً إن شئت');
    }
    const uuid = Uuid();
    final p = LocalStoreProfile(
      storeId: uuid.v4(),
      branchId: uuid.v4(),
      ownerId: uuid.v4(),
      deviceId: uuid.v4(),
      storeName: storeName.trim(),
      storePhone: Identity.normalizePhone(storePhone, countryCode: AppConfig.countryCode),
      ownerName: ownerName.trim(),
      currency: currency,
      createdAt: DateTime.now(),
      googleEmail: email.isEmpty ? null : email,
    );
    await p.write(storage);
    await _openLocal(p);
    stage = SessionStage.needsPin;
    notifyListeners();
  }

  Future<void> _openLocal(LocalStoreProfile p) async {
    local = p;
    session = p.toSession();
    openedOffline = false;
    online = false; // لا اتصال بالخادم إطلاقاً في البقالة المحلية
    await theme?.attach(p.ownerId);
    await db?.close();
    db = AppDatabase.forStore(p.storeId, key: _dbKey.obtain);
    repo = LedgerRepository(db!, session!);
    settings = await _readLocalSettings();
    // التجربة في القاعدة المشفّرة؛ تبدأ من وقت الإنشاء
    trial = LocalTrial.fromKv(await db!.kvGet('trial_started_at'), await db!.kvGet('clock_last_seen')) ??
        LocalTrial(p.createdAt, p.createdAt);
    await _loadLicense(p);
    backup = LocalBackup(db!, storage);
    lastBackupAt = await backup!.lastBackupAt();
    drive = DriveBackup(db!);
    driveEmail = await drive!.connectedEmail();
    lastDriveAt = await drive!.lastUploadAt();
    driveNeedsReconnect = false;
    unawaited(_checkDrive());
    await _touchClock();
    // نسخة يومية على الخادم عند توفر النت (بصمت، بعد فتح التطبيق بقليل)
    Future.delayed(const Duration(seconds: 15), () => autoBackup());
    // التحقق من الخادم عند توفر النت (بصمت): التجديد، أو إيقاف الجهاز بعد النقل
    if (license != null && license!.shouldRefresh(_now)) unawaited(refreshLicense(quiet: true));
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(minutes: 5), (_) => _touchClock());
    lock.attach(p.ownerId);
  }

  // ---------------- إعدادات التنبيهات والتحصيل ----------------
  /// البقالة المحلية لا خادم لها: الإعدادات في القاعدة المشفّرة بنفس افتراضيات `app.store_settings`
  static const _kLocalSettings = 'local_settings';
  static const localSettingsDefaults = <String, dynamic>{
    'monthly_claim_enabled': true,
    'monthly_claim_day': 1,
    'monthly_claim_time': '09:00:00',
    'monthly_claim_min': '1000',
    'overdue_days': 30,
    'employee_void_hours': 24,
    'reminder_template':
        'السلام عليكم {الاسم}، نذكّرك بأن رصيدك لدى {البقالة} هو {المبلغ}. كشف حسابك: {الرابط}. شكراً لتعاملك معنا.',
    'employees_can_send_notices': false,
    'balance_notice_as_of': 'today',
  };

  Future<Map<String, dynamic>> _readLocalSettings() async {
    final raw = await db!.kvGet(_kLocalSettings);
    Map<String, dynamic> saved = const {};
    if (raw != null) {
      try {
        saved = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      } catch (_) {}
    }
    return {...localSettingsDefaults, ...saved};
  }

  /// إعدادات البقالة: من الخادم للسحابية، ومن الجوال للمحلية
  Future<Map<String, dynamic>> loadSettings() async {
    if (!isLocal) settings = Map.of(await api.settings(session!.storeId));
    return Map.of(settings ?? localSettingsDefaults);
  }

  Future<void> saveSettings(Map<String, dynamic> values) async {
    final merged = {...?settings, ...values};
    if (isLocal) {
      await db!.kvSet(_kLocalSettings, jsonEncode(merged));
    } else {
      await api.updateSettings(session!.storeId, values);
    }
    settings = merged;
    unawaited(_reschedule());
    notifyListeners();
  }

  /// يحفظ أحدث وقت شوهد (إرجاع تاريخ الجوال لا يمدد التجربة) ويحدّث حالة الاشتراك
  Future<void> _touchClock() async {
    final t = trial;
    final d = db;
    if (t == null || d == null) return;
    final now = DateTime.now();
    final wasExpired = subscriptionExpired;
    trial = t.seen(now);
    for (final e in trial!.toKv().entries) {
      await d.kvSet(e.key, e.value);
    }
    final l = license;
    subscription = l != null
        ? {
            'plan_code': l.plan,
            'expires_at': l.expiresAt.toUtc().toIso8601String(),
            'plans': {'name_ar': 'آجِل جوال'}
          }
        : {
            'plan_code': 'trial',
            'expires_at': trial!.expiresAt.toUtc().toIso8601String(),
            'plans': {'name_ar': 'تجربة مجانية'},
          };
    if (wasExpired != subscriptionExpired) notifyListeners();
  }

  /// الوقت المعتمد في البقالة المحلية: لا يرجع للوراء (إرجاع التاريخ لا يمدد التجربة ولا الترخيص)
  DateTime get _now => trial?.effectiveNow(DateTime.now()) ?? DateTime.now();

  /// الترخيص المحفوظ في القاعدة المشفّرة: يُقبل فقط إن صح توقيعه وكان لهذه البقالة وهذا الجهاز ومفتاحه
  Future<void> _loadLicense(LocalStoreProfile p) async {
    final token = await db!.kvGet('license');
    licenseRevoked = await db!.kvGet('license_revoked') == '1';
    cloudReady = await db!.kvGet(_kCloudReady) == '1';
    final l = token == null ? null : await LicenseVerifier.verify(token);
    license = l != null && _boundHere(l, p) ? l : null;
  }

  bool _boundHere(License l, LocalStoreProfile p) => l.boundTo(
        storeId: p.storeId,
        deviceId: p.deviceId,
        deviceKey: identity.deviceKey,
        publicKeySpkiB64: identity.publicKeySpkiB64,
      );

  Future<void> _acceptLicense(String token) async {
    final p = local!;
    final l = await LicenseVerifier.verify(token);
    if (l == null || !_boundHere(l, p)) {
      throw const AjilError('license_invalid', 'الترخيص غير صالح لهذا الجوال — تواصل مع الدعم');
    }
    await db!.kvSet('license', token);
    await db!.kvSet('license_revoked', '0');
    license = l;
    licenseRevoked = false;
    // وقت الخادم موثوق: الساعة المعتمدة لا تقل عنه
    trial = trial?.seen(l.issuedAt);
    await _touchClock();
    notifyListeners();
  }

  /// شراء الباقة المحلية (يحتاج إنترنت مرة واحدة): البقالة تُسجَّل على الخادم بنفس معرّفاتها،
  /// وكلمة المرور = كلمة مرور البقالة (شرط النقل لاحقاً). الدفتر يبقى على الجوال.
  Future<void> activateLocal({
    required String phone,
    required PhoneProof proof,
    required String password,
    required String code,
  }) async {
    final p = local;
    if (p == null) throw const AjilError('x', 'لا توجد بقالة على هذا الجوال');
    if (license != null) throw const AjilError('x', 'البقالة مفعّلة — للتجديد استخدم «تجديد بكود»');
    final r = await api.activateLocal(
      store: p.toClaim(),
      phone: Identity.normalizePhone(phone, countryCode: AppConfig.countryCode),
      proof: proof,
      password: password,
      code: code.trim(),
    );
    final ph = r['phone'] as String?;
    if (ph != null && ph != p.storePhone) {
      local = p.withPhone(ph);
      await local!.write(storage);
      session = local!.toSession();
    }
    await _acceptLicense(r['license'] as String);
  }

  /// تحديث الترخيص من الخادم، أو تجديده بكود جديد من الوكيل
  Future<void> refreshLicense({String? code, bool quiet = false}) async {
    final p = local;
    if (p == null || license == null) return;
    try {
      final r = await api.licenseRefresh(p.deviceId, code: code);
      if (r['revoked'] == true) {
        // الجهاز أُوقف (نُقل الاشتراك لجوال آخر، أو البقالة موقوفة): قراءة فقط، بلا حذف
        await db!.kvSet('license_revoked', '1');
        licenseRevoked = true;
        notifyListeners();
        if (code != null) throw const AjilError('device_revoked', 'هذا الجوال موقوف — البيانات للقراءة فقط');
      } else if (r['license'] is String) {
        await _acceptLicense(r['license'] as String);
      } else if (r['cloud'] == true) {
        await _markCloudReady();
        if (code != null) {
          throw const AjilError('cloud_ready', 'بقالتك صارت على باقة سحابية — أكمل الترقية من «الترقية لسحابية»');
        }
      }
    } catch (e) {
      if (!quiet) rethrow;
    }
  }

  // ---------------- الترقية لسحابية ----------------
  static const _kCloudReady = 'cloud_ready';

  Future<void> _markCloudReady() async {
    await db?.kvSet(_kCloudReady, '1');
    if (!cloudReady) {
      cloudReady = true;
      notifyListeners();
    }
  }

  /// الترقية من «آجِل جوال» (أو من بقالة سُجّلت سحابية من التجربة): الدخول بكلمة مرور البقالة،
  /// ثم كود السحابة إن وُجد (وإلا فالدعم فعّلها)، ثم يُرفع الدفتر كله بالمزامنة العادية.
  /// لا يُمسح شيء من الجوال: نفس القاعدة المشفّرة ونفس المعرّفات، ورمز PIN كما هو.
  Future<Map<String, dynamic>> upgradeToCloud({required String password, String? code}) async {
    final p = local;
    if (p == null) throw const AjilError('x', 'لا توجد بقالة محلية على هذا الجوال');
    if (license == null && !cloudReady) {
      throw const AjilError('x', 'بقالتك في التجربة — الترقية تحتاج التحقق من الرقم وكود باقة سحابية');
    }
    await _signInOwner(p, password);
    try {
      final c = code?.trim() ?? '';
      if (c.isNotEmpty) {
        final sub = await api.redeemCode(c);
        if (sub['plan_code'] == 'local') {
          // كود «آجِل جوال»: صار تجديداً للمحلية — نحدّث الترخيص ونوضّح
          await supabase.auth.signOut();
          await refreshLicense(quiet: true);
          throw const AjilError('code_not_cloud', 'هذا الكود للباقة المحلية — جُدّد به اشتراكك في «آجِل جوال». للترقية اطلب كود باقة سحابية');
        }
      }
      final up = await api.startCloudUpgrade();
      await _markCloudReady();
      await _convertToCloud(p);
      return up;
    } catch (e) {
      if (isLocal) await supabase.auth.signOut().catchError((_) {}); // لا جلسة معلّقة إن لم تكتمل
      rethrow;
    }
  }

  /// من التجربة مباشرة لسحابية: التسجيل بكود سحابة (رقم موثّق + كلمة مرور جديدة) ثم نفس الترقية
  Future<Map<String, dynamic>> activateCloudFromTrial({
    required String phone,
    required PhoneProof proof,
    required String password,
    required String code,
  }) async {
    final p = local;
    if (p == null) throw const AjilError('x', 'لا توجد بقالة على هذا الجوال');
    if (license != null || cloudReady) return upgradeToCloud(password: password);
    final r = await api.activateLocal(
      store: p.toClaim(),
      phone: Identity.normalizePhone(phone, countryCode: AppConfig.countryCode),
      proof: proof,
      password: password,
      code: code.trim(),
      cloud: true,
    );
    final ph = r['phone'] as String?;
    if (ph != null && ph != p.storePhone) {
      local = p.withPhone(ph);
      await local!.write(storage);
      session = local!.toSession();
    }
    // سُجّلت على الخادم: إن انقطع النت الآن تكفي كلمة المرور لاحقاً (لا تسجيل ثانٍ)
    await _markCloudReady();
    return upgradeToCloud(password: password);
  }

  Future<void> _signInOwner(LocalStoreProfile p, String password) async {
    try {
      await api.signIn(p.storePhone, 1, password);
    } catch (e) {
      final err = AjilError.parse(e);
      if (err.code == 'login_failed') {
        throw const AjilError('login_failed', 'كلمة مرور البقالة غير صحيحة');
      }
      rethrow;
    }
  }

  /// يحوّل هذا الجوال من البقالة المحلية إلى الجلسة السحابية (بعد الدخول وتأكيد الخادم)
  Future<void> _convertToCloud(LocalStoreProfile p) async {
    final d = db!;
    // ما اختاره المالك على الجوال ينتقل للخادم (بصمت إن تعذّر)
    try {
      if (theme != null) await api.setMyTheme(theme!.theme.id);
    } catch (_) {}
    try {
      await api.updateSettings(p.storeId, await _readLocalSettings());
    } catch (_) {}
    // الدفتر: كل ما لم يُرفع قط يصير «بانتظار المزامنة» باسم هذا الجهاز بتسلسل جديد 1..N
    await d.transaction(() async {
      final rows = await (d.select(d.localTxs)..where((t) => t.serverSeq.isNull())).get();
      final order = CloudUpgrade.uploadOrder(rows.map((r) => r.toModel()));
      for (var i = 0; i < order.length; i++) {
        await (d.update(d.localTxs)..where((t) => t.id.equals(order[i]))).write(LocalTxsCompanion(
            deviceId: Value(p.deviceId),
            deviceSeq: Value(i + 1),
            sync: const Value('pending'),
            syncError: const Value(null)));
      }
      await d.kvSet('device_seq:${p.deviceId}', '${order.length}');
      await (d.update(d.localCustomers)..where((c) => c.serverSeq.isNull()))
          .write(const LocalCustomersCompanion(dirty: Value(true)));
      await (d.update(d.localPromises)..where((x) => x.serverSeq.isNull()))
          .write(const LocalPromisesCompanion(dirty: Value(true)));
    });
    final branches = await api.myBranches();
    if (branches.isEmpty) throw const AjilError('no_branch', 'لا يوجد فرع للبقالة على الخادم — تواصل مع الدعم');
    final branch = branches.firstWhere((b) => b.id == p.branchId, orElse: () => branches.first);
    memory = LoginMemory(p.storePhone, 1, branches, branch.id);
    await storage.write(key: _kMemory, value: jsonEncode(memory!.toJson()));

    // نقطة اللاعودة: بلا ملف البقالة المحلية يفتح التطبيق الجلسة السحابية (القاعدة نفسها)
    await LocalStoreProfile.clear(storage);
    await d.kvSet(_kCloudReady, '0');
    _clockTimer?.cancel();
    local = null;
    trial = null;
    license = null;
    licenseRevoked = false;
    cloudReady = false;
    backup = null;
    drive = null;
    driveEmail = null;
    lastDriveAt = null;
    lastBackupAt = null;
    driveNeedsReconnect = false;
    online = true;
    await _openSession(branch.id);
    lock.attach(session!.appUserId);
    lock.unlockAfterPassword();
    stage = session!.deviceId.isEmpty ? SessionStage.pendingDeviceApproval : SessionStage.ready;
    notifyListeners();
  }

  String get _deviceLabel => 'جوال ${local?.ownerName ?? ''}'.trim();

  /// نسخة الآن: تُنشأ دائماً، وتُرفع لخادم آجِل ولـ Google Drive (إن رُبط) عند توفر النت.
  /// [file] للمشاركة («أرسل لنفسك»). [onProgress]: المرحلة، ونسبة الرفع إلى Drive (0..1) إن عُرفت.
  Future<({Uint8List file, BackupMeta meta, bool uploaded, Object? error, bool driveUploaded, Object? driveError})>
      backupNow(
          {bool upload = true,
          bool toDrive = true,
          void Function(BackupStep step, double? fraction)? onProgress}) async {
    final p = local;
    final b = backup;
    if (p == null || b == null) throw const AjilError('x', 'لا توجد بقالة على هذا الجوال');
    onProgress?.call(BackupStep.prepare, null);
    final r = await b.create(p, deviceLabel: _deviceLabel, extraKv: {
      if (theme != null) LocalBackup.ownerThemeKey: theme!.theme.id,
    });
    lastBackupAt = DateTime.now();
    var uploaded = false;
    Object? error;
    if (upload) {
      onProgress?.call(BackupStep.server, null);
      try {
        await api.backupUpload(
          storeId: p.storeId,
          register: {
            'phone': p.storePhone,
            'store_name': p.storeName,
            'device_key': identity.deviceKey,
            'public_key': identity.publicKeySpkiB64,
            'key': await b.key(p.storeId),
          },
          meta: r.meta.toJson(),
          file: r.file,
        );
        await b.markUploaded();
        uploaded = true;
        unawaited(StatementLinks.refreshAll(this).catchError((_) {})); // روابط الكشف (إضافة المحلية)
      } catch (e) {
        error = e;
      }
    }
    var driveUploaded = false;
    Object? driveError;
    if (toDrive && drive != null && driveEmail != null && !driveNeedsReconnect) {
      onProgress?.call(BackupStep.drive, 0);
      try {
        await drive!
            .upload(LocalBackup.fileName(r.meta), r.file, onProgress: (f) => onProgress?.call(BackupStep.drive, f));
        lastDriveAt = DateTime.now();
        driveUploaded = true;
      } catch (e) {
        driveError = e;
        if (AjilError.parse(e).code == 'drive_signed_out') driveNeedsReconnect = true;
      }
    }
    onProgress?.call(BackupStep.done, 1);
    notifyListeners();
    return (
      file: r.file,
      meta: r.meta,
      uploaded: uploaded,
      error: error,
      driveUploaded: driveUploaded,
      driveError: driveError,
    );
  }

  /// ربط Google Drive: يختار المالك حسابه. البريد المسجل في التطبيق يصير بريد الحساب المختار.
  Future<String> connectDrive() async {
    final d = drive;
    if (d == null) throw const AjilError('x', 'لا توجد بقالة على هذا الجوال');
    final email = await d.connect();
    driveEmail = email;
    driveNeedsReconnect = false;
    if (local?.googleEmail?.toLowerCase() != email.toLowerCase()) await setGoogleEmail(email);
    notifyListeners();
    return email;
  }

  Future<void> disconnectDrive() async {
    await drive?.disconnect();
    driveEmail = null;
    driveNeedsReconnect = false;
    notifyListeners();
  }

  Future<void> _checkDrive() async {
    final d = drive;
    if (d == null || driveEmail == null) return;
    final ok = await d.stillSignedIn();
    if (ok == false && drive == d && !driveNeedsReconnect) {
      driveNeedsReconnect = true;
      notifyListeners();
    }
  }

  /// نسخة يومية تلقائية على الخادم (لا شيء إن لم يتوفر النت)
  Future<void> autoBackup() async {
    final b = backup;
    if (!isLocal || b == null || _backupRunning) return;
    bool due(DateTime? last) => last == null || DateTime.now().difference(last) >= const Duration(hours: 20);
    final toServer = due(await b.lastUploadAt());
    final toDrive = driveEmail != null && !driveNeedsReconnect && due(lastDriveAt);
    if (!toServer && !toDrive) return;
    _backupRunning = true;
    try {
      await backupNow(upload: toServer, toDrive: toDrive);
    } catch (_) {
      // لا اتصال أو خطأ مؤقت: نحاول لاحقاً
    } finally {
      _backupRunning = false;
    }
  }

  /// الدفتر غير محمي: لا نسخة، أو آخر نسخة أقدم من 7 أيام
  bool get backupStale => lastBackupAt == null || DateTime.now().difference(lastBackupAt!) > const Duration(days: 7);

  /// «استعادة بقالتي» على هذا الجوال من نسخة (من الخادم أو من ملف) بعد التحقق عبر واتساب.
  /// البقالة تعود بنفس معرّفاتها؛ الترخيص لا ينتقل (مربوط بالجوال القديم — النقل خطوة منفصلة).
  ///
  /// بقالة مشتركة ([password] مطلوب): يُنقل الاشتراك لهذا الجوال أولاً (DECISIONS §6) — الخادم يوقف القديم
  /// ويصدر ترخيصاً لهذا الجهاز بمعرّف جديد لبقية المدة نفسها.
  Future<void> restoreLocal({
    required String token,
    required Uint8List file,
    required String key,
    String? password,
    String? newPassword,
    DateTime? lostAt,
    bool fromServer = false,
  }) async {
    if (kIsWeb) throw const AjilError('local_web', 'الاسترجاع على الجوال فقط');
    if (await LocalStoreProfile.read(storage) != null) {
      throw const AjilError('local_exists', 'توجد بقالة على هذا الجوال');
    }
    final d = LocalBackup.decode(file, key);
    var p = d.profile;
    String? license;
    if (password != null || newPassword != null) {
      // معرّف الجهاز الجديد يُحفظ قبل الطلب: إعادة المحاولة بعد انقطاع لا تُحسب نقلة ثانية
      final pendingKey = 'ajil.transfer_device.${p.storeId}';
      final deviceId = await storage.read(key: pendingKey) ?? const Uuid().v4();
      await storage.write(key: pendingKey, value: deviceId);
      final r = await api.localTransfer(
          deviceId: deviceId,
          token: token,
          storeId: p.storeId,
          password: password,
          newPassword: newPassword,
          lostAt: lostAt);
      license = r['license'] as String;
      p = p.withDevice(deviceId);
    } else {
      // تجربة (بلا اشتراك): هذا الجوال يصير صاحب رفع النسخ — قبل الكتابة، فإن فشل لا يتغير شيء
      await api.restoreRebind(token, p.storeId);
    }
    await db?.close();
    db = null;
    final target = AppDatabase.forStore(p.storeId, key: _dbKey.obtain);
    try {
      await LocalBackup.writeInto(target, d.payload);
      await LocalBackup.stampRestored(target, d.meta, fromServer: fromServer);
      await theme?.restore(p.ownerId, await target.kvGet(LocalBackup.ownerThemeKey));
    } finally {
      await target.close();
    }
    await LocalBackup.saveKey(storage, p.storeId, key);
    await p.write(storage);
    await _openLocal(p);
    if (license != null) {
      await _acceptLicense(license);
      await storage.delete(key: 'ajil.transfer_device.${p.storeId}');
    }
    stage = SessionStage.needsPin;
    notifyListeners();
  }

  /// بريد Google للنسخ الاحتياطي (اختياري؛ الربط الفعلي بـ Drive عند أول اتصال)
  Future<void> setGoogleEmail(String? email) async {
    final p = local;
    if (p == null) return;
    final v = email?.trim() ?? '';
    if (v.isNotEmpty && !LocalStoreProfile.validEmail(v)) {
      throw const AjilError('x', 'بريد Google غير صحيح');
    }
    local = p.withEmail(v);
    await local!.write(storage);
    notifyListeners();
  }

  /// الفروع المسموحة لرقم البقالة + المستخدم المحفوظين (لشاشة الدخول)
  List<Branch> rememberedBranches(String phone, int userNo) =>
      (memory != null && memory!.storePhone == phone && memory!.userNo == userNo) ? memory!.branches : const [];

  Future<void> login(
      {required String storePhone, required int userNo, required String password, String? branchId}) async {
    final phone = Identity.normalizePhone(storePhone, countryCode: AppConfig.countryCode);
    await api.signIn(phone, userNo, password);
    final branches = await api.myBranches();
    if (branches.isEmpty) throw const AjilError('no_branch', 'لا يوجد فرع مسموح لك — راجع المالك');
    final chosen = branches.firstWhere((b) => b.id == branchId, orElse: () => branches.first);
    memory = LoginMemory(phone, userNo, branches, chosen.id);
    await storage.write(key: _kMemory, value: jsonEncode(memory!.toJson()));
    await _openSession(chosen.id);
    lock.attach(session!.appUserId);
    lock.unlockAfterPassword();
    stage = await lock.hasPin() ? SessionStage.ready : SessionStage.needsPin;
    if (stage == SessionStage.ready && session!.deviceId.isEmpty) stage = SessionStage.pendingDeviceApproval;
    notifyListeners();
  }

  Future<void> _openSession(String branchId, {bool allowCache = false}) async {
    ({WorkSession session, Map<String, dynamic>? subscription, Map<String, dynamic>? settings}) o;
    try {
      final f = _fetchSession(branchId);
      o = await (allowCache ? f.timeout(AppConfig.openTimeout) : f);
      openedOffline = false;
      if (!kIsWeb) await _writeCachedSession(o);
    } catch (e) {
      if (!allowCache || !AjilError.isConnectivity(e)) rethrow;
      final cached = await _readCachedSession(branchId);
      if (cached == null) rethrow;
      o = cached;
      openedOffline = true;
      online = false;
    }
    session = o.session;
    subscription = o.subscription;
    settings = o.settings;
    await theme?.attach(o.session.appUserId);
    await db?.close();
    db = AppDatabase.forStore(o.session.storeId, key: _dbKey.obtain);
    repo = LedgerRepository(db!, o.session);
    await _startSync();
  }

  /// يجلب بيانات الجلسة من الخادم بلا أي أثر محلي (حتى لا يتداخل طلب انتهت مهلته مع الفتح من النسخة المحفوظة)
  Future<({WorkSession session, Map<String, dynamic>? subscription, Map<String, dynamic>? settings})> _fetchSession(
      String branchId) async {
    final claims = await api.claims();
    final storeId = claims['store_id'] as String?;
    final userId = claims['app_user_id'] as String?;
    if (storeId == null || userId == null) {
      throw const AjilError('no_store', 'هذا الحساب غير مرتبط ببقالة');
    }
    final store = await api.myStore();
    final me = await api.me(userId);
    await theme?.adoptServer(userId, me['theme'] as String?);
    final branches = await api.myBranches();
    final branch = branches.firstWhere((b) => b.id == branchId, orElse: () => branches.first);
    final device = await api.registerDevice(kIsWeb ? 'متصفح' : 'جوال ${me['display_name']}');
    final sub = await api.currentSubscription(storeId);
    Map<String, dynamic>? st;
    try {
      st = await api.settings(storeId);
    } catch (_) {}

    return (
      session: WorkSession(
        storeId: storeId,
        storeName: store['name'],
        storePhone: store['owner_phone'],
        appUserId: userId,
        userNo: me['user_no'],
        displayName: me['display_name'],
        isOwner: me['role'] == 'owner',
        branch: branch,
        deviceId: device['approved'] == true ? device['id'] : '',
        deviceLetter: device['device_letter'] ?? 'A',
        enabledCurrencies: List<String>.from(store['enabled_currencies'] ?? const ['YER']),
        defaultCurrency: store['default_currency'] ?? 'YER',
      ),
      subscription: sub,
      settings: st,
    );
  }

  Future<void> _writeCachedSession(
          ({WorkSession session, Map<String, dynamic>? subscription, Map<String, dynamic>? settings}) o) =>
      storage.write(
        key: _kSession,
        value: jsonEncode({'session': o.session.toJson(), 'subscription': o.subscription, 'settings': o.settings}),
      );

  /// آخر جلسة ناجحة لنفس المستخدم والفرع (تُمسح عند الخروج)
  Future<({WorkSession session, Map<String, dynamic>? subscription, Map<String, dynamic>? settings})?>
      _readCachedSession(String branchId) async {
    try {
      final raw = await storage.read(key: _kSession);
      if (raw == null) return null;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final w = WorkSession.fromJson(Map<String, dynamic>.from(j['session']));
      final claims = await api.claims();
      if (w.branch.id != branchId || w.appUserId != claims['app_user_id'] || w.deviceId.isEmpty) return null;
      Map<String, dynamic>? m(Object? v) => v == null ? null : Map<String, dynamic>.from(v as Map);
      return (session: w, subscription: m(j['subscription']), settings: m(j['settings']));
    } catch (_) {
      return null;
    }
  }

  /// بعد فتح بدون نت: أول مزامنة ناجحة تعني عودة الاتصال، فنحدّث الاشتراك والإعدادات
  Future<void> _refreshAfterOffline() async {
    final w = session;
    if (w == null) return;
    try {
      final o = await _fetchSession(w.branch.id);
      if (session?.appUserId != w.appUserId) return;
      subscription = o.subscription;
      settings = o.settings;
      openedOffline = false;
      await _writeCachedSession(o);
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _startSync() async {
    _timer?.cancel();
    await _syncSub?.cancel();
    await _conn?.cancel();
    if (_channel != null) await supabase.removeChannel(_channel!);
    if (session == null || session!.deviceId.isEmpty) return;

    sync = SyncEngine(
        db: db!, api: api, branchId: session!.branch.id, deviceId: session!.deviceId, storeId: session!.storeId);
    _syncSub = sync!.reports.listen((r) async {
      lastSyncError = r.error;
      // الجهاز أُلغي من المالك: نمسح البيانات المحلية ونخرج
      if (r.error?.code == 'device_invalid') {
        await logout(wipeLocal: true);
        return;
      }
      if (r.ok) {
        lastSync = DateTime.now();
        unawaited(_reschedule());
        if (openedOffline) unawaited(_refreshAfterOffline());
        unawaited(theme?.flush());
      }
      online = r.error?.code != 'offline';
      pending = await sync!.pendingCount();
      notifyListeners();
    });
    _timer = Timer.periodic(AppConfig.syncInterval, (_) => sync!.syncNow());
    _conn = Connectivity().onConnectivityChanged.listen((r) {
      final up = !r.contains(ConnectivityResult.none);
      if (up && !online) sync!.syncNow();
      online = up;
      notifyListeners();
    });
    _channel = api.subscribeBranch(session!.branch.id, () => sync!.syncNow(), storeId: session!.storeId);
    unawaited(sync!.syncNow(verify: true));
  }

  /// إعادة جدولة التنبيهات من البيانات المحلية
  Future<void> _reschedule() async {
    final n = notifications;
    final d = db;
    final w = session;
    if (n == null || d == null || w == null) return;
    final promises = (await (d.select(d.localPromises)
              ..where((p) => p.branchId.equals(w.branch.id) & p.status.equals('open')))
            .get())
        .map((r) => r.toModel())
        .toList();
    final names = {
      for (final c in await (d.select(d.localCustomers)..where((c) => c.branchId.equals(w.branch.id))).get())
        c.id: c.name
    };
    final today = DateTime.now();
    final due = (await (d.select(d.localTxs)
              ..where((t) =>
                  t.branchId.equals(w.branch.id) &
                  t.kind.equals('debt') &
                  t.dueDate.isBiggerOrEqualValue(DateTime(today.year, today.month, today.day))))
            .get())
        .map((r) => r.toModel())
        .toList();
    final time = (settings?['monthly_claim_time'] as String? ?? '09:00').split(':');
    await n.reschedule(
      promises: promises,
      customerNames: names,
      dueDebts: due,
      monthlyEnabled: settings?['monthly_claim_enabled'] != false && w.isOwner,
      monthlyDay: settings?['monthly_claim_day'] as int? ?? 1,
      hour: int.tryParse(time[0]) ?? 9,
      minute: int.tryParse(time.length > 1 ? time[1] : '0') ?? 0,
    );
  }

  /// الموظف بكلمة مرور مؤقتة يُطلب منه تغييرها
  bool get mustChangePassword => supabase.auth.currentUser?.userMetadata?['must_change_password'] == true;

  /// بعد كل كتابة: نحاول الرفع فوراً إن كان هناك اتصال
  void kick() {
    if (sync != null) unawaited(sync!.syncNow());
    sync?.pendingCount().then((n) {
      pending = n;
      notifyListeners();
    });
  }

  Future<void> setPin(String pin, {bool biometric = false}) async {
    await lock.setPin(pin);
    await lock.setBiometric(biometric);
    stage = session!.deviceId.isEmpty ? SessionStage.pendingDeviceApproval : SessionStage.ready;
    notifyListeners();
  }

  /// إعادة فحص اعتماد جهاز الموظف
  Future<void> recheckDevice() async {
    if (memory?.lastBranchId == null) return;
    await _openSession(memory!.lastBranchId!);
    if (session!.deviceId.isNotEmpty) stage = SessionStage.ready;
    notifyListeners();
  }

  /// الخروج: الانتقال لفرع آخر يكون بالخروج ثم الدخول.
  /// البقالة المحلية لا خروج منها (لا حساب تعود إليه) — القفل برمز PIN يكفي
  /// حذف البقالة المحلية من هذا الجوال (لا رجعة): تُمسح القاعدة والملف التعريفي ورمز PIN.
  /// النسخ على الخادم تُحذف بطلب للدعم (حذف الحساب). لا يمدد التجربة: التجربة مرة لكل جوال عند الخادم عند التفعيل.
  Future<void> deleteLocalStore() async {
    if (!isLocal) return;
    _clockTimer?.cancel();
    await drive?.disconnect().catchError((_) {});
    final d = db;
    if (d != null) {
      await d.transaction(() async {
        for (final t in d.allTables) {
          await d.delete(t).go();
        }
      });
      await d.close();
    }
    await LocalStoreProfile.clear(storage);
    await lock.clearPin();
    lock.detach();
    db = null;
    repo = null;
    backup = null;
    drive = null;
    driveEmail = null;
    license = null;
    trial = null;
    local = null;
    session = null;
    settings = null;
    stage = SessionStage.loggedOut;
    notifyListeners();
  }

  Future<void> logout({bool wipeLocal = false}) async {
    if (isLocal) {
      lock.lock();
      return;
    }
    _timer?.cancel();
    await _syncSub?.cancel();
    await _conn?.cancel();
    if (_channel != null) await supabase.removeChannel(_channel!);
    // على الويب: لا نترك بيانات مالية في المتصفح
    if (kIsWeb || wipeLocal) {
      await db?.transaction(() async {
        for (final t in db!.allTables) {
          await db!.delete(t).go();
        }
      });
    }
    await db?.close();
    db = null;
    repo = null;
    sync = null;
    session = null;
    openedOffline = false;
    await storage.delete(key: _kSession);
    lock.detach();
    await supabase.auth.signOut();
    stage = SessionStage.loggedOut;
    notifyListeners();
  }

  /// الويب يعمل متصلاً فقط: الكتابة ممنوعة بدون اتصال
  bool get canWrite => (!kIsWeb || online) && !subscriptionExpired;

  /// الأيام المتبقية في البقالة المحلية: من الترخيص بعد الشراء، أو من التجربة (null للسحابية)
  int? get localDaysLeft {
    if (!isLocal) return null;
    final l = license;
    if (l != null) return l.daysLeft(_now);
    return trial?.daysLeft(DateTime.now());
  }

  /// الترخيص انتهى وما زال في مهلة الأيام السبعة
  bool get licenseInGrace => isLocal && license?.stateAt(_now) == LicenseState.grace;

  /// سبب منع الكتابة (بصيغة رسالة الخطأ) — يُعرض إن حاول المستخدم الحفظ
  String get writeBlockedError => subscriptionExpired
      ? (isLocal && licenseRevoked
          ? 'device_revoked: هذا الجوال موقوف — البيانات للقراءة فقط'
          : isLocal && license == null
              ? 'trial_expired: انتهت التجربة المجانية — البيانات للقراءة فقط'
              : 'subscription_expired: الاشتراك منتهٍ — البيانات للقراءة فقط')
      : 'offline: لا يوجد اتصال — التسجيل من صفحة الويب يحتاج إنترنت';

  bool get subscriptionExpired {
    // البقالة المحلية: بعد التجربة مباشرة «قراءة فقط»، و«الآن» لا يرجع للوراء
    if (isLocal) {
      if (licenseRevoked) return true;
      final l = license;
      if (l != null) return l.stateAt(_now) == LicenseState.expired;
      return trial?.isExpired(DateTime.now()) ?? false;
    }
    final exp = subscription?['expires_at'];
    if (exp == null) return false;
    return DateTime.parse(exp).add(const Duration(days: 7)).isBefore(DateTime.now());
  }
}
