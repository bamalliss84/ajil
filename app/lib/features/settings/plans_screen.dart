import 'package:ajil_core/ajil_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' as intl;
import 'package:url_launcher/url_launcher.dart';

import '../../core/config.dart';
import '../../core/theme.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';
import 'settings_screen.dart' show redeemCodeUi;

/// «الباقات والترقية»: كل باقة بحدودها ومميزاتها — **بلا أسعار** (الأسعار عند الوكيل والدعم فقط).
/// الاشتراك: «اطلب هذه الباقة» يفتح واتساب الدعم برسالة جاهزة (المالك يضغط «إرسال» بنفسه)،
/// ثم يفعّلها الدعم من لوحة الإدارة أو يعطيه كوداً ← «عندي كود».
class PlansScreen extends ConsumerStatefulWidget {
  const PlansScreen({super.key});
  @override
  ConsumerState<PlansScreen> createState() => _PlansScreenState();
}

class _PlansScreenState extends ConsumerState<PlansScreen> {
  List<PlanInfo> _plans = PlanCatalog.plans;
  Map<String, dynamic>? _upcoming;

  @override
  void initState() {
    super.initState();
    _loadLimits();
  }

  /// السحابية: الحدود من الخادم إن توفّر الاتصال، وإلا الافتراضية
  Future<void> _loadLimits() async {
    final s = ref.read(sessionProvider);
    if (s.isLocal) return;
    try {
      final rows = await s.api.plans();
      final up = await s.api.upcomingSubscription(s.session!.storeId);
      if (mounted) {
        setState(() {
          _plans = PlanCatalog.withServerLimits(rows);
          _upcoming = up;
        });
      }
    } catch (_) {}
  }

  Future<void> _request(PlanInfo p) async {
    final w = ref.read(sessionProvider).session!;
    final text = 'السلام عليكم، أريد الاشتراك في باقة «${p.nameAr}» في آجِل.\n'
        'البقالة: ${w.storeName}\nالرقم: ${w.storePhone}';
    final ok = await launchUrl(
      Uri.parse('https://wa.me/${AppConfig.supportWhatsapp}?text=${Uri.encodeComponent(text)}'),
      mode: LaunchMode.externalApplication,
    );
    if (!ok && mounted) showError(context, 'x: تعذّر فتح واتساب');
  }

  static String _date(Object? iso) =>
      iso == null ? '—' : intl.DateFormat('d MMMM y', 'ar').format(DateTime.parse(iso as String).toLocal());

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final w = s.session!;
    final t = context.ajil;
    final current = s.subscription?['plan_code'] as String?;
    final expired = s.subscriptionExpired;
    final offered = PlanCatalog.offeredFor(current, isCloudStore: !w.local, from: _plans);
    final hasSupport = AppConfig.supportWhatsapp.isNotEmpty;
    final localUnlicensed = w.local && s.license == null;

