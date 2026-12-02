import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/theme.dart';
import 'features/auth/device_pending_screen.dart';
import 'features/auth/local_activate_screen.dart';
import 'features/backup/restore_screen.dart';
import 'features/auth/local_start_screen.dart';
import 'features/auth/login_screen.dart';
import 'features/auth/register_screen.dart';
import 'features/auth/reset_password_screen.dart';
import 'features/auth/set_pin_screen.dart';
import 'features/customers/add_customer_screen.dart';
import 'features/customers/customer_screen.dart';
import 'features/customers/customers_screen.dart';
import 'features/home/dashboard_screen.dart';
import 'features/lock/lock_screen.dart';
import 'features/notices/balance_notices_screen.dart';
import 'features/promises/promise_screen.dart';
import 'features/receipt/receipt_screen.dart';
import 'features/reports/reports_screen.dart';
import 'features/settings/delete_account_screen.dart';
import 'features/settings/devices_screen.dart';
import 'features/settings/security_alerts_screen.dart';
import 'features/settings/employees_screen.dart';
import 'features/settings/reminders_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/settings/plans_screen.dart';
import 'features/settings/cloud_upgrade_screen.dart';
import 'features/settings/theme_screen.dart';
import 'features/sync/unsynced_screen.dart';
import 'features/tx/add_tx_screen.dart';
import 'services/notifications.dart';
import 'state/providers.dart';
import 'state/session_controller.dart';
import 'package:ajil_core/ajil_core.dart';

class AjilApp extends ConsumerStatefulWidget {
  const AjilApp({super.key});
  @override
  ConsumerState<AjilApp> createState() => _AjilAppState();
}

class _AjilAppState extends ConsumerState<AjilApp> {
  late final GoRouter _router;

  @override
  void initState() {
    super.initState();
    final session = ref.read(sessionProvider);
    _router = GoRouter(
      refreshListenable: session,
      initialLocation: '/',
      redirect: (context, state) {
        const public = {'/login', '/register', '/reset', '/start', '/restore'};
        final loc = state.matchedLocation;
        switch (session.stage) {
          case SessionStage.loggedOut:
            return public.contains(loc) ? null : '/login';
          case SessionStage.needsPin:
            return loc == '/set-pin' ? null : '/set-pin';
          case SessionStage.locked:
            return loc == '/lock' ? null : '/lock';
          case SessionStage.pendingDeviceApproval:
            return loc == '/device-pending' ? null : '/device-pending';
          case SessionStage.ready:
            return (public.contains(loc) || {'/lock', '/set-pin', '/device-pending'}.contains(loc)) ? '/' : null;
        }
      },
      routes: [
        GoRoute(path: '/login', builder: (_, __) => const LoginScreen()),
        GoRoute(path: '/register', builder: (_, __) => const RegisterScreen()),
        GoRoute(path: '/start', builder: (_, __) => const LocalStartScreen()),
        GoRoute(path: '/activate', builder: (_, __) => const LocalActivateScreen()),
        GoRoute(path: '/restore', builder: (_, __) => const RestoreScreen()),
        GoRoute(path: '/reset', builder: (_, __) => const ResetPasswordScreen()),
        GoRoute(path: '/set-pin', builder: (_, __) => const SetPinScreen()),
        GoRoute(path: '/lock', builder: (_, __) => const LockScreen()),
        GoRoute(path: '/device-pending', builder: (_, __) => const DevicePendingScreen()),
        GoRoute(path: '/', builder: (_, __) => const DashboardScreen()),
        GoRoute(path: '/customers', builder: (_, __) => const CustomersScreen()),
        GoRoute(path: '/customers/new', builder: (_, __) => const AddCustomerScreen()),
        GoRoute(
          path: '/customers/:id',
          builder: (_, s) => CustomerScreen(customerId: s.pathParameters['id']!),
          routes: [
            GoRoute(
              path: 'tx/:kind',
              builder: (_, s) => AddTxScreen(
                customerId: s.pathParameters['id']!,
                kind: TxKind.fromWire(s.pathParameters['kind']!),
              ),
            ),
            GoRoute(path: 'promise', builder: (_, s) => PromiseScreen(customerId: s.pathParameters['id']!)),
            GoRoute(
              path: 'receipt/:txId',
              builder: (_, s) => ReceiptScreen(customerId: s.pathParameters['id']!, txId: s.pathParameters['txId']!),
            ),
            GoRoute(path: 'edit', builder: (_, s) => AddCustomerScreen(editId: s.pathParameters['id']!)),
          ],
        ),
        GoRoute(path: '/pick/:kind', builder: (_, s) => CustomersScreen(pickFor: TxKind.fromWire(s.pathParameters['kind']!))),
        GoRoute(path: '/reports', builder: (_, __) => const ReportsScreen()),
        GoRoute(path: '/notices', builder: (_, st) => BalanceNoticesScreen(monthly: st.uri.queryParameters['claim'] == '1')),
        GoRoute(path: '/unsynced', builder: (_, __) => const UnsyncedScreen()),
        GoRoute(path: '/settings', builder: (_, __) => const SettingsScreen()),
        GoRoute(path: '/settings/reminders', builder: (_, __) => const RemindersScreen()),
        GoRoute(path: '/settings/devices', builder: (_, __) => const DevicesScreen()),
        GoRoute(path: '/settings/security', builder: (_, __) => const SecurityAlertsScreen()),
        GoRoute(path: '/settings/delete-account', builder: (_, __) => const DeleteAccountScreen()),
        GoRoute(path: '/settings/employees', builder: (_, __) => const EmployeesScreen()),
        GoRoute(path: '/settings/theme', builder: (_, __) => const ThemeScreen()),
        GoRoute(path: '/settings/plans', builder: (_, __) => const PlansScreen()),
        GoRoute(path: '/settings/cloud-upgrade', builder: (_, __) => const CloudUpgradeScreen()),
      ],
    );
    Notifications.tapRoute.addListener(_openTapRoute);
    session.addListener(_openTapRoute);
    WidgetsBinding.instance.addPostFrameCallback((_) => _openTapRoute());
  }

