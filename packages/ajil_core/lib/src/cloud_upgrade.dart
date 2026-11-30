import 'models.dart';

/// الترقية من «آجِل جوال» إلى سحابية: حركات الدفتر المحلي لم تُرفع للخادم قط (بلا server_seq)،
/// وقد تكون من أجهزة سابقة لنفس البقالة (النقل أو الاسترجاع). تُرفع كلها باسم هذا الجهاز،
/// فتُرقَّم من جديد 1..N (الخادم: device_seq فريد لكل جهاز بلا فجوات).
class CloudUpgrade {
  /// ترتيب الرفع (معرّفات الحركات): ترتيب الكتابة داخل كل جهاز (device_seq)، والأجهزة بترتيب زمني
  /// (آخر تاريخ في كل جهاز — تغيير التاريخ للوراء لا يقدّم جهازاً على سابقه)، والإلغاء بعد أصله دائماً.
  static List<String> uploadOrder(Iterable<LedgerTx> txs) {
    final local = txs.where((t) => t.serverSeq == null).toList();
    final groups = <String, List<LedgerTx>>{};
    for (final t in local) {
      (groups[t.deviceId ?? ''] ??= []).add(t);
    }
    DateTime last(List<LedgerTx> g) => g.map((t) => t.createdAt).reduce((a, b) => a.isAfter(b) ? a : b);
    final ordered = groups.values.toList()
      ..sort((a, b) {
        final c = last(a).compareTo(last(b));
        return c != 0 ? c : a.first.id.compareTo(b.first.id);
      });
    final out = <LedgerTx>[];
    for (final g in ordered) {
      g.sort((a, b) {
        final c = (a.deviceSeq ?? 0).compareTo(b.deviceSeq ?? 0);
        return c != 0 ? c : a.createdAt.compareTo(b.createdAt);
      });
      out.addAll(g);
    }
    // إلغاء سبق أصله (أجهزة متداخلة الوقت): يُنقل بعد الأصل مباشرة
    var moved = true;
    while (moved) {
      moved = false;
      for (var i = 0; i < out.length; i++) {
        final v = out[i].voidedId;
        if (v == null) continue;
        final j = out.indexWhere((t) => t.id == v);
        if (j > i) {
          final t = out.removeAt(i);
          out.insert(j, t); // بعد الأصل (الأصل صار في j-1)
          moved = true;
          break;
        }
      }
    }
    return [for (final t in out) t.id];
  }
}
