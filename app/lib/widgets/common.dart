import 'package:ajil_core/ajil_core.dart';
import 'package:decimal/decimal.dart';
import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/theme.dart';
import '../features/backup/backup_actions.dart' show backupNowUi;
import '../state/providers.dart';
import 'ui.dart';

export 'ui.dart';

/// مبلغ منسق بلون حسب الإشارة (الأحمر للدين فقط)
class MoneyText extends ConsumerWidget {
  const MoneyText(this.value, this.currency,
      {super.key, this.size = 16, this.symbol = true, this.signed = false, this.color, this.weight = FontWeight.w700});
  final Decimal value;
  final String currency;
  final double size;
  final bool symbol;
  final bool signed;
  final Color? color;
  final FontWeight weight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = ref.watch(moneyFormatProvider);
    final c = color ??
        (value > Decimal.zero ? context.ajil.debt : (value < Decimal.zero ? context.ajil.paid : context.ajil.textMuted));
    return Text(
      f.amount(value, currency, withSymbol: symbol, signed: signed),
      style: TextStyle(fontSize: size, fontWeight: weight, color: c),
      textDirection: TextDirection.rtl,
    );
  }
}

/// أيقونة حالة المزامنة أمام كل حركة
class SyncBadge extends StatelessWidget {
  const SyncBadge(this.state, {super.key, this.compact = false});
  final SyncState state;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final (icon, color, label) = switch (state) {
      SyncState.synced => (Icons.check_rounded, context.ajil.paid, 'متزامن'),
      SyncState.pending => (Icons.schedule_rounded, context.ajil.pendingIcon, 'بانتظار'),
      SyncState.failed => (Icons.warning_amber_rounded, context.ajil.debt, 'مرفوضة'),
    };
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (!compact) ...[Text(label, style: TextStyle(fontSize: 12, color: color)), const SizedBox(width: 4)],
      Icon(icon, size: 16, color: color, semanticLabel: label),
    ]);
  }
}

/// شريط علوي: غير متصل / حركات بانتظار المزامنة / اشتراك منتهٍ
class StatusBanner extends ConsumerWidget {
  const StatusBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sessionProvider);
    if (s.mustChangePassword) {
      return _Banner(
        icon: Icons.password_outlined,
        text: 'كلمة مرورك مؤقتة — غيّرها الآن',
        bg: context.ajil.infoBg,
        fg: context.ajil.infoText,
        action: ('تغيير', () => context.push('/settings')),
      );
    }
    if (s.isLocal) {
      // البقالة المحلية: التجربة أو الترخيص، ثم «دفترك غير محمي» حتى يُربط Google Drive (DECISIONS §3، §4، §5)
      final days = s.localDaysLeft ?? 0;
      final licensed = s.license != null;
      final owner = s.session?.isOwner == true;
      return Column(children: [
        if (s.licenseRevoked)
          _Banner(
            icon: Icons.phonelink_erase_rounded,
            text: 'هذا الجوال موقوف (نُقل الاشتراك أو أُوقفت البقالة) — البيانات للقراءة فقط',
            bg: context.ajil.debtBg,
            fg: context.ajil.debtText,
          )
        else if (s.subscriptionExpired)
          _Banner(
            icon: Icons.lock_clock_outlined,
            text: licensed
                ? 'انتهى الاشتراك — البيانات للقراءة فقط. جدّد بكود من الوكيل'
                : 'انتهت التجربة المجانية — البيانات للقراءة فقط. اشترِ كود التفعيل من الوكيل',
            bg: context.ajil.debtBg,
            fg: context.ajil.debtText,
            action: owner ? (licensed ? ('تجديد', () => context.push('/settings')) : ('تفعيل', () => context.push('/activate'))) : null,
          )
        else if (s.licenseInGrace)
          _Banner(
            icon: Icons.hourglass_bottom_rounded,
            text: 'انتهى الاشتراك — جدّد قبل ${s.license!.readOnlyAt.difference(DateTime.now()).inDays + 1} أيام وإلا صار للقراءة فقط',
            bg: context.ajil.pendingBg,
            fg: context.ajil.pendingText,
            action: owner ? ('تجديد', () => context.push('/settings')) : null,
          )
        else if (days <= (licensed ? 14 : 7))
          _Banner(
            icon: Icons.hourglass_bottom_rounded,
            text: licensed
                ? 'بقي $days يوماً على انتهاء الاشتراك'
                : (days == 1 ? 'آخر يوم في التجربة المجانية' : 'بقي $days أيام من التجربة المجانية'),
            bg: context.ajil.pendingBg,
            fg: context.ajil.pendingText,
            action: owner ? (licensed ? ('تجديد', () => context.push('/settings')) : ('تفعيل', () => context.push('/activate'))) : null,
          ),
        // لا نسخة، أو آخر نسخة أقدم من 7 أيام (DECISIONS §5)
        if (s.backupStale)
          _Banner(
            icon: Icons.shield_outlined,
            text: s.lastBackupAt == null
                ? 'دفترك غير محمي — لا توجد نسخة احتياطية بعد'
                : 'دفترك غير محمي — آخر نسخة احتياطية منذ ${DateTime.now().difference(s.lastBackupAt!).inDays} أيام',
            bg: context.ajil.infoBg,
            fg: context.ajil.infoText,
            action: ('نسخ الآن', () => backupNowUi(context, ref)),
          ),
      ]);
    }
    if (s.subscriptionExpired) {
      return _Banner(
        icon: Icons.lock_clock_outlined,
        text: 'الاشتراك منتهٍ — البيانات للقراءة فقط',
        bg: context.ajil.debtBg,
        fg: context.ajil.debtText,
        action: s.session?.isOwner == true ? ('تجديد', () => context.push('/settings')) : null,
      );
    }
    if (!s.online || s.pending > 0) {
      return _Banner(
        icon: s.online ? Icons.sync_rounded : Icons.cloud_off_rounded,
        text: s.online
            ? '${s.pending} حركات بانتظار المزامنة'
            : (s.pending > 0 ? 'غير متصل — ${s.pending} حركات بانتظار المزامنة' : (kIsWeb ? 'غير متصل — التسجيل متوقف حتى يعود الاتصال' : 'غير متصل — تعمل البيانات من الجوال')),
        bg: context.ajil.pendingBg,
        fg: context.ajil.pendingText,
        action: s.pending > 0 ? ('عرض', () => context.push('/unsynced')) : null,
      );
    }
    return const SizedBox.shrink();
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.icon, required this.text, required this.bg, required this.fg, this.action});
  final IconData icon;
  final String text;
  final Color bg;
  final Color fg;
  final (String, VoidCallback)? action;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
        padding: EdgeInsets.symmetric(horizontal: 14, vertical: action == null ? 11 : 2),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          Icon(icon, size: 20, color: fg),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: TextStyle(color: fg, fontSize: 14))),
          if (action != null)
            LinkText(action!.$1, onTap: action!.$2, color: fg, size: 14, weight: FontWeight.w500),
        ]),
      );
}

