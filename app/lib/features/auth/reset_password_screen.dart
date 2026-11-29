import 'package:ajil_core/ajil_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../data/remote/remote_api.dart' show PhoneProof;
import '../../state/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/phone_verify.dart';

/// استعادة كلمة مرور المالك بالتحقق عبر واتساب (أو SMS). الموظف يطلبها من المالك.
class ResetPasswordScreen extends ConsumerStatefulWidget {
  const ResetPasswordScreen({super.key});
  @override
  ConsumerState<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends ConsumerState<ResetPasswordScreen> {
  final _phone = TextEditingController();
  PhoneProof? _proof;
  final _password = TextEditingController();
  bool _busy = false;

  Future<void> _run(Future<void> Function() f) async {
    setState(() => _busy = true);
    try {
      await f();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final api = ref.read(sessionProvider).api;
    return Scaffold(
      appBar: const AjilHeader(title: 'استعادة كلمة المرور'),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Text(
            'للمالك فقط. إذا كنت موظفاً اطلب من المالك إعادة تعيين كلمة مرورك.\n\n'
            'لحماية بقالتك من سارق الشريحة، تحتاج الاستعادة موافقة الدعم أولاً: تواصل مع الوكيل أو الدعم، '
            'وبعد موافقتهم تحقق هنا عبر واتساب واختر كلمة جديدة.',
            style: TextStyle(color: context.ajil.textMuted)),
        const SizedBox(height: 16),
        PhoneVerifyBox(phone: _phone, purpose: 'reset_owner', onChanged: (p) => setState(() => _proof = p)),
        const SizedBox(height: 16),
        if (_proof != null) ...[
          TextField(
            controller: _password,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'كلمة المرور الجديدة', helperText: '8 أحرف على الأقل'),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _busy
                ? null
                : () => _run(() async {
                      await api.resetOwnerPassword(Identity.normalizePhone(_phone.text), _proof!, _password.text);
                      if (!context.mounted) return;
                      showOk(context, 'تم تغيير كلمة المرور — سجّل الدخول');
                      context.go('/login');
                    }),
            child: const Text('حفظ كلمة المرور'),
          ),
        ],
      ]),
    );
  }
}
