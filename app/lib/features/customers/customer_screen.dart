import 'package:ajil_core/ajil_core.dart';
import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' as intl;

import '../../core/theme.dart';
import '../../data/local/mappers.dart';
import '../../data/repository.dart';
import '../../services/statement_pdf.dart';
import '../../services/whatsapp.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';
import '../reports/period_picker.dart';
import '../reports/report_state.dart';
import 'statement_link_sheet.dart';

/// كشف حساب الزبون بأسلوب «رصيد مُرحَّل» (Balance Forward):
/// الرأس = الصافي فقط + آخر سداد (لا إجماليات تاريخية بالملايين)،
/// والكشف لفترة (الافتراضي الشهر الحالي): رصيد سابق ← حركات الفترة ← حركة الفترة ← الرصيد النهائي
class CustomerScreen extends ConsumerStatefulWidget {
  const CustomerScreen({super.key, required this.customerId});
  final String customerId;
  @override
  ConsumerState<CustomerScreen> createState() => _CustomerScreenState();
}

class _CustomerScreenState extends ConsumerState<CustomerScreen> {
  bool _detailed = true;
  String? _currency;
  /// null = كل الحركات
  ReportPeriod? _period = ReportPeriod.currentMonth(DateTime.now());
  static final _dt = intl.DateFormat('d MMM · h:mm a', 'ar');

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final customer = ref.watch(customerProvider(widget.customerId)).valueOrNull;
    final txs = ref.watch(customerTxsProvider(widget.customerId)).valueOrNull ?? const [];
    final promises = ref.watch(promisesProvider(widget.customerId)).valueOrNull ?? const [];
    final others = ref.watch(otherBranchesProvider(widget.customerId)).valueOrNull ?? const <OtherBranchBalance>[];
    final f = ref.watch(moneyFormatProvider);
    if (customer == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));

    final balances = Ledger.balances(txs);
    final st = Statement.forPeriod(customer, txs, _period, onlyCurrency: _currency);
    final lastPay = LastPayment.of(txs);
    final promise = promises.isEmpty ? null : promises.first;
    final cwb = CustomerWithBalance(customer, balances, false, null, others: others);
    final voided = Ledger.voidedIds(txs);

    return Scaffold(
      body: Column(children: [
        Material(
          color: context.ajil.surface,
          child: SafeArea(
            bottom: false,
            child: Container(
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.ajil.headerBorder))),
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  SizedBox(
                    width: 44,
                    height: 44,
                    child: IconButton(
                      padding: EdgeInsets.zero,
                      onPressed: () => context.pop(),
                      icon: const Icon(Icons.chevron_left_rounded, size: 30),
                      tooltip: 'رجوع',
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(customer.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
                      if (customer.phone != null)
                        Text(customer.phone!,
                            textDirection: TextDirection.ltr, style: TextStyle(fontSize: 13, color: context.ajil.textMuted)),
                    ]),
                  ),
                  SquareIconButton(
                    icon: Icons.calendar_today_outlined,
                    tooltip: 'تسجيل وعد سداد',
                    color: context.ajil.pendingIcon,
                    onPressed: () => context.push('/customers/${customer.id}/promise'),
                  ),
                  const SizedBox(width: 10),
                  SquareIconButton(
                    icon: Icons.chat_bubble_outline_rounded,
                    tooltip: 'إرسال الرصيد عبر واتساب',
                    color: context.ajil.paid,
                    onPressed: customer.phone == null ? null : () => Whatsapp.remind(ref, cwb),
                  ),
                  const SizedBox(width: 10),
                  SquareIconButton(
                    icon: Icons.description_outlined,
                    tooltip: 'الكشف والمزيد',
                    onPressed: () => _more(context, customer, st, balances, promise),
                  ),
                ]),
                const SizedBox(height: 14),
                if (balances.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(color: context.ajil.background, borderRadius: BorderRadius.circular(12)),
                    child: Text(others.isEmpty ? 'لا توجد حركات بعد — سجّل أول دين أو سداد' : 'لا حركات له في هذا الفرع',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: context.ajil.textMuted, fontSize: 14)),
                  )
                else
                  Row(children: [
                    for (final b in balances.values) ...[
                      Expanded(child: _BalanceCard(b, lastPay[b.currency])),
                      if (b != balances.values.last) const SizedBox(width: 10),
                    ],
                  ]),
                if (others.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _AllBranches(branchName: s.session!.branch.name, cwb: cwb),
                ],
                if (promise != null) ...[
                  const SizedBox(height: 14),
                  InfoStrip(
                    icon: Icons.calendar_today_outlined,
                    bg: context.ajil.pendingBg,
                    fg: context.ajil.pendingText,
                    text: '${promise.isOverdue(DateTime.now()) ? 'وعد متأخر' : 'وعد بالسداد'}: ${intl.DateFormat('EEEE d MMMM', 'ar').format(promise.promisedDate)}'
                        '${promise.amount == null ? '' : ' · ${f.amount(promise.amount!, promise.currency ?? customer.defaultCurrency, withSymbol: true)}'}',
                    action: ('تعديل', () => context.push('/customers/${customer.id}/promise')),
                  ),
                ],
                const SizedBox(height: 14),
                AjilSegmented<bool>(
                  options: const [(false, 'إجمالي'), (true, 'تحليلي')],
                  value: _detailed,
                  onChanged: (v) => setState(() => _detailed = v),
                ),
              ]),
            ),
          ),
        ),
        _PeriodBar(
          period: _period,
          onChanged: (p) => setState(() => _period = p),
          onPick: () => _pickPeriod(context, txs, customer),
        ),
        Expanded(
          child: _detailed
              ? _Detailed(st: st, voided: voided, onTap: (t) => _txActions(context, t, voided, customer, balances), dt: _dt)
              : _Summary(st: st),
        ),
        if (s.canWrite && customer.status == CustomerStatus.active)
          Container(
            decoration: BoxDecoration(color: context.ajil.surface, border: Border(top: BorderSide(color: context.ajil.headerBorder))),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: SafeArea(
              top: false,
              child: DebtPayButtons(
                icons: false,
                onDebt: () => context.push('/customers/${customer.id}/tx/debt'),
                onPay: () => context.push('/customers/${customer.id}/tx/payment'),
              ),
            ),
          ),
      ]),
    );
  }

  Future<void> _pickPeriod(BuildContext context, List<LedgerTx> txs, Customer customer) async {
    final now = DateTime.now();
    final p = await showPeriodPicker(context,
        current: _period ?? ReportPeriod.currentMonth(now),
        txs: txs,
        currency: _currency ?? customer.defaultCurrency,
        f: ref.read(moneyFormatProvider));
    if (p != null && mounted) setState(() => _period = p);
  }

  /// قائمة «المزيد»: الكشف PDF/طباعة، الفترة والعملة، الحركات الأخرى، التعديل، رسائل الرصيد
  Future<void> _more(BuildContext context, Customer customer, Statement st, Map<String, CurrencyBalance> balances, PaymentPromise? promise) async {
    final s = ref.read(sessionProvider);
    final f = ref.read(moneyFormatProvider);
    final v = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(leading: const Icon(Icons.picture_as_pdf_outlined), title: const Text('مشاركة الكشف PDF'), onTap: () => Navigator.pop(ctx, 'pdf')),
            ListTile(leading: const Icon(Icons.print_outlined), title: const Text('طباعة الكشف'), onTap: () => Navigator.pop(ctx, 'print')),
            // رابط الكشف: مشمول في السحابية، وإضافة مدفوعة للمحلية المفعّلة (DECISIONS §11)
            if (!ref.read(sessionProvider).isLocal || ref.read(sessionProvider).license != null)
              ListTile(
                leading: const Icon(Icons.link_rounded),
                title: const Text('رابط كشف الحساب'),
                subtitle: Text(ref.read(sessionProvider).isLocal
                    ? 'إضافة «رابط الكشف»: صفحة يفتحها الزبون — تحتاج اتصالاً لرفع الكشف'
                    : 'صفحة يفتحها الزبون من جواله: نسخ، مشاركة، تجديد'),
                onTap: () => Navigator.pop(ctx, 'link'),
              ),
            ListTile(
              leading: Icon(Icons.date_range_outlined, color: _period == null ? null : context.ajil.primary),
              title: const Text('فترة الكشف'),
              subtitle: Text(_period == null ? 'كل الحركات' : periodLabel(f, _period!, DateTime.now())),
              onTap: () => Navigator.pop(ctx, 'range'),
            ),
            if (balances.length > 1)
              ListTile(
                leading: Icon(Icons.currency_exchange, color: _currency == null ? null : context.ajil.primary),
                title: const Text('العملة'),
                subtitle: Text(_currency == null ? 'كل العملات' : Currency.of(_currency!).nameAr),
                onTap: () => Navigator.pop(ctx, 'currency'),
              ),
            if (s.canWrite && customer.status == CustomerStatus.active) ...[
              const Divider(),
              for (final k in [TxKind.paymentFx, TxKind.returned, TxKind.discount])
                ListTile(leading: const Icon(Icons.add_circle_outline), title: Text(k.labelAr), onTap: () => Navigator.pop(ctx, 'tx:${k.wire}')),
            ],
            const Divider(),
            if (customer.phone != null)
              ListTile(leading: const Icon(Icons.call_outlined), title: const Text('اتصال'), onTap: () => Navigator.pop(ctx, 'call')),
            ListTile(leading: const Icon(Icons.edit_outlined), title: const Text('تعديل البيانات'), onTap: () => Navigator.pop(ctx, 'edit')),
            ListTile(leading: const Icon(Icons.mark_chat_read_outlined), title: const Text('رسائل الرصيد المرسلة'), onTap: () => Navigator.pop(ctx, 'notices')),
            if (promise != null)
              ListTile(
                leading: Icon(Icons.event_busy_outlined, color: context.ajil.pendingText),
                title: const Text('إلغاء الوعد'),
                onTap: () => Navigator.pop(ctx, 'cancel_promise'),
              ),
          ]),
        ),
      ),
    );
    if (v == null || !context.mounted) return;
    if (v.startsWith('tx:')) {
      context.push('/customers/${customer.id}/tx/${v.substring(3)}');
      return;
    }
    switch (v) {
      case 'pdf':
      case 'print':
        final bytes = await StatementPdf.statement(
            session: s.session!, st: st, f: f, detailed: _detailed, theme: context.ajil,
            periodLabel: _period == null ? 'كل الحركات' : periodLabel(f, _period!, DateTime.now()));
        if (s.pending > 0 && context.mounted) {
          showOk(context, 'تنبيه: توجد حركات غير متزامنة — الرصيد محسوب من هذا الجوال');
        }
        v == 'pdf' ? await StatementPdf.share(bytes, 'كشف-${customer.name}.pdf') : await StatementPdf.printDoc(bytes);
      case 'link':
        if (context.mounted) await showStatementLinkSheet(context, customer);
      case 'range':
        if (context.mounted) await _pickPeriod(context, ref.read(customerTxsProvider(customer.id)).valueOrNull ?? const [], customer);
      case 'currency':
        final c = await showModalBottomSheet<String>(
          context: context,
          builder: (ctx) => SafeArea(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(title: const Text('كل العملات'), onTap: () => Navigator.pop(ctx, '*')),
              for (final c in balances.keys) ListTile(title: Text(Currency.of(c).nameAr), onTap: () => Navigator.pop(ctx, c)),
            ]),
          ),
        );
        if (c != null) setState(() => _currency = c == '*' ? null : c);
      case 'call':
        await Whatsapp.call(customer.phone!);
      case 'edit':
        if (context.mounted) context.push('/customers/${customer.id}/edit');
      case 'cancel_promise':
        await repoOf(ref).setPromiseStatus(promise!.id, PromiseStatus.cancelled);
        s.kick();
      case 'notices':
        final rows = await repoOf(ref).noticesOf(customer.id);
        if (!context.mounted) return;
        await showModalBottomSheet<void>(
          context: context,
          builder: (ctx) => SafeArea(
            child: ListView(shrinkWrap: true, children: [
              const ListTile(title: Text('رسائل الرصيد المرسلة', style: TextStyle(fontWeight: FontWeight.w700))),
              if (rows.isEmpty) const ListTile(title: Text('لم تُرسل له رسالة رصيد بعد')),
              for (final n in rows)
                ListTile(
                  leading: Icon(Icons.mark_chat_read_outlined, color: context.ajil.paid),
                  title: Text(BalanceNotices.balancesText(n.balanceMap, f)),
                  subtitle: Text('الرصيد حتى ${BalanceNotices.date(n.asOf, f)} · أُرسلت ${intl.DateFormat('yyyy/MM/dd HH:mm').format(n.sentAt)}'),
                ),
            ]),
          ),
        );
    }
  }

  Future<void> _txActions(BuildContext context, LedgerTx t, Set<String> voided, Customer c, Map<String, CurrencyBalance> balances) async {
    final s = ref.read(sessionProvider);
    final w = s.session!;
    final denied = Ledger.canVoid(t, isOwner: w.isOwner, userId: w.appUserId, alreadyVoided: voided);
    final f = ref.read(moneyFormatProvider);
    await showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            title: Text('${t.kind.labelAr} · ${f.amount(t.amount, t.currency, withSymbol: true)}'),
            subtitle: Text([t.description, t.invoiceNo, if (t.syncError != null) 'سبب الرفض: ${t.syncError}']
                .whereType<String>()
                .join(' · ')),
          ),
          ListTile(
            leading: Icon(Icons.receipt_long_outlined, color: context.ajil.primary),
            title: const Text('عرض الإشعار ومشاركته'),
            subtitle: const Text('PDF أو صورة عبر واتساب وغيره، أو طباعة'),
            onTap: () {
              Navigator.pop(ctx);
              context.push('/customers/${c.id}/receipt/${t.id}');
            },
          ),
          if (t.sync == SyncState.failed)
            ListTile(
              leading: const Icon(Icons.refresh),
              title: const Text('إعادة المحاولة'),
              onTap: () {
                Navigator.pop(ctx);
                repoOf(ref).retry(t.id).then((_) => s.kick());
              },
            ),
          if (s.canWrite && t.sync != SyncState.failed)
            ListTile(
              enabled: denied == null,
              leading: Icon(Icons.undo_rounded, color: context.ajil.debt),
              title: const Text('إلغاء الحركة (قيد عكسي)'),
              subtitle: denied == null ? null : Text(denied),
              onTap: () async {
                Navigator.pop(ctx);
                final reason = await _askReason(context);
                if (reason == null) return;
                try {
                  final v = await repoOf(ref).voidTx(t, reason, alreadyVoided: voided);
                  s.kick();
                  if (context.mounted) context.push('/customers/${c.id}/receipt/${v.id}');
                } catch (e) {
                  if (context.mounted) showError(context, e);
                }
              },
            ),
        ]),
      ),
    );
  }

  Future<String?> _askReason(BuildContext context) {
    final c = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('سبب الإلغاء'),
        content: TextField(controller: c, autofocus: true, decoration: const InputDecoration(hintText: 'مثل: خطأ في المبلغ')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('رجوع')),
          FilledButton(
            onPressed: () => c.text.trim().isEmpty ? null : Navigator.pop(ctx, c.text.trim()),
            style: FilledButton.styleFrom(backgroundColor: context.ajil.debt, minimumSize: const Size(90, 44)),
            child: const Text('إلغاء الحركة'),
          ),
        ],
      ),
    );
  }
}