    return Scaffold(
      appBar: const AjilHeader(title: 'الباقات والترقية', titleSize: 19),
      body: ListView(padding: const EdgeInsets.only(bottom: 28), children: [
        if (s.cloudReady)
          InfoStrip(
            margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            icon: Icons.cloud_done_outlined,
            bg: t.paidBg,
            fg: t.paidDark,
            text: 'تم تفعيل باقة سحابية لبقالتك — أكمل الترقية لرفع دفترك.',
            action: ('أكمل', () => context.push('/settings/cloud-upgrade')),
          ),
        if (current == 'trial' || expired)
          InfoStrip(
            margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            icon: expired ? Icons.lock_clock_outlined : Icons.hourglass_top_rounded,
            bg: expired ? t.debtBg : t.infoBg,
            fg: expired ? t.debtText : t.infoText,
            text: expired
                ? 'انتهى اشتراكك — البيانات للقراءة فقط. اختر باقة لتكمل التسجيل.'
                : 'أنت في التجربة المجانية بكل المميزات حتى ${_date(s.subscription?['expires_at'])}. اختر باقتك قبل انتهائها.',
          ),
        SectionCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('كيف تشترك في باقة؟', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            for (final (i, line) in [
              'اختر الباقة المناسبة واضغط «اطلب هذه الباقة» — يفتح واتساب برسالة جاهزة للدعم.',
              'ادفع للوكيل أو للدعم، وسيُرسل لك كود التفعيل أو يفعّلها لك مباشرة.',
              localUnlicensed ? 'اضغط «تفعيل بكود» واكتب الكود مع رقم بقالتك.' : 'اضغط «عندي كود» واكتب الكود — تتفعّل الباقة فوراً.',
            ].indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(
                    width: 22,
                    height: 22,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: t.primaryLight, shape: BoxShape.circle),
                    child: Text('${i + 1}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: t.primaryDark)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(line, style: TextStyle(fontSize: 13.5, height: 1.6, color: t.text))),
                ]),
              ),
            if (w.isOwner) ...[
              const SizedBox(height: 6),
              OutlinedButton.icon(
                onPressed: () async {
                  if (localUnlicensed) {
                    context.push('/activate');
                    return;
                  }
                  await redeemCodeUi(context, ref);
                  await _loadLimits();
                },
                icon: const Icon(Icons.vpn_key_outlined),
                label: Text(localUnlicensed ? 'تفعيل بكود' : 'عندي كود'),
              ),
            ],
          ]),
        ),
        for (final p in offered)
          _PlanCard(
            plan: p,
            isCurrent: p.code == current && !expired,
            startsOn: _upcoming?['plan_code'] == p.code ? _date(_upcoming!['starts_at']) : null,
            note: w.local && p.isCloud
                ? 'عند الترقية يُرفع دفترك كما هو للسحابة. عندك كود؟ «الترقية لسحابية». اشتريت عبر الدعم؟ يُخصم ما بقي من اشتراكك.'
                : null,
            onUpgrade: w.local && p.isCloud && w.isOwner && !s.licenseRevoked
                ? () => context.push('/settings/cloud-upgrade')
                : null,
            onRequest: w.isOwner && hasSupport && !(p.code == current && !expired) && _upcoming?['plan_code'] != p.code
                ? () => _request(p)
                : null,
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
          child: Text(
            hasSupport
                ? 'الأسعار عند الوكيل أو الدعم. تحتاج فرعاً أو مستخدماً أو جهازاً زيادة فقط؟ اطلب «إضافة» بدل تغيير الباقة.'
                : 'الأسعار والاشتراك عند الوكيل. تحتاج فرعاً أو مستخدماً أو جهازاً زيادة فقط؟ اطلب «إضافة» بدل تغيير الباقة.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, color: t.textMuted, height: 1.6),
          ),
        ),
      ]),
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard(
      {required this.plan, required this.isCurrent, this.startsOn, this.note, this.onRequest, this.onUpgrade});
  final PlanInfo plan;
  final VoidCallback? onUpgrade;
  final String? startsOn;
  final bool isCurrent;
  final String? note;
  final VoidCallback? onRequest;

  @override
  Widget build(BuildContext context) {
    final t = context.ajil;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: isCurrent ? t.primary : t.border, width: isCurrent ? 2 : 1),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(plan.isCloud ? Icons.cloud_done_outlined : Icons.phone_android_rounded, color: t.primaryDark),
          const SizedBox(width: 8),
          Expanded(child: Text(plan.nameAr, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
          if (isCurrent || startsOn != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: t.paidBg, borderRadius: BorderRadius.circular(20), border: Border.all(color: t.paidBorder)),
              child: Text(isCurrent ? 'باقتك الحالية' : 'تبدأ $startsOn', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: t.paidDark)),
            ),
        ]),
        const SizedBox(height: 4),
        Text(plan.tagline, style: TextStyle(fontSize: 13, color: t.textMuted)),
        const SizedBox(height: 10),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final (icon, label) in [
            (Icons.store_outlined, plan.branchesLabel),
            (Icons.person_outline, plan.usersLabel),
            (Icons.smartphone_outlined, plan.devicesLabel),
          ])
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(color: t.primaryLight, borderRadius: BorderRadius.circular(20)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 15, color: t.primaryDark),
                const SizedBox(width: 4),
                Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: t.primaryDark)),
              ]),
            ),
        ]),
        const SizedBox(height: 10),
        for (final f in plan.features)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(padding: const EdgeInsets.only(top: 3), child: Icon(Icons.check_rounded, size: 16, color: t.paid)),
              const SizedBox(width: 6),
              Expanded(child: Text(f, style: TextStyle(fontSize: 13.5, height: 1.5, color: t.text))),
            ]),
          ),
        if (note != null) ...[
          const SizedBox(height: 4),
          Text(note!, style: TextStyle(fontSize: 12.5, color: t.textMuted, height: 1.5)),
        ],
        if (onRequest != null) ...[
          const SizedBox(height: 10),
          FilledButton.icon(onPressed: onRequest, icon: const Icon(Icons.chat_rounded), label: const Text('اطلب هذه الباقة')),
        ],
        if (onUpgrade != null) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
              onPressed: onUpgrade, icon: const Icon(Icons.cloud_upload_outlined), label: const Text('الترقية لسحابية')),
        ],
      ]),
    );
  }
}
