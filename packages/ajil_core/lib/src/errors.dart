import 'dart:async';

/// أخطاء الخادم بصيغة «رمز: رسالة عربية»
class AjilError implements Exception {
  final String code;
  final String message;
  const AjilError(this.code, this.message);

  static final _re = RegExp(r'^([a-z_]+):\s*(.+)$', dotAll: true);

  /// من نص خطأ PostgreSQL/PostgREST أو من رد Edge Function {code, message}
  factory AjilError.parse(Object? e) {
    if (e is AjilError) return e;
    if (e is Map) {
      final code = e['code']?.toString();
      final msg = e['message']?.toString();
      if (code != null && msg != null && !code.contains(RegExp(r'^\d'))) return AjilError(code, msg);
      if (msg != null) return AjilError.parse(msg);
    }
    final s = e?.toString() ?? '';
    final m = _re.firstMatch(s.trim());
    if (m != null) return AjilError(m.group(1)!, m.group(2)!.trim());
    // رسالة PostgREST: «... message: plan_branch_limit: ...»
    // الرسالة لا تُستهلك في المطابقة (lookahead) حتى لا تبتلع «message:» الرمزَ الذي بعدها
    for (final inner in RegExp(r'\b([a-z_]{4,}):\s*(?=([^\n,}]+))').allMatches(s)) {
      if (_known.contains(inner.group(1))) return AjilError(inner.group(1)!, inner.group(2)!.trim());
    }
    if (s.contains('SocketException') || s.contains('Failed host lookup') || s.contains('ClientException')) {
      return const AjilError('offline', 'لا يوجد اتصال بالإنترنت');
    }
    if (s.contains('Invalid login credentials')) {
      return const AjilError('login_failed', 'رقم البقالة أو رقم المستخدم أو كلمة المرور غير صحيحة');
    }
    return const AjilError('server_error', 'حدث خطأ غير متوقع — حاول مرة أخرى');
  }

  /// فشل وصول (لا نت، الخادم لا يرد، انتهت المهلة) — لا رفض حقيقي من الخادم
  static bool isConnectivity(Object? e) => e is TimeoutException || AjilError.parse(e).code == 'offline';

  /// أخطاء تعني أن الحركة لن تُقبل أبداً (لا تُعاد محاولتها تلقائياً)
  bool get isPermanent => !{'offline', 'server_error', 'timestamp_skew', 'not_authenticated'}.contains(code);

  static const _known = {
    'ledger_immutable', 'customer_mismatch', 'customer_archived', 'currency_not_enabled',
    'subscription_expired', 'void_invalid', 'void_of_void', 'void_reason_required', 'void_not_owner',
    'void_too_late', 'plan_branch_limit', 'plan_device_limit', 'plan_user_limit', 'plan_invalid', 'device_bound_elsewhere',
    'device_invalid', 'device_key_mismatch', 'replay_detected', 'store_suspended', 'phone_taken',
    'otp_expired', 'otp_locked', 'otp_rate_limited', 'otp_daily_limit', 'code_invalid', 'code_used',
    'owner_only', 'platform_admin_only', 'delete_forbidden', 'customer_move_forbidden',
    'backup_key_wrong', 'backup_corrupt', 'backup_version', 'backup_owner_mismatch', 'backup_not_found', 'restore_expired',
    'restore_not_empty', 'local_exists', 'wa_required', 'wa_request_invalid', 'wa_used', 'wa_not_verified', 'phone_unknown', 'purpose_invalid',
    'trial_expired', 'code_not_local', 'code_not_cloud', 'not_cloud_yet', 'not_local_store', 'cloud_ready', 'store_exists', 'license_invalid', 'device_revoked', 'otp_wrong', 'password_weak',
    'transfer_limit', 'transfer_not_found', 'transfer_cloud', 'transfer_required', 'password_wrong', 'password_required',
    'device_key_required', 'phone_invalid', 'reason_required', 'permit_hours', 'store_not_found', 'auth_update_failed', 'reset_needs_support', 'account_locked', 'lost_at_invalid', 'device_not_found', 'not_locked',
    'owner_missing', 'addon_required', 'addon_invalid', 'addon_qty_invalid', 'addon_months_invalid', 'addon_not_needed', 'addon_needs_cloud', 'addon_not_found',
    'no_subscription', 'snapshot_invalid', 'no_request',
  };

  @override
  String toString() => '$code: $message';
}