class _BalanceCard extends ConsumerWidget {
  const _BalanceCard(this.b, this.last);
  final CurrencyBalance b;
  final LastPayment? last;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = ref.watch(moneyFormatProvider);
    final owes = b.balance > Decimal.zero;
    final soft = owes ? context.ajil.debtText : context.ajil.paidDark;
    final l = last;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: owes ? context.ajil.debtBg : context.ajil.paidBg, borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${owes ? 'عليه' : b.balance < Decimal.zero ? 'له' : 'الرصيد'} · ${Currency.of(b.currency).nameAr}',
            maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: soft)),
        const SizedBox(height: 2),
        Text(f.amount(b.balance.abs(), b.currency),
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, height: 1.3, color: owes ? context.ajil.debt : context.ajil.paid)),
        const SizedBox(height: 2),
        // بدل «ديون ٣٨ مليون · مسدد ٣٧ مليون»: المعلومة التي يحتاجها صاحب البقالة فعلاً
        Text(l == null ? 'لم يسدد بعد' : 'آخر سداد ${f.amount(l.amount, b.currency)} · ${_ago(f, l.at)}',
            maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: soft)),
      ]),
    );
  }
}

/// «كل الفروع»: رصيده في هذا الفرع وفي كل فرع آخر والإجمالي (الفروع الأخرى حسب آخر مزامنة)
class _AllBranches extends ConsumerWidget {
  const _AllBranches({required this.branchName, required this.cwb});
  final String branchName;
  final CustomerWithBalance cwb;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = ref.watch(moneyFormatProvider);
    final totals = cwb.totals;
    final currencies = totals.keys.toList()..sort();
    final byBranch = <String, List<OtherBranchBalance>>{};
    for (final o in cwb.others) {
      (byBranch[o.branchName] ??= []).add(o);
    }

