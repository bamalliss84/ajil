import 'package:ajil_core/ajil_core.dart';
import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' as intl;

import '../../core/theme.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';

/// الإنذار المبكر (DECISIONS §9ب) — للمالك، يحتاج اتصالاً:
/// 1) «حركات غريبة»: تاريخ قديم، تاريخ يعاكس التسلسل، سداد/خصم كبير، دفعة كبيرة بعد انقطاع، من جهاز مسروق
/// 2) «نشاط الموظفين»: كل حركة من أجهزة الموظفين مع الجهاز والوقت
class SecurityAlertsScreen extends ConsumerStatefulWidget {
  const SecurityAlertsScreen({super.key});
  @override
  ConsumerState<SecurityAlertsScreen> createState() => _SecurityAlertsScreenState();
}

const _reasonLabels = {
  'old_date': 'تاريخ قديم',
  'out_of_order': 'تاريخ يعاكس التسلسل',
  'big_payment': 'مبلغ كبير غير معتاد',
  'batch': 'دفعة كبيرة بعد انقطاع',
  'stolen_device': 'من جهاز مسروق',
};

class _SecurityAlertsScreenState extends ConsumerState<SecurityAlertsScreen> {
  int _days = 7;
  List<Map<String, dynamic>>? _flags, _log;
  final _dt = intl.DateFormat('d/M h:mm a', 'ar');

  Future<void> _load() async {
    setState(() => _flags = _log = null);
    try {
      final api = ref.read(sessionProvider).api;
      final r = await Future.wait([api.securityFlags(days: _days), api.activityLog(days: _days)]);
      if (!mounted) return;
      setState(() {
        _flags = r[0];
        _log = r[1];
      });
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Widget _row(Map<String, dynamic> t, {List<String> reasons = const []}) {
    final c = context.ajil;
    final f = ref.read(moneyFormatProvider);
    final kind = TxKind.values.where((k) => k.wire == t['kind']).firstOrNull;
    final amount = Decimal.tryParse('${t['amount']}');
    final written = t['created_at'] == null ? null : DateTime.tryParse('${t['created_at']}');
    final received = DateTime.parse('${t['received_at']}');
    final voided = t['voided'] == true || t['void_reason'] != null;
    return ListTile(
      tileColor: c.surface,
      title: Text(
        '${kind?.labelAr ?? t['kind']} · ${amount == null ? '' : f.amount(amount, '${t['currency']}', withSymbol: true)}',
        style: TextStyle(decoration: voided ? TextDecoration.lineThrough : null),
      ),
      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text([
          '${t['customer_name'] ?? 'زبون غير معروف'}',
          '${t['user_name'] ?? ''} · جهاز ${t['device_letter'] ?? '?'}${t['device_label'] == null ? '' : ' (${t['device_label']})'}',
          if (written != null) 'كُتبت ${_dt.format(written.toLocal())} (تاريخ الجوال) · وصلت ${_dt.format(received.toLocal())}'
          else 'وصلت ${_dt.format(received.toLocal())}',
          if (voided) 'ملغاة${t['void_reason'] == null ? '' : ': ${t['void_reason']}'}',
        ].join('\n')),
        if (reasons.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(spacing: 6, runSpacing: 4, children: [
              for (final r in reasons)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(color: c.debtBg, borderRadius: BorderRadius.circular(8)),
                  child: Text(_reasonLabels[r] ?? r, style: TextStyle(fontSize: 12, color: c.debt)),
                ),
            ]),
          ),
      ]),
    );
  }

  Widget _list(List<Map<String, dynamic>>? items, String empty, {bool flags = false}) {
    if (items == null) return const Center(child: CircularProgressIndicator());
    return RefreshIndicator(
      onRefresh: _load,
      child: items.isEmpty
          ? ListView(children: [
              Padding(
                padding: const EdgeInsets.all(32),
                child: Text(empty, textAlign: TextAlign.center, style: TextStyle(color: context.ajil.textMuted)),
              ),
            ])
          : ListView.separated(
              itemCount: items.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (_, i) => _row(items[i],
                  reasons: flags ? ((items[i]['reasons'] as List?)?.cast<String>() ?? const []) : const []),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ajil;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: const AjilHeader(title: 'تنبيهات الأمان'),
        body: Column(children: [
          Material(
            color: c.surface,
            child: TabBar(
              labelColor: c.primaryDark,
              unselectedLabelColor: c.textMuted,
              indicatorColor: c.primary,
              tabs: [
                Tab(text: 'حركات غريبة${_flags == null || _flags!.isEmpty ? '' : ' (${_flags!.length})'}'),
                const Tab(text: 'نشاط الموظفين'),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Row(children: [
              Expanded(
                child: Text('تنبيه وليس حكماً: راجع الحركة مع الموظف قبل أي إلغاء.',
                    style: TextStyle(fontSize: 12.5, color: c.textMuted)),
              ),
              DropdownButton<int>(
                value: _days,
                underline: const SizedBox(),
                items: const [
                  DropdownMenuItem(value: 1, child: Text('اليوم')),
                  DropdownMenuItem(value: 7, child: Text('7 أيام')),
                  DropdownMenuItem(value: 30, child: Text('30 يوماً')),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  _days = v;
                  _load();
                },
              ),
            ]),
          ),
          Expanded(
            child: TabBarView(children: [
              _list(_flags, 'لا حركات غريبة في هذه الفترة', flags: true),
              _list(_log, 'لا حركات من أجهزة الموظفين في هذه الفترة'),
            ]),
          ),
        ]),
      ),
    );
  }
}
