import 'package:ajil_core/ajil_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' as intl;
import 'package:url_launcher/url_launcher.dart';

import '../../core/config.dart';
import '../../core/theme.dart';
import '../backup/backup_actions.dart';
import 'theme_screen.dart' show Swatch;
import '../../state/providers.dart';
import '../../widgets/common.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sessionProvider);
    final w = s.session!;
    final sub = s.subscription;
    final plan = (sub?['plans'] as Map?)?['name_ar'] ?? sub?['plan_code'] ?? '—';
    final exp = sub?['expires_at'] == null ? null : DateTime.parse(sub!['expires_at']).toLocal();
    final f = ref.watch(moneyFormatProvider);

    return Scaffold(
      appBar: AjilHeader(
        title: 'الإعدادات',
        titleSize: 22,
        showLeading: false,
        subtitle: w.local
            ? '${w.storeName} · ${w.displayName} · على هذا الجوال'
            : '${w.storeName} · ${w.branch.name} · ${w.displayName}${w.isOwner ? ' (المالك)' : ''}',
      ),
      bottomNavigationBar: const AjilNavBar(index: 3),
      body: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
        SectionCard(
          child: Row(children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: context.ajil.primaryLight, borderRadius: BorderRadius.circular(12)),
              child: Icon(Icons.workspace_premium_outlined, color: context.ajil.primaryDark),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('الباقة: $plan', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                if (exp != null)
                  Text(
                      s.isLocal && !s.subscriptionExpired
                          ? 'بقي ${s.localDaysLeft} يوماً · تنتهي ${intl.DateFormat('d MMMM y', 'ar').format(exp)}'
                          : '${s.subscriptionExpired ? 'انتهت' : 'تنتهي'}: ${intl.DateFormat('d MMMM y', 'ar').format(exp)}',
                      style: TextStyle(fontSize: 13, color: s.subscriptionExpired ? context.ajil.debt : context.ajil.textMuted)),
                if (s.isLocal)
                  Text(
                      s.licenseRevoked
                          ? 'هذا الجوال موقوف — للقراءة فقط'
                          : s.license != null
                              ? 'على هذا الجوال فقط · التجديد بكود من الوكيل'
                              : 'بدون إنترنت — للاشتراك اشترِ كوداً من الوكيل',
                      style: TextStyle(fontSize: 12.5, color: context.ajil.textMuted)),
              ]),
            ),
            if (w.isOwner && !w.local)
              LinkText('تفعيل بكود', onTap: () => redeemCodeUi(context, ref), size: 14, weight: FontWeight.w500),
            // المحلية: الشراء الأول بشاشة التفعيل (رقم + كلمة مرور)، والتجديد بكود فقط
            if (w.local && s.license == null)
              LinkText('تفعيل', onTap: () => context.push('/activate'), size: 14, weight: FontWeight.w500),
            if (w.local && s.license != null && !s.licenseRevoked)
              LinkText('تجديد بكود', onTap: () => redeemCodeUi(context, ref), size: 14, weight: FontWeight.w500),
          ]),
        ),
        if (!w.local) const _PlanUsage(),
        if (!w.local) const _UpcomingPlan(),
        if (w.isOwner)
          _group(context, [
            _tile(context, Icons.layers_outlined, 'الباقات والترقية', () => context.push('/settings/plans')),
            if (w.local && !s.licenseRevoked)
              _tile(context, Icons.cloud_upload_outlined,
                  s.cloudReady ? 'أكمل الترقية لسحابية' : 'الترقية لسحابية', () => context.push('/settings/cloud-upgrade'),
                  trailing: s.cloudReady ? 'مفعّلة' : null, color: s.cloudReady ? context.ajil.primaryDark : null),
          ]),
        if (w.local)
          _group(context, [
            _tile(context, Icons.backup_outlined, 'نسخ احتياطي الآن', () => backupNowUi(context, ref),
                trailing: s.lastBackupAt == null
                    ? 'لا توجد'
                    : intl.DateFormat('d MMM، h:mm a', 'ar').format(s.lastBackupAt!.toLocal())),
            _tile(context, Icons.send_to_mobile_outlined, 'أرسل نسخة لنفسك (واتساب)', () => shareBackupUi(context, ref)),
            _tile(
                context,
                Icons.add_to_drive_rounded,
                s.driveEmail == null
                    ? 'ربط Google Drive (نسخة يومية تلقائية)'
                    : s.driveNeedsReconnect
                        ? 'Google Drive متوقف — اضغط لربطه من جديد'
                        : 'Google Drive: ${s.driveEmail}',
                () => driveUi(context, ref),
                color: s.driveNeedsReconnect ? context.ajil.debt : null,
                trailing: s.driveNeedsReconnect
                    ? 'اربطه'
                    : s.driveEmail == null || s.lastDriveAt == null
                        ? null
                        : intl.DateFormat('d MMM، h:mm a', 'ar').format(s.lastDriveAt!.toLocal())),
          ]),
        if (w.isOwner && w.local)
          _group(context, [
            _tile(context, Icons.notifications_active_outlined, 'التنبيهات والتحصيل', () => context.push('/settings/reminders')),
          ]),
        if (w.isOwner && !w.local)
          _group(context, [
            _tile(context, Icons.notifications_active_outlined, 'التنبيهات والتحصيل', () => context.push('/settings/reminders')),
            _tile(context, Icons.people_alt_outlined, 'الموظفون', () => context.push('/settings/employees')),
            _tile(context, Icons.phonelink_setup_outlined, 'الأجهزة', () => context.push('/settings/devices')),
            _tile(context, Icons.gpp_maybe_outlined, 'تنبيهات الأمان', () => context.push('/settings/security')),
            _tile(context, Icons.store_outlined, 'الفروع والعملات', () => _storeSheet(context, ref)),
          ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
          child: Text('المظهر', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: context.ajil.textMuted)),
        ),
        SectionCard(
          margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          padding: EdgeInsets.zero,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => context.push('/settings/theme'),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 68),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
                child: Row(children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(color: context.ajil.primaryLight, borderRadius: BorderRadius.circular(12)),
                    child: Icon(Icons.palette_outlined, size: 20, color: context.ajil.primaryDark),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('مظهر التطبيق', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: context.ajil.text)),
                      Text(context.ajil.nameAr, style: TextStyle(fontSize: 12.5, color: context.ajil.textMuted)),
                    ]),
                  ),
                  for (final c in context.ajil.swatches.take(2)) ...[Swatch(c), const SizedBox(width: 4)],
                  Icon(Icons.chevron_right_rounded, color: context.ajil.border),
                ]),
              ),
            ),
          ),
        ),
        _group(context, [
          if (!w.local)
            _tile(context, Icons.sync_outlined, 'حركات غير متزامنة', () => context.push('/unsynced'), trailing: s.pending > 0 ? '${s.pending}' : null),
          _row(context, 
            Icons.translate_outlined,
            'الأرقام الهندية (١٢٣)',
            null,
            trailingWidget: Switch(
              value: f.arabicIndicDigits,
              onChanged: (v) {
                intl.DateFormat.useNativeDigitsByDefaultFor('ar', v);
                ref.read(moneyFormatProvider.notifier).state = MoneyFormat(arabicIndicDigits: v);
              },
            ),
          ),
          if (!w.local) _tile(context, Icons.password_outlined, 'تغيير كلمة المرور', () => _changePassword(context, ref)),
          if (AppConfig.supportWhatsapp.isNotEmpty)
            _tile(context, Icons.support_agent_outlined, 'الدعم الفني (واتساب)',
                () => launchUrl(Uri.parse('https://wa.me/${AppConfig.supportWhatsapp}'), mode: LaunchMode.externalApplication)),
        ]),
        if (w.isOwner)
          _group(context, [
            _tile(context, Icons.no_accounts_outlined, 'حذف الحساب', () => context.push('/settings/delete-account'),
                color: context.ajil.debt),
          ]),
        if (w.local)
          _group(context, [_tile(context, Icons.lock_outline_rounded, 'قفل التطبيق الآن', () => s.logout())])
        else
          _group(context, [_tile(context, Icons.logout, 'خروج (لتبديل الفرع أو المستخدم)', () => s.logout(), color: context.ajil.debt)]),
      ]),
    );
  }

  Widget _group(BuildContext context, List<Widget> rows) => SectionCard(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Column(children: [
          for (var i = 0; i < rows.length; i++) ...[
            rows[i],
            if (i < rows.length - 1) Divider(height: 1, color: context.ajil.divider),
          ],
        ]),
      );

  Widget _tile(BuildContext context, IconData icon, String title, VoidCallback onTap, {String? trailing, Color? color}) => _row(context, 
        icon,
        title,
        onTap,
        color: color,
        trailingWidget: trailing != null
            ? Container(
                constraints: const BoxConstraints(minWidth: 22),
                height: 22,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: context.ajil.pendingDot, borderRadius: BorderRadius.circular(11)),
                child: Text(trailing, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: context.ajil.badgeText)),
              )
            : (color == null ? Icon(Icons.chevron_right_rounded, color: context.ajil.textMuted) : null),
      );

  Widget _row(BuildContext context, IconData icon, String title, VoidCallback? onTap, {Widget? trailingWidget, Color? color}) => InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Row(children: [
            Icon(icon, size: 22, color: color ?? context.ajil.textSoft),
            const SizedBox(width: 12),
            Expanded(child: Text(title, style: TextStyle(fontSize: 15, color: color ?? context.ajil.text))),
            if (trailingWidget != null) trailingWidget,
          ]),
        ),
      );

  Future<void> _changePassword(BuildContext context, WidgetRef ref) async {
    final c = TextEditingController();
    final pw = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('كلمة مرور جديدة'),
        content: TextField(controller: c, obscureText: true, decoration: const InputDecoration(helperText: '8 أحرف على الأقل')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('رجوع')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), style: FilledButton.styleFrom(minimumSize: const Size(90, 44)), child: const Text('حفظ')),
        ],
      ),
    );
    if (pw == null) return;
    try {
      await ref.read(sessionProvider).api.changeMyPassword(pw);
      if (context.mounted) showOk(context, 'تم تغيير كلمة المرور');
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _storeSheet(BuildContext context, WidgetRef ref) async {
    final s = ref.read(sessionProvider);
    final w = s.session!;
    final selected = {...w.enabledCurrencies};
    final branch = TextEditingController();
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.viewInsetsOf(ctx).bottom + 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('العملات المفعلة', style: TextStyle(fontWeight: FontWeight.w700)),
            Wrap(spacing: 8, children: [
              for (final c in Currency.all)
                FilterChip(
                  label: Text(c.nameAr),
                  selected: selected.contains(c.code),
                  onSelected: c.code == w.defaultCurrency ? null : (v) => set(() => v ? selected.add(c.code) : selected.remove(c.code)),
                ),
            ]),
            FilledButton.tonal(
              onPressed: () async {
                try {
                  await s.api.updateStore(w.storeId, {'enabled_currencies': selected.toList()});
                  if (ctx.mounted) showOk(ctx, 'تم الحفظ — سجّل الخروج والدخول لتطبيقها');
                } catch (e) {
                  if (ctx.mounted) showError(ctx, e);
                }
              },
              child: const Text('حفظ العملات'),
            ),
            const Divider(height: 32),
            const _SharedCustomersSwitch(),
            const Divider(height: 32),
            const Text('إضافة فرع', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            TextField(controller: branch, decoration: const InputDecoration(labelText: 'اسم الفرع')),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: () async {
                if (branch.text.trim().isEmpty) return;
                try {
                  final b = await s.api.addBranch(branch.text.trim());
                  if (ctx.mounted) showOk(ctx, 'أُضيف ${b.name} — يظهر في شاشة الدخول');
                  branch.clear();
                } catch (e) {
                  if (ctx.mounted) showError(ctx, e);
                }
              },
              child: const Text('إضافة الفرع'),
            ),
          ]),
        ),
      ),
    );
  }
}

