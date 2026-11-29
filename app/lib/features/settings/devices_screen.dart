import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' as intl;

import '../../core/theme.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/lost_time.dart';
import 'stolen_review_screen.dart';

/// الأجهزة (للمالك): اعتماد جهاز موظف، إلغاء جهاز، الإبلاغ عن جوال مسروق أو مفقود (§9ب)، آخر مزامنة
class DevicesScreen extends ConsumerStatefulWidget {
  const DevicesScreen({super.key});
  @override
  ConsumerState<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends ConsumerState<DevicesScreen> {
  List<Map<String, dynamic>>? _devices;

  Future<void> _load() async {
    try {
      final d = await ref.read(sessionProvider).api.devices();
      if (mounted) setState(() => _devices = d);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _act(String id, {bool approve = false, bool revoke = false}) async {
    if (revoke) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('إلغاء الجهاز؟'),
          content: const Text('يُرفض دخوله فوراً، وتُمسح بياناته المحلية عند أول اتصال. لا يمكن التراجع.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رجوع')),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: FilledButton.styleFrom(backgroundColor: context.ajil.debt, minimumSize: const Size(90, 44)),
              child: const Text('إلغاء الجهاز'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    try {
      await ref.read(sessionProvider).api.setDevice(id, approve: approve, revoke: revoke);
      await _load();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  /// إبلاغ عن سرقة أو فقد: يوقفه، يخرج كل الجلسات الأخرى، ويحجز ما يرفعه بعدها
  Future<void> _report(Map<String, dynamic> d) async {
    final lost = await pickLostTime(context, title: 'متى فقدت «${d['label'] ?? 'الجهاز'}»؟');
    if (lost == null || !mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('الإبلاغ عن جوال مسروق أو مفقود'),
        content: SingleChildScrollView(
          child: Text('فُقد: ${formatLostTime(lost)}\n\n'
              '• يُوقف الجهاز فوراً، وما يرفعه بعد الآن يُحجز لمراجعتك ولا يغيّر أي رصيد.\n'
              '• يخرج كل المستخدمين من كل الأجهزة عدا هذا الجهاز — يدخلون من جديد بكلمات مرورهم.\n'
              '• تُعرض عليك الحركات التي وصلت منه بعد وقت الفقد لتلغيها.\n'
              '• يُقفل اعتماد الأجهزة الجديدة 24 ساعة إلا عبر الدعم.\n\n'
              'أوقف الشريحة واسترجع واتساب على شريحة بديلة أولاً.'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رجوع')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: context.ajil.debt, minimumSize: const Size(90, 44)),
            child: const Text('إبلاغ'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final r = await ref.read(sessionProvider).api.reportStolen(d['id'] as String, lost);
      await _load();
      if (!mounted) return;
      final after = (r['after_loss'] as num?)?.toInt() ?? 0;
      showOk(context, after > 0 ? 'تم الإبلاغ — $after حركة وصلت بعد وقت الفقد، راجعها' : 'تم الإبلاغ وأُوقف الجهاز');
      if (after > 0) _review(d['id'] as String);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _review(String id) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => StolenReviewScreen(deviceId: id)));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final mine = sessionOf(ref).deviceId;
    final list = _devices;
    final dt = intl.DateFormat('d/M h:mm a', 'ar');
    return Scaffold(
      appBar: const AjilHeader(title: 'الأجهزة'),
      body: list == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView.separated(
                itemCount: list.length,
                separatorBuilder: (_, __) => const Divider(),
                itemBuilder: (_, i) {
                  final d = list[i];
                  final revoked = d['revoked_at'] != null;
                  final stolen = d['stolen_at'] != null;
                  final lostAt = d['lost_at'] == null ? null : DateTime.parse(d['lost_at']);
                  final approved = d['approved'] == true;
                  final last = d['last_sync_at'] == null ? null : DateTime.parse(d['last_sync_at']).toLocal();
                  final stale = last != null && DateTime.now().difference(last).inDays >= 3;
                  return ListTile(
                    tileColor: context.ajil.surface,
                    leading: CircleAvatar(
                      backgroundColor: revoked ? context.ajil.divider : context.ajil.primaryLight,
                      child: Text(d['device_letter'] ?? '?', style: TextStyle(color: context.ajil.primaryDark)),
                    ),
                    title: Text('${d['label'] ?? 'جهاز'}${d['id'] == mine ? ' (هذا الجهاز)' : ''}'),
                    subtitle: Text(
                      stolen
                          ? 'مسروق أو مفقود${lostAt == null ? '' : ' منذ ${formatLostTime(lostAt)}'}'
                          : revoked
                          ? 'ملغى'
                          : !approved
                              ? 'بانتظار الاعتماد'
                              : last == null
                                  ? 'لم يتزامن بعد'
                                  : 'آخر مزامنة: ${dt.format(last)}${stale ? ' — منذ أكثر من 3 أيام' : ''}',
                      style: TextStyle(
                          color: stolen ? context.ajil.debt : stale || !approved ? context.ajil.pendingText : null),
                    ),
                    trailing: stolen
                        ? TextButton.icon(
                            onPressed: () => _review(d['id'] as String),
                            icon: const Icon(Icons.fact_check_outlined, size: 18),
                            label: const Text('مراجعة'),
                          )
                        : revoked
                        ? null
                        : Row(mainAxisSize: MainAxisSize.min, children: [
                            if (!approved)
                              FilledButton(
                                onPressed: () => _act(d['id'], approve: true),
                                style: FilledButton.styleFrom(minimumSize: const Size(70, 40)),
                                child: const Text('اعتماد'),
                              ),
                            if (d['id'] != mine)
                              PopupMenuButton<String>(
                                icon: Icon(Icons.more_vert, color: context.ajil.textMuted),
                                onSelected: (a) => a == 'stolen' ? _report(d) : _act(d['id'], revoke: true),
                                itemBuilder: (_) => [
                                  PopupMenuItem(
                                    value: 'stolen',
                                    child: Text('إبلاغ عن سرقة أو فقد', style: TextStyle(color: context.ajil.debt)),
                                  ),
                                  const PopupMenuItem(value: 'revoke', child: Text('إلغاء الجهاز')),
                                ],
                              ),
                          ]),
                  );
                },
              ),
            ),
    );
  }
}
