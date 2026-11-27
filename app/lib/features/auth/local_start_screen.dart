import 'package:ajil_core/ajil_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';

/// إنشاء بقالة على الجوال بدون إنترنت (docs/DECISIONS.md §3): الاسم ورقم البقالة ثم رمز PIN.
/// لا حساب على الخادم؛ تجربة 30 يوماً ثم «قراءة فقط» حتى الاشتراك.
class LocalStartScreen extends ConsumerStatefulWidget {
  const LocalStartScreen({super.key});
  @override
  ConsumerState<LocalStartScreen> createState() => _LocalStartScreenState();
}

class _LocalStartScreenState extends ConsumerState<LocalStartScreen> {
  final _store = TextEditingController();
  final _phone = TextEditingController();
  final _owner = TextEditingController();
  final _email = TextEditingController();
  String _currency = 'YER';
  bool _busy = false;

  Future<void> _create() async {
    if (_store.text.trim().isEmpty || _owner.text.trim().isEmpty || _phone.text.trim().isEmpty) {
      return showError(context, 'x: اكتب اسم البقالة ورقمها واسمك');
    }
    setState(() => _busy = true);
    try {
      await ref.read(sessionProvider).createLocalStore(
            storeName: _store.text,
            storePhone: _phone.text,
            ownerName: _owner.text,
            currency: _currency,
            googleEmail: _email.text,
          );
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: const AjilHeader(title: 'ابدأ دفترك'),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          InfoStrip(
            icon: Icons.wifi_off_rounded,
            bg: context.ajil.primaryLight,
            fg: context.ajil.primaryDark,
            text: 'بدون إنترنت وبدون حساب: دفترك على هذا الجوال، مجاناً 30 يوماً.',
          ),
          const SizedBox(height: 18),
          TextField(controller: _store, decoration: const InputDecoration(labelText: 'اسم البقالة')),
          const SizedBox(height: 12),
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(labelText: 'رقم جوال البقالة', helperText: 'يظهر في الإشعارات وكشوف الزبائن'),
          ),
          const SizedBox(height: 12),
          TextField(controller: _owner, decoration: const InputDecoration(labelText: 'اسمك')),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: _currency,
            decoration: const InputDecoration(labelText: 'العملة الأساسية'),
            items: [for (final c in Currency.all) DropdownMenuItem(value: c.code, child: Text(c.nameAr))],
            onChanged: (v) => setState(() => _currency = v!),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(
              labelText: 'بريد Google (اختياري)',
              helperText: 'لحفظ نسخة من دفترك في Google Drive — يمكنك إضافته لاحقاً',
              helperMaxLines: 2,
            ),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _busy ? null : _create,
            child: const Text('ابدأ الآن — تجربة 30 يوماً مجاناً'),
          ),
          const SizedBox(height: 8),
          Text('بعدها تختار رمز PIN لفتح التطبيق.',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: context.ajil.textMuted)),
          const SizedBox(height: 24),
          Center(
            child: LinkText('عندك فروع أو موظفون؟ أنشئ حساباً سحابياً (يحتاج إنترنت)',
                onTap: () => context.pushReplacement('/register')),
          ),
          const SizedBox(height: 12),
          Center(
            child: LinkText('عندك دفتر على جوال آخر؟ استعادة بقالتي', onTap: () => context.pushReplacement('/restore')),
          ),
        ]),
      );
}

