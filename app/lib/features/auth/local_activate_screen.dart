import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' as intl;

import '../../core/theme.dart';
import '../../data/remote/remote_api.dart' show PhoneProof;
import '../../state/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/phone_verify.dart';

/// شراء الباقة المحلية «آجِل جوال» (docs/DECISIONS.md §4): يحتاج إنترنت مرة واحدة.
/// رقم البقالة (تحقق عبر واتساب، أو SMS) + كود الوكيل + كلمة مرور البقالة ← ترخيص موقّع يعمل بعدها بلا نت.
/// لا أسعار ولا روابط دفع هنا (سياسة Google Play) — الشراء من الوكيل.
class LocalActivateScreen extends ConsumerStatefulWidget {
  const LocalActivateScreen({super.key});
  @override
  ConsumerState<LocalActivateScreen> createState() => _LocalActivateScreenState();
}

class _LocalActivateScreenState extends ConsumerState<LocalActivateScreen> {
  late final _phone = TextEditingController(text: ref.read(sessionProvider).local?.storePhone ?? '');
  PhoneProof? _proof;
  final _code = TextEditingController();
  final _pw = TextEditingController();
  final _pw2 = TextEditingController();
  bool _busy = false;

  Future<void> _activate() async {
    if (_proof == null) return showError(context, 'x: تحقق من رقم البقالة أولاً');
    if (_code.text.trim().isEmpty) return showError(context, 'x: اكتب كود التفعيل من الوكيل');
    if (_pw.text.length < 8) return showError(context, 'x: كلمة المرور 8 أحرف على الأقل');
    if (_pw.text != _pw2.text) return showError(context, 'x: كلمتا المرور غير متطابقتين');
    setState(() => _busy = true);
    final s = ref.read(sessionProvider);
    // تُؤخذ قبل الانتظار: قبول الترخيص يُحدّث الموجّه فيُعاد بناء هذه الصفحة (mounted = false)،
    // وبدونها تبقى نسخة فارغة من النموذج مفتوحة بلا رسالة نجاح
    final router = GoRouter.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final okColor = context.ajil.primary;
    try {
      await s.activateLocal(phone: _phone.text, proof: _proof!, password: _pw.text, code: _code.text);
      final exp = s.license!.expiresAt.toLocal();
      messenger.showSnackBar(SnackBar(
        content: Text('تم التفعيل — اشتراكك حتى ${intl.DateFormat('d MMMM y', 'ar').format(exp)}'),
        backgroundColor: okColor,
      ));
      if (router.canPop()) router.pop();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: const AjilHeader(title: 'تفعيل «آجِل جوال»'),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          InfoStrip(
            icon: Icons.wifi_rounded,
            bg: context.ajil.primaryLight,
            fg: context.ajil.primaryDark,
            text: 'يحتاج إنترنت مرة واحدة الآن، ثم يعمل بدونه. دفترك يبقى على هذا الجوال ولا يُرفع.',
          ),
          const SizedBox(height: 18),
          PhoneVerifyBox(phone: _phone, purpose: 'register', onChanged: (p) => setState(() => _proof = p)),
          const SizedBox(height: 16),
          TextField(
            controller: _code,
            textDirection: TextDirection.ltr,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(labelText: 'كود التفعيل من الوكيل', hintText: 'XXXX-XXXX-XXXX'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _pw,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'كلمة مرور البقالة',
              helperText: 'تحتاجها لنقل اشتراكك لجوال آخر — احفظها في مكان آمن',
              helperMaxLines: 2,
            ),
          ),
          const SizedBox(height: 12),
          TextField(controller: _pw2, obscureText: true, decoration: const InputDecoration(labelText: 'تأكيد كلمة المرور')),
          const SizedBox(height: 24),
          FilledButton(onPressed: _busy ? null : _activate, child: const Text('تفعيل')),
          const SizedBox(height: 10),
          Text('لا تملك كوداً؟ تواصل مع الوكيل.',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: context.ajil.textMuted)),
        ]),
      );
}