/// المالك: الزبون يظهر في كل الفروع (رصيد لكل فرع + الإجمالي). يحتاج اتصالاً.
/// الإيقاف يرفضه الخادم (shared_in_use) إذا كان لزبون حركات في أكثر من فرع.
class _SharedCustomersSwitch extends ConsumerStatefulWidget {
  const _SharedCustomersSwitch();
  @override
  ConsumerState<_SharedCustomersSwitch> createState() => _SharedCustomersSwitchState();
}

class _SharedCustomersSwitchState extends ConsumerState<_SharedCustomersSwitch> {
  bool? _value;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    ref.read(sessionProvider).repo?.sharedCustomers().then((v) {
      if (mounted) setState(() => _value = v);
    });
  }

  Future<void> _set(bool v) async {
    final s = ref.read(sessionProvider);
    setState(() => _busy = true);
    try {
      await s.api.setSharedCustomers(v);
      if (!mounted) return;
      setState(() => _value = v);
      s.kick(); // المزامنة تلاحظ التغيير وتسحب من جديد
      showOk(context, v ? 'الزبائن تظهر الآن في كل الفروع' : 'كل فرع يرى زبائنه فقط');
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('الزبون في كل الفروع', style: TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text('يُسجَّل على الزبون في أي فرع، ويظهر رصيده في كل فرع والإجمالي. الموظف يرى إجمالي الفروع الأخرى فقط',
            style: TextStyle(fontSize: 12.5, color: context.ajil.textMuted)),
        value: _value ?? true,
        onChanged: _value == null || _busy ? null : _set,
      );
}

/// حدود الباقة والمستخدم منها: الفروع · المستخدمون · الأجهزة (يحتاج اتصالاً؛ بدون نت لا يظهر)
class _PlanUsage extends ConsumerWidget {
  const _PlanUsage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.watch(sessionProvider).api;
    return FutureBuilder<Map<String, dynamic>>(
      future: api.myPlan(),
      builder: (context, snap) {
        final p = snap.data;
        if (p == null) return const SizedBox.shrink();
        final limits = Map<String, dynamic>.from(p['limits'] as Map);
        final used = Map<String, dynamic>.from(p['used'] as Map);
        String part(String key, String label) {
          final l = limits[key];
          return '$label ${used[key]}${l == null ? '' : ' من $l'}';
        }

        const names = {'branch': 'فرع', 'user': 'مستخدم', 'device': 'جهاز', 'statement_link': 'رابط الكشف'};
        final addons = [
          for (final a in (p['addons'] as List? ?? const []))
            if (names[a['kind']] != null)
              '${a['kind'] == 'statement_link' ? '' : '+${a['qty']} '}${names[a['kind']]}'
                  ' حتى ${(a['expires_at'] as String).substring(0, 10)}',
        ];
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: Text(
            [part('branches', 'الفروع'), part('users', 'المستخدمون'), part('devices', 'الأجهزة')].join(' · ') +
                (addons.isEmpty ? '' : '\nإضافات: ${addons.join('، ')}'),
            style: TextStyle(fontSize: 12.5, color: context.ajil.textMuted, height: 1.6),
          ),
        );
      },
    );
  }
}