    Widget amounts(Map<String, Decimal> m, {bool bold = false}) {
      final parts = [
        for (final c in currencies)
          if ((m[c] ?? Decimal.zero) != Decimal.zero) (c, m[c]!),
      ];
      return Text(
        parts.isEmpty ? 'لا شيء' : parts.map((p) => '${f.amount(p.$2.abs(), p.$1, withSymbol: true)}${p.$2 < Decimal.zero ? ' له' : ''}').join(' · '),
        textAlign: TextAlign.end,
        style: TextStyle(fontSize: bold ? 15 : 13.5, fontWeight: bold ? FontWeight.w700 : FontWeight.w500, color: context.ajil.text),
      );
    }

    Widget row(String label, Widget value, {bool muted = true}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Text(label, style: TextStyle(fontSize: 13.5, color: muted ? context.ajil.textMuted : context.ajil.text))),
            const SizedBox(width: 8),
            Flexible(flex: 2, child: value),
          ]),
        );

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: context.ajil.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.ajil.divider),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.store_mall_directory_outlined, size: 18, color: context.ajil.textSoft),
          const SizedBox(width: 6),
          Text('كل الفروع', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: context.ajil.text)),
          const Spacer(),
          Text('حسب آخر مزامنة', style: TextStyle(fontSize: 11.5, color: context.ajil.textMuted)),
        ]),
        const SizedBox(height: 6),
        row('$branchName (هنا)', amounts({for (final b in cwb.balances.values) b.currency: b.balance})),
        for (final e in byBranch.entries) row(e.key, amounts({for (final o in e.value) o.currency: o.balance})),
        Divider(height: 14, color: context.ajil.divider),
        row('الإجمالي', amounts(totals, bold: true), muted: false),
      ]),
    );
  }
}

