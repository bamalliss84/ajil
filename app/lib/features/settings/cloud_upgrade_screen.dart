import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' as intl;

import '../../core/theme.dart';
import '../../data/remote/remote_api.dart' show PhoneProof;
import '../../state/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/phone_verify.dart';

/// «الترقية لسحابية» من «آجِل جوال» أو من التجربة: الدفتر كله يُرفع للخادم بالمزامنة العادية،
/// ثم يعمل التطبيق كالبقالة السحابية (موظفون، فروع، أجهزة، صفحة الويب). لا يُمسح شيء من الجوال.
///   • البقالة المفعّلة: كلمة مرور البقالة + كود باقة سحابية (أو فعّلها الدعم فيُترك الكود).
///   • التجربة: التحقق من الرقم + كود باقة سحابية + كلمة مرور جديدة للبقالة.
/// لا أسعار هنا — الكود من الوكيل أو الدعم.
class CloudUpgradeScreen extends ConsumerStatefulWidget {
  const CloudUpgradeScreen({super.key});
  @override
  ConsumerState<CloudUpgradeScreen> createState() => _CloudUpgradeScreenState();
}

class _CloudUpgradeScreenState extends ConsumerState<CloudUpgradeScreen> {
  late final _phone = TextEditingController(text: ref.read(sessionProvider).local?.storePhone ?? '');
  PhoneProof? _proof;
  final _code = TextEditingController();
  final _pw = TextEditingController();
  final _pw2 = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_phone, _code, _pw, _pw2]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _upgrade({required bool registered}) async {
    final s = ref.read(sessionProvider);
    if (!registered) {
      if (_proof == null) return showError(context, 'x: تحقق من رقم البقالة أولاً');
      if (_code.text.trim().isEmpty) return showError(context, 'x: اكتب كود الباقة السحابية من الوكيل');
      if (_pw.text.length < 8) return showError(context, 'x: كلمة المرور 8 أحرف على الأقل');
      if (_pw.text != _pw2.text) return showError(context, 'x: كلمتا المرور غير متطابقتين');
    } else {
      if (_pw.text.isEmpty) return showError(context, 'x: اكتب كلمة مرور البقالة');
      if (!s.cloudReady && _code.text.trim().isEmpty) {
        return showError(context, 'x: اكتب كود الباقة السحابية — أو اطلب من الدعم تفعيلها لبقالتك');
      }
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('الترقية لسحابية'),
        content: const Text('سيُرفع دفترك كله (الزبائن والحركات والوعود) إلى خادم آجِل، وبعدها تدخل بكلمة مرور '
            'البقالة من أي جوال أو من صفحة الويب. لا يُمسح شيء من هذا الجوال.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('ترقية الآن')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    // تُؤخذ قبل الانتظار: التحويل يغيّر الجلسة فيُعاد بناء الموجّه
    final router = GoRouter.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final okColor = context.ajil.primary;
    try {
      final up = registered
          ? await s.upgradeToCloud(password: _pw.text, code: _code.text)
          : await s.activateCloudFromTrial(phone: _phone.text, proof: _proof!, password: _pw.text, code: _code.text);
      final exp = DateTime.tryParse('${up['expires_at']}')?.toLocal();
      messenger.showSnackBar(SnackBar(
        duration: const Duration(seconds: 6),
        content: Text('صارت بقالتك على باقة «${up['plan_name'] ?? 'سحابية'}»'
            '${exp == null ? '' : ' حتى ${intl.DateFormat('d MMMM y', 'ar').format(exp)}'} — جارٍ رفع دفترك'),
        backgroundColor: okColor,
      ));
      router.go('/');
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final t = context.ajil;
    if (!s.isLocal) {
      return const Scaffold(
        appBar: AjilHeader(title: 'الترقية لسحابية'),
        body: Center(child: Text('بقالتك سحابية')),
      );
    }
    final registered = s.license != null || s.cloudReady;
    return Scaffold(
      appBar: const AjilHeader(title: 'الترقية لسحابية'),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        if (s.cloudReady)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: InfoStrip(
              icon: Icons.cloud_done_outlined,
              bg: t.paidBg,
              fg: t.paidDark,
              text: 'تم تفعيل باقة سحابية لبقالتك — اكتب كلمة مرور البقالة لرفع دفترك وإكمال الترقية.',
            ),
          ),
        SectionCard(
          margin: EdgeInsets.zero,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('ماذا يحدث عند الترقية؟', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            for (final line in const [
              'يُرفع دفترك كله للسحابة: الزبائن والحركات والوعود، بأرصدتها كما هي.',
              'تضيف موظفين وفروعاً وأجهزة حسب باقتك، وتفتح دفترك من صفحة الويب.',
              'يبقى التطبيق يعمل بدون إنترنت، ويتزامن متى توفّر.',
              'الدخول من جوال آخر برقم البقالة وكلمة مرورها — احفظها.',
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Padding(padding: const EdgeInsets.only(top: 3), child: Icon(Icons.check_rounded, size: 16, color: t.paid)),
                  const SizedBox(width: 6),
                  Expanded(child: Text(line, style: TextStyle(fontSize: 13.5, height: 1.55, color: t.text))),
                ]),
              ),
          ]),
        ),
        const SizedBox(height: 18),
        if (!registered) ...[
          PhoneVerifyBox(phone: _phone, purpose: 'register', onChanged: (p) => setState(() => _proof = p)),
          const SizedBox(height: 16),
        ],
        if (!s.cloudReady) ...[
          TextField(
            controller: _code,
            textDirection: TextDirection.ltr,
            textCapitalization: TextCapitalization.characters,
            decoration: InputDecoration(
              labelText: 'كود الباقة السحابية',
              hintText: 'XXXX-XXXX-XXXX',
              helperText: registered ? 'من الوكيل أو الدعم. فعّلها لك الدعم مباشرة؟ اتركه فارغاً' : 'من الوكيل أو الدعم',
              helperMaxLines: 2,
            ),
          ),
          const SizedBox(height: 12),
        ],
        TextField(
          controller: _pw,
          obscureText: true,
          decoration: InputDecoration(
            labelText: registered ? 'كلمة مرور البقالة' : 'كلمة مرور جديدة للبقالة',
            helperText: registered
                ? 'التي وضعتها عند تفعيل «آجِل جوال»'
                : 'تدخل بها من أي جوال أو من صفحة الويب — احفظها في مكان آمن',
            helperMaxLines: 2,
          ),
        ),
        if (!registered) ...[
          const SizedBox(height: 12),
          TextField(controller: _pw2, obscureText: true, decoration: const InputDecoration(labelText: 'تأكيد كلمة المرور')),
        ],
        const SizedBox(height: 24),
        FilledButton.icon(
          onPressed: _busy || s.licenseRevoked ? null : () => _upgrade(registered: registered),
          icon: _busy
              ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.4, color: t.surface))
              : const Icon(Icons.cloud_upload_outlined),
          label: Text(_busy ? 'جارٍ الترقية…' : 'ترقية لسحابية'),
        ),
        const SizedBox(height: 10),
        Text(
          s.licenseRevoked
              ? 'هذا الجوال موقوف — الترقية من الجوال الذي يحمل الاشتراك.'
              : 'لا تملك كوداً؟ من «الباقات والترقية» اطلب الباقة من الدعم.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: t.textMuted),
        ),
      ]),
    );
  }
}
