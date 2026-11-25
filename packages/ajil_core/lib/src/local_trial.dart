/// التجربة المجانية للبقالة المنشأة على الجوال بدون إنترنت (docs/DECISIONS.md §3)
///  * 30 يوماً من لحظة الإنشاء، ثم «قراءة فقط» (لا قفل كامل ولا حذف)
///  * إرجاع تاريخ الجوال للوراء لا يمدد التجربة: «الآن» = أحدث وقت شوهد (يُحفظ في القاعدة المشفّرة)
class LocalTrial {
  static const days = 30;

  final DateTime startedAt;

  /// أحدث وقت رآه التطبيق على هذا الجوال
  final DateTime lastSeen;

  const LocalTrial(this.startedAt, this.lastSeen);

  DateTime get expiresAt => startedAt.add(const Duration(days: days));

  /// الوقت المعتمد: لا يرجع للوراء أبداً
  DateTime effectiveNow(DateTime deviceNow) => deviceNow.isAfter(lastSeen) ? deviceNow : lastSeen;

  /// بعد رؤية [deviceNow]: نسخة بأحدث وقت (تُحفظ)
  LocalTrial seen(DateTime deviceNow) => LocalTrial(startedAt, effectiveNow(deviceNow));

  bool isExpired(DateTime deviceNow) => !effectiveNow(deviceNow).isBefore(expiresAt);

  /// الأيام المتبقية (تقريب للأعلى؛ 0 بعد الانتهاء)
  int daysLeft(DateTime deviceNow) {
    final left = expiresAt.difference(effectiveNow(deviceNow));
    if (left.isNegative || left == Duration.zero) return 0;
    return (left.inMinutes / (24 * 60)).ceil();
  }

  /// تاريخ الجوال أقدم من آخر وقت شوهد بأكثر من ساعة — نعرض تنبيهاً
  bool clockMovedBack(DateTime deviceNow) => lastSeen.difference(deviceNow) > const Duration(hours: 1);

  Map<String, String> toKv() => {
        'trial_started_at': startedAt.toUtc().toIso8601String(),
        'clock_last_seen': lastSeen.toUtc().toIso8601String(),
      };

  static LocalTrial? fromKv(String? started, String? lastSeen) {
    final s = started == null ? null : DateTime.tryParse(started);
    if (s == null) return null;
    final l = lastSeen == null ? null : DateTime.tryParse(lastSeen);
    return LocalTrial(s, l == null || l.isBefore(s) ? s : l);
  }
}
