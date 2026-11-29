import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' as intl;
import 'package:url_launcher/url_launcher.dart';

import '../../core/config.dart';
import '../../core/theme.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';

/// حذف الحساب (للمالك) — متطلب Google Play:
/// السحابية: طلب يراجعه الدعم خلال 30 يوماً (تُمحى البيانات الشخصية ويُقفل الدخول، ويبقى السجل المالي بلا أسماء)
/// المحلية: مسح البقالة من هذا الجوال فوراً، والنسخ على الخادم بطلب للدعم.
class DeleteAccountScreen extends ConsumerStatefulWidget {
  const DeleteAccountScreen({super.key});
  @override
  ConsumerState<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends ConsumerState<DeleteAccountScreen> {
  Map<String, dynamic>? _req;
  bool _loading = true;
  bool _busy = false;
  final _reason = TextEditingController();
  final _confirm = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _reason.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final s = ref.read(sessionProvider);
    if (s.isLocal) {
      setState(() => _loading = false);
      return;
    }
    try {
      final r = await s.api.myDeletionRequest();
      if (mounted) {
        setState(() {
          _req = r;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showError(context, e);
      }
    }
  }

  Future<void> _request() async {
    final s = ref.read(sessionProvider);
    setState(() => _busy = true);
    try {
      await s.api.requestAccountDeletion(_reason.text.trim().isEmpty ? null : _reason.text.trim());
      await _load();
      if (mounted) showOk(context, 'وصل طلبك — سيتواصل معك الدعم للتأكد قبل الحذف');
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancel() async {
    setState(() => _busy = true);
    try {
      await ref.read(sessionProvider).api.cancelAccountDeletion();
      await _load();
      if (mounted) showOk(context, 'أُلغي طلب الحذف');
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _wipeLocal() async {
    final s = ref.read(sessionProvider);
    if (_confirm.text.trim() != s.session!.storeName.trim()) {
      showError(context, 'x: اكتب اسم البقالة كما هو للتأكيد');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('مسح البقالة نهائياً؟'),
        content: const Text('تُمسح كل الزبائن والحركات من هذا الجوال ولا يمكن التراجع. '
            'إن كانت لديك نسخة احتياطية يمكنك استعادتها لاحقاً من «استعادة بقالتي».'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رجوع')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: ctx.ajil.debt),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('مسح نهائياً'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await s.deleteLocalStore();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static const _localLines = [
    'تُمسح البقالة وكل الزبائن والحركات من هذا الجوال فوراً.',
    'النسخ الاحتياطية على خادم آجِل تُحذف بطلب للدعم (واتساب).',
    'نسخ Google Drive في حسابك أنت — احذفها من Drive إن أردت.',
  ];
  static const _cloudLines = [
    'يراجع الدعم طلبك ويتصل بك للتأكد، ثم يُنفَّذ خلال 30 يوماً.',
    'تُمحى أسماء الزبائن وأرقامهم وعناوينهم وملاحظاتهم، وتتوقف روابط الكشف.',
    'يُقفل دخولك ودخول موظفيك وتُلغى كل الأجهزة.',
    'السجل المالي يبقى بلا أسماء ولا أرقام (سجل يُضاف فقط لأغراض المحاسبة).',
    'يمكنك إلغاء الطلب قبل تنفيذه.',
  ];

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final local = s.isLocal;
    final pending = _req?['status'] == 'pending';
    final support = AppConfig.supportWhatsapp;
    return Scaffold(
      appBar: const AjilHeader(title: 'حذف الحساب', titleSize: 19),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.only(bottom: 24), children: [
              SectionCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Text('ماذا يحدث عند الحذف', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  for (final line in local ? _localLines : _cloudLines)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Icon(Icons.circle, size: 6, color: context.ajil.textMuted),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                            child: Text(line, style: TextStyle(fontSize: 13.5, color: context.ajil.text, height: 1.6))),
                      ]),
                    ),
                ]),
              ),
              if (!local && pending)
                InfoStrip(
                  margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  icon: Icons.hourglass_top_rounded,
                  bg: context.ajil.pendingBg,
                  fg: context.ajil.pendingText,
                  text: 'طلب الحذف قيد المراجعة منذ '
                      '${intl.DateFormat('d MMM yyyy', 'ar').format(DateTime.parse(_req!['requested_at'] as String).toLocal())}',
                  action: ('إلغاء الطلب', _busy ? () {} : _cancel),
                ),
              if (!local && !pending)
                SectionCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if (_req?['status'] == 'rejected')
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Text('طلبك السابق رُفض: ${_req!['note'] ?? ''}',
                            style: TextStyle(fontSize: 13, color: context.ajil.debt)),
                      ),
                    LabeledField(
                      label: 'السبب (اختياري)',
                      child: TextField(controller: _reason, maxLines: 2, maxLength: 500),
                    ),
                    const SizedBox(height: 8),
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: context.ajil.debt),
                      onPressed: _busy || !s.online ? null : _request,
                      child: Text(s.online ? 'أرسل طلب حذف الحساب' : 'يحتاج اتصالاً بالإنترنت'),
                    ),
                  ]),
                ),
              if (local)
                SectionCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    LabeledField(
                      label: 'للتأكيد اكتب اسم البقالة: ${s.session!.storeName}',
                      child: TextField(controller: _confirm),
                    ),
                    const SizedBox(height: 10),
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: context.ajil.debt),
                      onPressed: _busy ? null : _wipeLocal,
                      child: const Text('مسح البقالة من هذا الجوال'),
                    ),
                  ]),
                ),
              if (support.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: OutlinedButton.icon(
                    onPressed: () => launchUrl(
                        Uri.parse('https://wa.me/$support?text=${Uri.encodeComponent('أريد حذف حساب بقالتي وبياناتها من خادم آجِل')}'),
                        mode: LaunchMode.externalApplication),
                    icon: const Icon(Icons.support_agent_outlined),
                    label: const Text('تواصل مع الدعم بخصوص الحذف'),
                  ),
                ),
            ]),
    );
  }
}