  /// ضغطة على تنبيه (مثل يوم المطالبة): ننتقل بعد فتح القفل
  void _openTapRoute() {
    final route = Notifications.tapRoute.value;
    if (route == null || ref.read(sessionProvider).stage != SessionStage.ready) return;
    Notifications.tapRoute.value = null;
    _router.push(route);
  }

  @override
  void dispose() {
    Notifications.tapRoute.removeListener(_openTapRoute);
    ref.read(sessionProvider).removeListener(_openTapRoute);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.read(sessionProvider);
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => session.lock.touch(),
      child: MaterialApp.router(
        title: 'آجِل',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(ref.watch(themeProvider).theme),
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        routerConfig: _router,
        builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
          value: AjilStatusBar.onLight,
          child: _WideFrame(child: child ?? const SizedBox.shrink()),
        ),
      ),
    );
  }
}

/// صفحة المشترك على شاشة عريضة (كمبيوتر/تابلت أفقي): التطبيق في عمود بعرض مريح وسط خلفية بلون المظهر،
/// بدل تمدد القوائم والأزرار على عرض الشاشة كله. على الجوال لا تغيير.
class _WideFrame extends StatelessWidget {
  const _WideFrame({required this.child});
  final Widget child;
  static const _maxWidth = 520.0;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    if (mq.size.width < 760) return child;
    final a = context.ajil;
    final h = mq.size.height;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [a.header, a.primaryDark]),
      ),
      child: Center(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: h > 760 ? 24 : 0),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(h > 760 ? 24 : 0),
            child: SizedBox(
              width: _maxWidth,
              height: h > 760 ? h - 48 : h,
              child: MediaQuery(
                data: mq.copyWith(size: Size(_maxWidth, h > 760 ? h - 48 : h)),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
