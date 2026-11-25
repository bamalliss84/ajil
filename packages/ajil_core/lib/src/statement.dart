import 'package:decimal/decimal.dart';
import 'ledger.dart';
import 'models.dart';
import 'reports.dart';
import 'tx_kind.dart';

/// سطر في كشف الحساب التحليلي
class StatementLine {
  final LedgerTx tx;
  final Decimal signed;
  final Decimal runningBalance;
  final bool isVoided; // أُلغيت لاحقاً
  const StatementLine(this.tx, this.signed, this.runningBalance, this.isVoided);
}

class CurrencyStatement {
  final String currency;
  final Decimal openingBalance; // الرصيد قبل بداية الفترة
  final Decimal debit;
  final Decimal credit;
  final List<StatementLine> lines; // الأحدث أولاً
  const CurrencyStatement(this.currency, this.openingBalance, this.debit, this.credit, this.lines);
  Decimal get closingBalance => openingBalance + debit - credit;

  /// صافي حركة الفترة (+ زاد الدين، − نقص)
  Decimal get net => debit - credit;
}

/// آخر سداد لزبون بعملة (غير ملغى ولا مرفوض) — للرأس بدل الإجماليات التاريخية
class LastPayment {
  final Decimal amount;
  final DateTime at;
  const LastPayment(this.amount, this.at);

  static Map<String, LastPayment> of(Iterable<LedgerTx> all) {
    final txs = all.where((t) => t.sync != SyncState.failed).toList();
    final voided = Ledger.voidedIds(txs);
    final out = <String, LastPayment>{};
    for (final t in txs) {
      if (t.kind != TxKind.payment && t.kind != TxKind.paymentFx) continue;
      if (voided.contains(t.id)) continue;
      final cur = out[t.currency];
      if (cur == null || t.createdAt.isAfter(cur.at)) out[t.currency] = LastPayment(t.amount, t.createdAt);
    }
    return out;
  }
}

/// كشف حساب زبون: إجمالي لكل عملة + تحليلي بالحركات ورصيد تراكمي لكل عملة
class Statement {
  final Customer customer;
  final Map<String, CurrencyStatement> byCurrency;
  final DateTime? from;
  final DateTime? to;
  const Statement(this.customer, this.byCurrency, this.from, this.to);

  /// كشف «رصيد مُرحَّل»: [period] = null يعني كل الحركات
  static Statement forPeriod(Customer customer, Iterable<LedgerTx> all, ReportPeriod? period, {String? onlyCurrency}) =>
      build(customer, all,
          from: period?.start,
          to: period == null ? null : DateTime(period.end.year, period.end.month, period.end.day + 1),
          onlyCurrency: onlyCurrency);

  /// [from] شامل و[to] غير شامل (بداية اليوم التالي لنهاية الفترة)

  static Statement build(Customer customer, Iterable<LedgerTx> all,
      {DateTime? from, DateTime? to, String? onlyCurrency}) {
    final txs = all.where((t) => t.sync != SyncState.failed).toList()
      ..sort((a, b) {
        final c = a.createdAt.compareTo(b.createdAt);
        return c != 0 ? c : (a.serverSeq ?? 0x1FFFFFFFFFFFFF).compareTo(b.serverSeq ?? 0x1FFFFFFFFFFFFF);
      });
    final byId = {for (final t in txs) t.id: t};
    final voided = Ledger.voidedIds(txs);

    final opening = <String, Decimal>{};
    final debit = <String, Decimal>{};
    final credit = <String, Decimal>{};
    final running = <String, Decimal>{};
    final lines = <String, List<StatementLine>>{};

    for (final t in txs) {
      final cur = t.kind == TxKind.voided ? (byId[t.voidedId]?.currency ?? t.currency) : t.currency;
      if (onlyCurrency != null && cur != onlyCurrency) continue;
      final s = Ledger.signedAmount(t, byId);
      final r = (running[cur] ?? Decimal.zero) + s;
      running[cur] = r;
      final before = from != null && t.createdAt.isBefore(from);
      final after = to != null && !t.createdAt.isBefore(to);
      if (before) {
        opening[cur] = (opening[cur] ?? Decimal.zero) + s;
        continue;
      }
      if (after) continue;
      if (s > Decimal.zero) debit[cur] = (debit[cur] ?? Decimal.zero) + s;
      if (s < Decimal.zero) credit[cur] = (credit[cur] ?? Decimal.zero) - s;
      (lines[cur] ??= []).add(StatementLine(t, s, r, voided.contains(t.id)));
    }

    final currencies = {...opening.keys, ...lines.keys};
    return Statement(
      customer,
      {
        for (final c in currencies)
          c: CurrencyStatement(c, opening[c] ?? Decimal.zero, debit[c] ?? Decimal.zero, credit[c] ?? Decimal.zero,
              (lines[c] ?? []).reversed.toList()),
      },
      from,
      to,
    );
  }
}