String _ago(MoneyFormat f, DateTime at) {
  final now = DateTime.now();
  final days = DateTime(now.year, now.month, now.day).difference(DateTime(at.year, at.month, at.day)).inDays;
  if (days <= 0) return 'اليوم';
  if (days == 1) return 'أمس';
  return 'قبل ${counted(f, days, 'يوم', 'يومين', 'أيام', 'يوماً')}';
}

/// يوم · شهر · سنة · فترة · الكل، ثم ‹ اسم الفترة › للتنقل
class _PeriodBar extends ConsumerWidget {
  const _PeriodBar({required this.period, required this.onChanged, required this.onPick});
  final ReportPeriod? period;
  final ValueChanged<ReportPeriod?> onChanged;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = ref.watch(moneyFormatProvider);
    final today = DateTime.now();
    final p = period;
    final hasNext = p != null && p.hasNext(today);
    return Container(
      decoration: BoxDecoration(color: context.ajil.surface, border: Border(bottom: BorderSide(color: context.ajil.headerBorder))),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AjilSegmented<PeriodKind?>(
          options: const [
            (PeriodKind.day, 'يوم'),
            (PeriodKind.month, 'شهر'),
            (PeriodKind.year, 'سنة'),
            (PeriodKind.range, 'فترة'),
            (null, 'الكل'),
          ],
          value: p?.kind,
          fontSize: 13,
          selectedFg: context.ajil.primaryDark,
          onChanged: (k) {
            if (k == PeriodKind.range) return onPick();
            onChanged(k == null ? null : ReportPeriod.of(k, p?.effectiveEnd(today) ?? today));
          },
        ),
        if (p != null) ...[
          const SizedBox(height: 8),
          Row(children: [
            SquareIconButton(
              icon: Icons.chevron_left_rounded,
              tooltip: 'الفترة السابقة',
              color: context.ajil.text,
              onPressed: () => onChanged(p.prev()),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Material(
                color: context.ajil.primaryLight,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: onPick,
                  child: SizedBox(
                    height: 44,
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(Icons.calendar_today_outlined, size: 16, color: context.ajil.primaryDark),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(periodLabel(f, p, today),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: context.ajil.primaryDark)),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SquareIconButton(
              icon: Icons.chevron_right_rounded,
              tooltip: hasNext ? 'الفترة التالية' : 'الفترة التالية (غير متاحة، هذه الفترة الحالية)',
              color: hasNext ? context.ajil.text : context.ajil.axis,
              borderColor: hasNext ? context.ajil.border : context.ajil.divider,
              onPressed: hasNext ? () => onChanged(p.next()) : null,
            ),
          ]),
        ],
      ]),
    );
  }
}

