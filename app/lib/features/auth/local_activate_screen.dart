import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' as intl;

import '../../core/theme.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';

/// شراء الباقة المحلية «آجِل جوال» (docs/DECISIONS.md §4): يحتاج إنترنت مرة واحدة.
/// رقم البقالة (رمز تحقق) + كود الوكيل + كلمة مرور البقالة ← ترخيص موقّع يعمل بعدها بلا نت.
/// لا أسعار ولا روابط دفع هنا (سياسة Google Play) — الشراء من الوكيل.
class LocalActivateScreen extends ConsumerStatefulWidget {
  const LocalActivateScreen({super.key});
  @override
  ConsumerState<LocalActivateScreen> createState() => _LocalActivateScreenState();
}

class _LocalActivateScreenState extends ConsumerState<LocalActivateScreen> {
  late final _phone = TextEditingController(text: ref.read(sessionProvider).local?.storePhone ?? '');
  final _otp = TextEditingController();
  final _code = TextEditingController();
  final _pw = TextEditingController();
  final _pw2 = TextEditingController();
  bool _busy = false;
  bool _sent = false;

  Future<void> _send() async {
    setState(() => _busy = true);
    try {
      final dev = await ref.read(sessionProvider).sendActivationOtp(_phone.text);
      setState(() => _sent = true);
      if (dev != null) _otp.text = dev; // بيئة التطوير فقط
      if (mounted) showOk(context, 'أُرسل رمز التحقق إلى ${_phone.text}');
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _activate() async {
    if (_code.text.trim().isEmpty || _otp.text.trim().isEmpty) {
      return showError(context, 'x: اكتب رمز التحقق وكود الوكيل');
    }
    if (_pw.text.length < 8) return showError(context, 'x: كلمة المرور 8 أحرف على الأقل');
    if (_pw.text != _pw2.text) return showError(context, 'x: كلمتا المرور غير متطابقتين');
    setState(() => _busy = true);
    final s = ref.read(sessionProvider);
    try {
      await s.activateLocal(phone: _phone.text, otp: _otp.text, password: _pw.text, code: _code.text);
      if (!mounted) return;
      final exp = s.license!.expiresAt.toLocal();
      showOk(context, 'تم التفعيل — اشتراكك حتى ${intl.DateFormat('d MMMM y', 'ar').format(exp)}');
      context.pop();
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
          TextField(
            controller: _phone,
            enabled: !_sent,
            keyboardType: TextInputType.phone,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(labelText: 'رقم جوال البقالة'),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: LinkText(_sent ? 'إعادة إرسال الرمز' : 'أرسل رمز التحقق', onTap: _busy ? null : _send),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _otp,
            keyboardType: TextInputType.number,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(labelText: 'رمز التحقق'),
          ),
          const SizedBox(height: 12),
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
