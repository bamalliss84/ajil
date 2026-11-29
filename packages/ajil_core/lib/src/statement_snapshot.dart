import 'dart:convert';
import 'dart:math';

import 'models.dart';
import 'ledger.dart';
import 'tx_kind.dart';

/// صورة كشف الزبون للباقة المحلية (إضافة «رابط الكشف»): يرفعها الجوال إلى app.statement_snapshots
/// ويقرؤها app.public_statement بنفس حساب «الرصيد المُرحَّل» للسحابية.
/// القواعد نفسها: الحركات الملغاة وقيود إلغائها لا تظهر، والمرفوضة لا تُحسب.
class StatementSnapshot {
  StatementSnapshot._();

  /// رمز الرابط: 16 بايت عشوائية آمنة ← base64url بلا padding (22 حرفاً) مثل app.new_statement_token
  static String newToken() {
    final r = Random.secure();
    final b = List<int>.generate(16, (_) => r.nextInt(256));
    return base64Url.encode(b).replaceAll('=', '');
  }

  static Map<String, dynamic> data(Iterable<LedgerTx> all, {Iterable<PaymentPromise> promises = const []}) {
    final list = all.where((t) => t.sync != SyncState.failed).toList();
    final byId = {for (final t in list) t.id: t};
    final voided = {for (final t in list) if (t.kind == TxKind.voided && t.voidedId != null) t.voidedId!};
    final clean = list.where((t) => t.kind != TxKind.voided && !voided.contains(t.id)).toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final bal = Ledger.balances(list);
    return {
      'balances': [
        for (final e in (bal.entries.toList()..sort((a, b) => a.key.compareTo(b.key))))
          {'currency': e.key, 'balance': e.value.balance.toString()},
      ],
      'transactions': [
        for (final t in clean.length > 2000 ? clean.sublist(clean.length - 2000) : clean)
          {
            'date': t.createdAt.toUtc().toIso8601String(),
            'kind': t.kind.wire,
            'amount': t.amount.toString(),
            'currency': t.currency,
            'signed': Ledger.signedAmount(t, byId).toString(),
            if (t.description != null && t.description!.isNotEmpty) 'description': t.description,
          },
      ],
      'promises': [
        for (final p in promises)
          if (p.status == PromiseStatus.open)
            {
              'date': p.promisedDate.toIso8601String().substring(0, 10),
              if (p.amount != null) 'amount': p.amount.toString(),
              if (p.currency != null) 'currency': p.currency,
            },
      ],
    };
  }
}