/// ملخص الفترة بترتيب الكشف: رصيد سابق ← ديون ← سداد ← صافي الحركة ← الرصيد النهائي
class _PeriodSummary extends ConsumerWidget {
  const _PeriodSummary(this.cs, {required this.hasPeriod, this.count = false});
  final CurrencyStatement cs;
  final bool hasPeriod;
  final bool count;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = ref.watch(moneyFormatProvider);
    final c = cs.currency;
    final close = cs.closingBalance;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (hasPeriod) _kv(context, 'رصيد سابق (مُرحَّل)', f.amount(cs.openingBalance, c)),
      _kv(context, hasPeriod ? 'ديون الفترة' : 'الديون', '+ ${f.amount(cs.debit, c)}', color: context.ajil.debt),
      _kv(context, hasPeriod ? 'سداد الفترة' : 'السداد', '− ${f.amount(cs.credit, c)}', color: context.ajil.paid),
      _kv(context, 'صافي الحركة', _signedText(f.amount(cs.net.abs(), c), cs.net)),
      if (count) _kv(context, 'عدد الحركات', f.digits('${cs.lines.length}')),
      Divider(height: 14, color: context.ajil.divider),
      _kv(context, 'الرصيد النهائي', f.amount(close, c, withSymbol: true),
          bold: true, color: close > Decimal.zero ? context.ajil.debt : context.ajil.paid),
    ]);
  }

  Widget _kv(BuildContext context, String k, String v, {bool bold = false, Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Expanded(
            child: Text(k,
                style: TextStyle(
                    color: bold ? context.ajil.text : context.ajil.textMuted, fontWeight: bold ? FontWeight.w700 : FontWeight.w400)),
          ),
          Text(v,
              textDirection: TextDirection.ltr,
              style: TextStyle(fontSize: bold ? 17 : 14, fontWeight: bold ? FontWeight.w700 : FontWeight.w500, color: color)),
        ]),
      );
}

