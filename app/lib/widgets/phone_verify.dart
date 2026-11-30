import 'dart:async';

import 'package:ajil_core/ajil_core.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/config.dart';
import '../data/remote/remote_api.dart';
import '../core/theme.dart';
import '../state/providers.dart';
import 'common.dart';

/// رقم الجوال + «تحقق عبر واتساب»: يفتح واتساب برسالة جاهزة إلى رقم المنصة، والعميل يضغط «إرسال» بنفسه،
/// ثم ينتظر هنا حتى يؤكد الخادم وصول الرسالة. «رمز SMS» بديل عند تعذّر واتساب.
/// [onChanged] يُستدعى بالإثبات (أو null إن أُلغي/تغيّر الرقم).
class PhoneVerifyBox extends ConsumerStatefulWidget {
  const PhoneVerifyBox({
    super.key,
    required this.phone,
    required this.purpose,
    required this.onChanged,
    this.label = 'رقم جوال البقالة',
    this.allowSms = true,
  });

  final TextEditingController phone;
  final String purpose; // register | reset_owner | transfer
  final ValueChanged<PhoneProof?> onChanged;
  final String label;

  /// الاسترجاع عبر واتساب فقط (لا رمز SMS له)
  final bool allowSms;

  @override
  ConsumerState<PhoneVerifyBox> createState() => _PhoneVerifyBoxState();
}

enum _Mode { idle, waiting, verified, sms }

class _PhoneVerifyBoxState extends ConsumerState<PhoneVerifyBox> {
  _Mode _mode = _Mode.idle;
  bool _busy = false;
  WaRequest? _req;
  Timer? _poll;
  final _otp = TextEditingController();

  @override
  void dispose() {
    _poll?.cancel();
    _otp.dispose();
    super.dispose();
  }

  String get _phone => Identity.normalizePhone(widget.phone.text, countryCode: AppConfig.countryCode);

  Future<void> _startWhatsapp() async {
    setState(() => _busy = true);
    try {
      final r = await ref.read(sessionProvider).api.waStart(_phone, widget.purpose);
      setState(() {
        _req = r;
        _mode = _Mode.waiting;
      });
      await _openWhatsapp();
      _poll?.cancel();
      _poll = Timer.periodic(const Duration(seconds: 3), (_) => _check());
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openWhatsapp() async {
    final r = _req;
    if (r == null) return;
    final ok = await launchUrl(Uri.parse(r.link), mode: LaunchMode.externalApplication);
    if (!ok && mounted) showError(context, 'x: تعذّر فتح واتساب — أرسل الرسالة يدوياً أو استخدم رمز SMS');
  }

  Future<void> _check() async {
    final r = _req;
    if (r == null || _mode != _Mode.waiting) return;
    try {
      final st = await ref.read(sessionProvider).api.waStatus(r.id, r.secret);
      if (!mounted) return;
      if (st == 'verified') {
        _poll?.cancel();
        setState(() => _mode = _Mode.verified);
        widget.onChanged(PhoneProof.whatsapp(r.id, r.secret));
      } else if (st == 'expired' || st == 'consumed') {
        _poll?.cancel();
        setState(() => _mode = _Mode.idle);
        showError(context, 'x: انتهت مهلة التحقق — اضغط «تحقق عبر واتساب» من جديد');
      }
    } catch (_) {
      // انقطاع مؤقت: نحاول في الدورة التالية
    }
  }

  Future<void> _sendSms() async {
    setState(() => _busy = true);
    try {
      final purpose = widget.purpose == 'transfer' ? 'reset_owner' : widget.purpose;
      final dev = await ref.read(sessionProvider).api.sendOtp(_phone, purpose);
      if (dev != null && kDebugMode) {
        _otp.text = dev;
        widget.onChanged(PhoneProof.otp(dev));
      }
      if (mounted) showOk(context, 'أُرسل الرمز برسالة SMS');
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _reset() {
    _poll?.cancel();
    _otp.clear();
    setState(() {
      _mode = _Mode.idle;
      _req = null;
    });
    widget.onChanged(null);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.ajil;
    final locked = _mode != _Mode.idle;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(
        controller: widget.phone,
        enabled: !locked,
        keyboardType: TextInputType.phone,
        textDirection: TextDirection.ltr,
        decoration: InputDecoration(labelText: widget.label),
      ),
      const SizedBox(height: 10),
      switch (_mode) {
        _Mode.idle => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FilledButton.icon(
              onPressed: _busy ? null : _startWhatsapp,
              icon: const Icon(Icons.chat_rounded),
              label: const Text('تحقق عبر واتساب'),
            ),
            const SizedBox(height: 6),
            Text('يفتح واتساب برسالة جاهزة — اضغط «إرسال» فقط، ونكمل تلقائياً.',
                textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: t.textMuted)),
            const SizedBox(height: 4),
            if (widget.allowSms)
            Center(
              child: LinkText('واتساب لا يعمل؟ استخدم رمز SMS',
                  onTap: _busy ? null : () => setState(() => _mode = _Mode.sms), size: 13.5),
            ),
          ]),
        _Mode.waiting => SectionCard(
            margin: EdgeInsets.zero,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.4, color: t.primary)),
                const SizedBox(width: 10),
                const Expanded(child: Text('بانتظار رسالتك في واتساب…', style: TextStyle(fontWeight: FontWeight.w700))),
              ]),
              const SizedBox(height: 10),
              Text('أرسل هذه الرسالة من رقم ${widget.phone.text} إلى رقم آجِل:', style: TextStyle(fontSize: 13, color: t.textMuted)),
              const SizedBox(height: 6),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text('+${_req?.number ?? ''}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 14)),
              ),
              Container(
                margin: const EdgeInsets.only(top: 6),
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(color: t.primaryLight, borderRadius: BorderRadius.circular(10)),
                child: Text(_req?.text ?? '',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: t.primaryDark)),
              ),
              if (kDebugMode)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('تطوير: scripts\\wa-simulate.ps1 -From ${widget.phone.text}',
                      textDirection: TextDirection.ltr, style: TextStyle(fontSize: 11.5, color: t.textSoft)),
                ),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: OutlinedButton(onPressed: _openWhatsapp, child: const Text('افتح واتساب مرة أخرى'))),
                const SizedBox(width: 8),
                TextButton(onPressed: _reset, child: const Text('إلغاء')),
              ]),
            ]),
          ),
        _Mode.verified => Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: t.paidBg, borderRadius: BorderRadius.circular(12), border: Border.all(color: t.paidBorder)),
            child: Row(children: [
              Icon(Icons.verified_rounded, color: t.paidDark),
              const SizedBox(width: 8),
              Expanded(child: Text('تم التحقق من رقمك عبر واتساب', style: TextStyle(color: t.paidDark, fontWeight: FontWeight.w700))),
              LinkText('تغيير الرقم', onTap: _reset, size: 13),
            ]),
          ),
        _Mode.sms => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _otp,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(labelText: 'رمز SMS (6 أرقام)', counterText: ''),
                  onChanged: (v) => widget.onChanged(v.trim().length == 6 ? PhoneProof.otp(v.trim()) : null),
                ),
              ),
              const SizedBox(width: 8),
              // الثيم يجعل الأزرار بعرض كامل (Size.fromHeight) — داخل Row يجب عرض محدود وإلا لا تُرسم النافذة
              OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 54)),
                onPressed: _busy ? null : _sendSms,
                child: const Text('أرسل الرمز'),
              ),
            ]),
            Center(child: LinkText('الرجوع إلى واتساب', onTap: _reset, size: 13.5)),
          ]),
      },
    ]);
  }
}