class Initials extends StatelessWidget {
  const Initials(this.text, {super.key, this.size = 42});
  final String text;
  final double size;
  @override
  Widget build(BuildContext context) => CircleAvatar(
        radius: size / 2,
        backgroundColor: context.ajil.primaryLight,
        child: Text(text, style: TextStyle(color: context.ajil.primaryDark, fontWeight: FontWeight.w700, fontSize: size * .34)),
      );
}

class SectionCard extends StatelessWidget {
  const SectionCard({super.key, required this.child, this.padding = const EdgeInsets.all(14), this.margin});
  final Widget child;
  final EdgeInsets padding;
  final EdgeInsets? margin;
  @override
  Widget build(BuildContext context) => Container(
        margin: margin ?? const EdgeInsets.fromLTRB(16, 14, 16, 0),
        padding: padding,
        decoration: BoxDecoration(color: context.ajil.surface, borderRadius: BorderRadius.circular(16)),
        child: child,
      );
}

/// اختيار العملة (ر.ي | ر.س …)
class CurrencyToggle extends StatelessWidget {
  const CurrencyToggle({super.key, required this.currencies, required this.value, required this.onChanged});
  final List<String> currencies;
  final String value;
  final ValueChanged<String> onChanged;
  @override
  Widget build(BuildContext context) {
    if (currencies.length < 2) return const SizedBox.shrink();
    return SizedBox(
      width: currencies.length * 110.0,
      child: AjilSegmented<String>(
        options: [for (final c in currencies) (c, Currency.of(c).symbolAr)],
        value: value,
        onChanged: onChanged,
        fontSize: 15,
      ),
    );
  }
}

/// لوحة أرقام كبيرة لإدخال المبلغ بسرعة
class AmountKeypad extends StatelessWidget {
  const AmountKeypad({super.key, required this.onKey});
  final ValueChanged<String> onKey; // '0'..'9' ، '000' ، '.' ، 'del'