class _Summary extends StatelessWidget {
  const _Summary({required this.st});
  final Statement st;
  @override
  Widget build(BuildContext context) {
    if (st.byCurrency.isEmpty) {
      return Center(child: Text('لا توجد حركات', style: TextStyle(color: context.ajil.textMuted)));
    }
    return ListView(padding: const EdgeInsets.all(16), children: [
      for (final cs in st.byCurrency.values)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(Currency.of(cs.currency).nameAr, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              const Divider(height: 20),
              _PeriodSummary(cs, hasPeriod: st.from != null, count: true),
            ]),
          ),
        ),
    ]);
  }
}

class _Detailed extends ConsumerWidget {
  const _Detailed({required this.st, required this.voided, required this.onTap, required this.dt});
  final Statement st;
  final Set<String> voided;
  final void Function(LedgerTx) onTap;
  final intl.DateFormat dt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = ref.watch(moneyFormatProvider);
    final sections = st.byCurrency.values.toList();
    final hasPeriod = st.from != null;
    if (sections.isEmpty) {
      return Center(child: Text('لا توجد حركات', style: TextStyle(color: context.ajil.textMuted)));
    }
    return ListView(padding: EdgeInsets.zero, children: [
      for (final cs in sections) ...[
        Container(
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
          decoration: BoxDecoration(
              color: context.ajil.surface, borderRadius: BorderRadius.circular(12), border: Border.all(color: context.ajil.divider)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (sections.length > 1)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(Currency.of(cs.currency).nameAr, style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            _PeriodSummary(cs, hasPeriod: hasPeriod),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: Row(children: [
            Expanded(
                child: Text(hasPeriod ? 'حركات الفترة · الأحدث أولاً' : 'كل الحركات · الأحدث أولاً',
                    style: TextStyle(color: context.ajil.textMuted, fontSize: 13))),
            Text('الرصيد', style: TextStyle(color: context.ajil.textMuted, fontSize: 13)),
          ]),
        ),
        if (cs.lines.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Text('لا توجد حركات في هذه الفترة', textAlign: TextAlign.center, style: TextStyle(color: context.ajil.textMuted)),
          ),
        for (final l in cs.lines)
          InkWell(
            onTap: () => onTap(l.tx),
            child: Container(
              constraints: const BoxConstraints(minHeight: 64),
              decoration: BoxDecoration(color: context.ajil.surface, border: Border(bottom: BorderSide(color: context.ajil.divider))),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
              child: Row(children: [
                _KindBadge(l.tx.kind),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_signedText(f.amount(l.signed.abs(), cs.currency), l.signed),
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          color: l.tx.kind == TxKind.opening || l.tx.kind == TxKind.voided
                              ? context.ajil.text
                              : (l.signed > Decimal.zero ? context.ajil.debt : context.ajil.paid),
                          decoration: l.isVoided ? TextDecoration.lineThrough : null,
                        )),
                    Text(
                      [l.tx.description ?? l.tx.voidReason, dt.format(l.tx.createdAt), l.tx.invoiceNo, if (l.isVoided) 'ملغاة']
                          .whereType<String>()
                          .join(' · '),
                      style: TextStyle(fontSize: 12, color: context.ajil.textMuted),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ]),
                ),
                const SizedBox(width: 12),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(f.amount(l.runningBalance, cs.currency), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                  const SizedBox(height: 2),
                  SyncBadge(l.tx.sync),
                ]),
              ]),
            ),
          ),
        // أساس الرصيد الجاري: أقدم سطر يُبنى فوق الرصيد المُرحَّل
        if (hasPeriod)
          Container(
            color: context.ajil.background,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(children: [
              SizedBox(width: 64, child: TypeBadge('مُرحَّل', bg: context.ajil.infoBg, fg: context.ajil.infoText)),
              const SizedBox(width: 12),
              Expanded(
                child: Text('رصيد سابق قبل ${f.digits(intl.DateFormat('d MMMM yyyy', 'ar').format(st.from!))}',
                    style: TextStyle(fontSize: 13, color: context.ajil.textMuted)),
              ),
              Text(f.amount(cs.openingBalance, cs.currency), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
            ]),
          ),
      ],
      const SizedBox(height: 20),
    ]);
  }
}

/// «+ 12,500» للدين و«− 20,000» للسداد كما في التصميم (الإشارة يسار الرقم)
String _signedText(String amount, Decimal signed) => signed < Decimal.zero ? '− $amount' : '+ $amount';

class _KindBadge extends StatelessWidget {
  const _KindBadge(this.kind);
  final TxKind kind;
  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (kind) {
      TxKind.debt => (context.ajil.debtBg, context.ajil.debtTag),
      TxKind.opening => (context.ajil.infoBg, context.ajil.infoText),
      TxKind.voided => (context.ajil.divider, context.ajil.textSoft),
      _ => (context.ajil.paidBg, context.ajil.paidDark),
    };
    final label = switch (kind) {
      TxKind.opening => 'افتتاحي',
      TxKind.paymentFx => 'سداد عملة',
      TxKind.discount => 'خصم',
      TxKind.voided => 'إلغاء',
      _ => kind.labelAr,
    };
    return SizedBox(width: 64, child: TypeBadge(label, bg: bg, fg: fg));
  }
}
