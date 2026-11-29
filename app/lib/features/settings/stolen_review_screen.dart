import 'package:ajil_core/ajil_core.dart';
import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' as intl;

import '../../core/theme.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/lost_time.dart';

/// مراجعة جوال مُبلَّغ عنه (DECISIONS §9ب):
/// 1) «حركات من جهاز موقوف» (الحجر): قبول تدخل الدفتر، رفض تبقى للتدقيق. زر سريع: قبول ما قبل وقت الفقد.
/// 2) حركات وصلت منه بعد وقت الفقد: «إلغاء الكل» قيد عكسي بسبب «جهاز مسروق».
class StolenReviewScreen extends ConsumerStatefulWidget {
  const StolenReviewScreen({super.key, required this.deviceId});
  final String deviceId;
  @override
  ConsumerState<StolenReviewScreen> createState() => _StolenReviewScreenState();
}

class _StolenReviewScreenState extends ConsumerState<StolenReviewScreen> {
  Map<String, dynamic>? _data;
  bool _busy = false;
  final _dt = intl.DateFormat('d/M h:mm a', 'ar');

  Future<void> _load() async {
    try {
      final d = await ref.read(sessionProvider).api.stolenReview(widget.deviceId);
      if (mounted) setState(() => _data = d);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _do(Future<String> Function() f) async {
    setState(() => _busy = true);
    try {
      final msg = await f();
      await _load();
      if (mounted) showOk(context, msg);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _summary(Map<String, dynamic> r) {
    final parts = [
      if ((r['accepted'] as num? ?? 0) > 0) 'قُبلت ${r['accepted']}',
      if ((r['rejected'] as num? ?? 0) > 0) 'رُفضت ${r['rejected']}',
      if ((r['failed'] as num? ?? 0) > 0) 'تعذّر قبول ${r['failed']}',
    ];
    return parts.isEmpty ? 'لا تغيير' : parts.join(' · ');
  }

  Future<bool> _confirm(String title, String body, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رجوع')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
          ],
        ),
      ) ==
      true;

  Widget _row(Map<String, dynamic> t, {Widget? trailing, String? note}) {
    final f = ref.read(moneyFormatProvider);
    final kind = TxKind.values.where((k) => k.wire == t['kind']).firstOrNull;
    final amount = Decimal.tryParse('${t['amount']}');
    final written = t['created_at'] == null ? null : DateTime.tryParse('${t['created_at']}');
    final received = DateTime.parse('${t['received_at']}');
    return ListTile(
      dense: true,
      title: Text('${kind?.labelAr ?? t['kind']} · ${amount == null ? '' : f.amount(amount, '${t['currency']}', withSymbol: true)}'),
      subtitle: Text([
        '${t['customer_name'] ?? 'زبون غير معروف'}',
        if (written != null) 'كُتبت ${_dt.format(written.toLocal())} (تاريخ الجوال)',
        'وصلت ${_dt.format(received.toLocal())}',
        if (note != null) note,
      ].join('\n')),
      isThreeLine: true,
      trailing: trailing,
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.ajil;
    final d = _data;
    if (d == null) {
      return const Scaffold(appBar: AjilHeader(title: 'مراجعة الجوال المسروق'), body: Center(child: CircularProgressIndicator()));
    }
    final dev = d['device'] as Map<String, dynamic>;
    final lost = DateTime.parse('${dev['lost_at']}');
    final q = (d['quarantined'] as List).cast<Map<String, dynamic>>();
    final pending = q.where((x) => x['decision'] == null).toList();
    final decided = q.where((x) => x['decision'] != null).toList();
    final after = (d['after_loss'] as List).cast<Map<String, dynamic>>();
    final api = ref.read(sessionProvider).api;

    return Scaffold(
      appBar: const AjilHeader(title: 'مراجعة الجوال المسروق'),
      body: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
        InfoStrip(
          icon: Icons.phonelink_erase_rounded,
          bg: t.debtBg,
          fg: t.debt,
          margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          text: '«${dev['label'] ?? 'الجهاز'}» (${dev['letter']}) — فُقد ${formatLostTime(lost)}. موقوف، ولا يدخل منه شيء للدفتر إلا بموافقتك.',
        ),

        // 1) الحجر
        SectionCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('حركات من جهاز موقوف (${pending.length})', style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text('رفعها الجوال بعد الإبلاغ. قد يكون بينها حركات حقيقية لم تتزامن قبل الفقد. تاريخ الجوال قد يُغيَّر — راجع قبل القبول.',
                style: TextStyle(fontSize: 13, color: t.textMuted)),
            if (pending.isEmpty)
              Padding(padding: const EdgeInsets.only(top: 10), child: Text('لا شيء ينتظر قرارك', style: TextStyle(color: t.textMuted))),
            for (final x in pending)
              _row(x,
                  note: x['error'] == null ? null : 'تعذّر قبولها: ${AjilError.parse(x['error']).message}',
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                      tooltip: 'قبول',
                      icon: Icon(Icons.check_circle_outline, color: t.paid),
                      onPressed: _busy
                          ? null
                          : () => _do(() async => _summary(await api.quarantineDecide([x['id'] as String], accept: true))),
                    ),
                    IconButton(
                      tooltip: 'رفض',
                      icon: Icon(Icons.cancel_outlined, color: t.debt),
                      onPressed: _busy
                          ? null
                          : () => _do(() async => _summary(await api.quarantineDecide([x['id'] as String], accept: false))),
                    ),
                  ])),
            if (pending.isNotEmpty) ...[
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: _busy
                    ? null
                    : () async {
                        if (!await _confirm('قبول ما قبل وقت الفقد؟',
                            'تُقبل الحركات المكتوبة قبل ${formatLostTime(lost)} وتُرفض البقية. المرفوضة تبقى للتدقيق ولا تُحسب.',
                            'قبول ورفض')) {
                          return;
                        }
                        await _do(() async => _summary(await api.quarantineSplit(widget.deviceId)));
                      },
                child: const Text('قبول ما قبل وقت الفقد ورفض ما بعده'),
              ),
            ],
            if (decided.isNotEmpty) ...[
              const Divider(height: 24),
              Text('تم القرار فيها', style: TextStyle(fontSize: 13, color: t.textMuted)),
              for (final x in decided)
                _row(x, trailing: Text(x['decision'] == 'accepted' ? 'مقبولة' : 'مرفوضة',
                    style: TextStyle(color: x['decision'] == 'accepted' ? t.paid : t.debt))),
            ],
          ]),
        ),

        // 2) ما وصل بعد وقت الفقد
        SectionCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('وصلت منه بعد وقت الفقد (${after.length})', style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text('دخلت الدفتر قبل الإبلاغ. «إلغاء الكل» يسجّل قيداً عكسياً لكل واحدة بالسبب «جهاز مسروق» — لا يُحذف شيء.',
                style: TextStyle(fontSize: 13, color: t.textMuted)),
            if (after.isEmpty)
              Padding(padding: const EdgeInsets.only(top: 10), child: Text('لا توجد', style: TextStyle(color: t.textMuted))),
            for (final x in after) _row(x),
            if (after.isNotEmpty) ...[
              const SizedBox(height: 8),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: t.debt),
                onPressed: _busy
                    ? null
                    : () async {
                        if (!await _confirm('إلغاء ${after.length} حركة؟',
                            'تُلغى بقيد عكسي بالسبب «جهاز مسروق»، وتتغير أرصدة الزبائن. لا يمكن التراجع إلا بتسجيلها من جديد.',
                            'إلغاء الكل')) {
                          return;
                        }
                        await _do(() async => 'أُلغيت ${await api.voidAfterLoss(widget.deviceId)} حركة');
                      },
                child: const Text('إلغاء الكل'),
              ),
            ],
          ]),
        ),
      ]),
    );
  }
}