/// «تفعيل بكود» / «تجديد بكود»: كود من الوكيل يحدد الباقة والمدة (السحابية: redeem_code، المحلية: ترخيص جديد)
Future<void> redeemCodeUi(BuildContext context, WidgetRef ref) async {
  final c = TextEditingController();
  final code = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('كود الاشتراك'),
      content: TextField(
        controller: c,
        autofocus: true,
        textDirection: TextDirection.ltr,
        textCapitalization: TextCapitalization.characters,
        decoration: const InputDecoration(hintText: 'XXXX-XXXX-XXXX'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('رجوع')),
        FilledButton(onPressed: () => Navigator.pop(ctx, c.text), style: FilledButton.styleFrom(minimumSize: const Size(90, 44)), child: const Text('تفعيل')),
      ],
    ),
  );
  if (code == null || code.trim().isEmpty) return;
  final s = ref.read(sessionProvider);
  try {
    if (s.isLocal) {
      await s.refreshLicense(code: code); // طلب موقّع من الجهاز ← ترخيص جديد
      if (context.mounted) {
        showOk(context, 'تم التجديد — اشتراكك حتى ${intl.DateFormat('d MMMM y', 'ar').format(s.license!.expiresAt.toLocal())}');
      }
      return;
    }
    final r = await s.api.redeemCode(code);
    s.subscription = await s.api.currentSubscription(s.session!.storeId);
    s.kick();
    if (!context.mounted) return;
    // أثناء باقة سارية (مثل التجربة) تبدأ الجديدة بعد انتهائها — لا تضيع أيام الحالية
    final start = DateTime.tryParse('${r['starts_at']}')?.toLocal();
    final name = PlanCatalog.of('${r['plan_code']}')?.nameAr ?? '${r['plan_code']}';
    showOk(
        context,
        start != null && start.isAfter(DateTime.now().add(const Duration(minutes: 10)))
            ? 'تم — باقة «$name» تبدأ ${intl.DateFormat('d MMMM y', 'ar').format(start)} بعد انتهاء باقتك الحالية'
            : 'تم تفعيل باقة «$name»');
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}

/// «باقتك التالية: تجاري — تبدأ 30 ديسمبر 2026» — اشتراك مدفوع ينتظر انتهاء الحالي
class _UpcomingPlan extends ConsumerWidget {
  const _UpcomingPlan();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sessionProvider);
    return FutureBuilder<Map<String, dynamic>?>(
      future: s.api.upcomingSubscription(s.session!.storeId).catchError((_) => null),
      builder: (context, snap) {
        final u = snap.data;
        if (u == null) return const SizedBox.shrink();
        final name = (u['plans'] as Map?)?['name_ar'] ?? u['plan_code'];
        final start = intl.DateFormat('d MMMM y', 'ar').format(DateTime.parse(u['starts_at'] as String).toLocal());
        return InfoStrip(
          margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          icon: Icons.event_available_outlined,
          bg: context.ajil.paidBg,
          fg: context.ajil.paidDark,
          text: 'باقتك التالية: «$name» — تبدأ $start تلقائياً',
        );
      },
    );
  }
}