  @override
  Widget build(BuildContext context) {
    const keys = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '000', '0', 'del'];
    return Directionality(
      textDirection: TextDirection.ltr,
      child: GridView(
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          mainAxisExtent: 46,
        ),
        children: [
          for (final k in keys)
            Material(
              color: context.ajil.surface,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () {
                  HapticFeedback.selectionClick();
                  onKey(k);
                },
                child: Center(
                  child: k == 'del'
                      ? Icon(Icons.backspace_outlined, semanticLabel: 'حذف', color: context.ajil.text)
                      : Text(k, style: TextStyle(fontSize: 22, color: context.ajil.text)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// زر الدين (حدود حمراء) وزر السداد (أخضر ممتلئ)
class DebtPayButtons extends StatelessWidget {
  const DebtPayButtons({super.key, required this.onDebt, required this.onPay, this.icons = true});
  final VoidCallback onDebt;
  final VoidCallback onPay;
  final bool icons;
  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: onDebt,
            icon: icons ? const Icon(Icons.add_rounded, size: 22) : const SizedBox.shrink(),
            label: const Text('تسجيل دين'),
            style: OutlinedButton.styleFrom(
              foregroundColor: context.ajil.debt,
              side: BorderSide(color: context.ajil.debtBorder, width: 1.5),
              textStyle: const TextStyle(fontFamily: ajilFont, fontSize: 17, fontWeight: FontWeight.w700),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: FilledButton.icon(
            onPressed: onPay,
            icon: icons ? const Icon(Icons.check_rounded, size: 22) : const SizedBox.shrink(),
            label: const Text('تسجيل سداد'),
          ),
        ),
      ]);
}

void showError(BuildContext context, Object e) {
  final err = AjilError.parse(e);
  if (err.code == 'server_error') debugPrint('unexpected error: $e');
  // وصل لحد الباقة (plan_branch_limit / plan_user_limit / plan_device_limit) ← زر يفتح «الباقات»
  final router = GoRouter.maybeOf(context);
  final toPlans = router != null && RegExp(r'^plan_[a-z]+_limit$').hasMatch(err.code);
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(err.message),
    backgroundColor: context.ajil.debt,
    duration: toPlans ? const Duration(seconds: 8) : const Duration(seconds: 4),
    action: toPlans
        ? SnackBarAction(label: 'الباقات', textColor: context.ajil.onPrimary, onPressed: () => router.push('/settings/plans'))
        : null,
  ));
}

void showOk(BuildContext context, String msg) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), backgroundColor: context.ajil.primary));
}

/// نسخة debug فقط: يعرض رمز OTP الراجع من الخادم (OTP_DEV_ECHO) للتجربة بدون SMS
void showDevOtp(BuildContext context, String? code) {
  if (!kDebugMode || code == null) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text('رمز التحقق (تطوير): $code'),
    backgroundColor: context.ajil.primary,
    duration: const Duration(seconds: 30),
    action: SnackBarAction(
      label: 'نسخ',
      textColor: context.ajil.onPrimary,
      onPressed: () => Clipboard.setData(ClipboardData(text: code)),
    ),
  ));
}

/// شريط التنقل السفلي
class AjilNavBar extends StatelessWidget {
  const AjilNavBar({super.key, required this.index});
  final int index;
  static const _routes = ['/', '/customers', '/reports', '/settings'];
  static const _items = [
    (Icons.home_outlined, 'الرئيسية'),
    (Icons.people_outline_rounded, 'الزبائن'),
    (Icons.bar_chart_rounded, 'التقارير'),
    (Icons.menu_rounded, 'المزيد'),
  ];

  /// حسب التصميم: أبيض بخط علوي، المختار أخضر عريض، بلا مؤشر خلفي
  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: context.ajil.surface,
          border: Border(top: BorderSide(color: context.ajil.headerBorder)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 8),
            child: Row(children: [
              for (var i = 0; i < _items.length; i++)
                Expanded(
                  child: InkWell(
                    onTap: i == index ? null : () => context.go(_routes[i]),
                    child: SizedBox(
                      height: 52,
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Icon(_items[i].$1, size: 25, color: i == index ? context.ajil.primary : context.ajil.textMuted),
                        const SizedBox(height: 2),
                        Text(_items[i].$2,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: i == index ? FontWeight.w700 : FontWeight.w400,
                              color: i == index ? context.ajil.primary : context.ajil.textMuted,
                            )),
                      ]),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      );
}

/// اسم الفرع ثابت أعلى الشاشات
class BranchChip extends ConsumerWidget {
  const BranchChip({super.key, this.light = false});
  final bool light;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sessionProvider).session;
    if (s == null) return const SizedBox.shrink();
    return Text('${s.branch.name} · ${s.displayName}${s.isOwner ? ' (المالك)' : ''}',
        style: TextStyle(fontSize: 13, color: light ? context.ajil.onHeaderMuted : context.ajil.textMuted));
  }
}
