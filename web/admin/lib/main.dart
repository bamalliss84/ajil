// لوحة إدارة منصة آجِل — للمالك فقط (مستخدم Auth مسجل في app.platform_admins)
// التشغيل: flutter run -d chrome --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
import 'package:ajil_core/ajil_core.dart';
import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart' as intl;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'theme.dart';

const _url = String.fromEnvironment('SUPABASE_URL', defaultValue: 'http://127.0.0.1:54321');
const _anon = String.fromEnvironment('SUPABASE_ANON_KEY');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('ar');
  await Supabase.initialize(url: _url, anonKey: _anon);
  runApp(const AdminApp());
}

SupabaseClient get _sb => Supabase.instance.client;
PostgrestFilterBuilder<T> _rpc<T>(String fn, [Map<String, dynamic>? p]) => _sb.schema('app').rpc<T>(fn, params: p);

void _err(BuildContext context, Object e) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    backgroundColor: context.adm.debt,
    content: Text(AjilError.parse(switch (e) {
      PostgrestException() => e.message,
      FunctionException(details: final Map d) => d,
      _ => e,
    }).message)));

void _ok(BuildContext context, String msg) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: context.adm.paid, content: Text(msg)));

class AdminApp extends StatelessWidget {
  const AdminApp({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<AdminTheme>(
        valueListenable: adminTheme,
        builder: (_, t, __) => MaterialApp(
          title: 'آجِل — إدارة المنصة',
          debugShowCheckedModeBanner: false,
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: t.toThemeData(),
          home: StreamBuilder<AuthState>(
            stream: _sb.auth.onAuthStateChange,
            builder: (_, __) => _sb.auth.currentSession == null ? const LoginPage() : const Shell(),
          ),
        ),
      );
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _email = TextEditingController();
  final _pw = TextEditingController();
  bool _busy = false;

  Future<void> _login() async {
    setState(() => _busy = true);
    try {
      await _sb.auth.signInWithPassword(email: _email.text.trim(), password: _pw.text);
    } catch (e) {
      if (mounted) _err(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = context.adm;
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: [a.header, a.headerDeep],
          ),
        ),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const _Logo(size: 64),
                const SizedBox(height: 14),
                Text('آجِل', style: TextStyle(fontSize: 34, fontWeight: FontWeight.w700, color: a.onHeader)),
                Text('لوحة إدارة المنصة', style: TextStyle(fontSize: 16, color: a.onHeaderMuted)),
                const SizedBox(height: 28),
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: AutofillGroup(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        const Text('تسجيل الدخول', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 4),
                        Text('للمسؤولين المسجلين في المنصة فقط', style: TextStyle(color: a.textMuted)),
                        const SizedBox(height: 20),
                        TextField(
                          controller: _email,
                          textDirection: TextDirection.ltr,
                          autofillHints: const [AutofillHints.email],
                          decoration: const InputDecoration(labelText: 'البريد', prefixIcon: Icon(Icons.alternate_email)),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _pw,
                          obscureText: true,
                          autofillHints: const [AutofillHints.password],
                          onSubmitted: (_) => _login(),
                          decoration: const InputDecoration(labelText: 'كلمة المرور', prefixIcon: Icon(Icons.lock_outline)),
                        ),
                        const SizedBox(height: 20),
                        FilledButton(
                          onPressed: _busy ? null : _login,
                          child: _busy
                              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4))
                              : const Text('دخول'),
                        ),
                      ]),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _Logo extends StatelessWidget {
  const _Logo({this.size = 40});
  final double size;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: context.adm.onHeader.withOpacity(.14),
          borderRadius: BorderRadius.circular(size * .3),
          border: Border.all(color: context.adm.onHeader.withOpacity(.25)),
        ),
        child: Text('آ', style: TextStyle(fontSize: size * .5, fontWeight: FontWeight.w700, color: context.adm.onHeader)),
      );
}

/// صفحات اللوحة: (الأيقونة، العنوان، الوصف، البناء)
final _pages = <(IconData, String, String, Widget Function())>[
  (Icons.space_dashboard_outlined, 'الملخص', 'نظرة عامة على المنصة اليوم', () => const SummaryPage()),
  (Icons.storefront_outlined, 'البقالات', 'الاشتراكات والإضافات والأجهزة والدعم', () => const StoresPage()),
  (Icons.qr_code_2, 'الأكواد', 'أكواد التفعيل للمندوبين', () => const CodesPage()),
  (Icons.sell_outlined, 'الأسعار', 'أسعار الباقات والإضافات لكل عملة — لا تظهر في التطبيق', () => const PricesPage()),
  (Icons.swap_horiz, 'النقل', 'نقل الاشتراكات وأذونات الدعم والبلاغات', () => const TransfersPage()),
  (Icons.no_accounts_outlined, 'طلبات الحذف', 'حذف الحساب بطلب المالك (متطلب Google Play)', () => const DeletionsPage()),
  (Icons.health_and_safety_outlined, 'السلامة', 'فحص سلامة البيانات اليومي', () => const AlertsPage()),
];

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _i = 0;

  void _go(int i) => setState(() => _i = i);

  Widget _side(BuildContext context, {bool drawer = false}) {
    final a = context.adm;
    return Container(
      width: 264,
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [a.header, a.headerDeep]),
      ),
      child: SafeArea(
        // يتمرر على الشاشات القصيرة (جوال بالعرض، نافذة صغيرة) حتى تبقى كل الصفحات قابلة للوصول
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: IntrinsicHeight(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
            child: Row(children: [
              const _Logo(),
              const SizedBox(width: 12),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('آجِل', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: a.onHeader)),
                Text('إدارة المنصة', style: TextStyle(fontSize: 12.5, color: a.onHeaderMuted)),
              ]),
            ]),
          ),
          Divider(color: a.onHeader.withOpacity(.12), height: 1),
          const SizedBox(height: 10),
          for (var i = 0; i < _pages.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
              child: Material(
                color: i == _i ? a.onHeader.withOpacity(.16) : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () {
                    _go(i);
                    if (drawer) Navigator.pop(context);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    child: Row(children: [
                      Icon(_pages[i].$1, size: 21, color: i == _i ? a.onHeader : a.onHeaderMuted),
                      const SizedBox(width: 12),
                      Text(_pages[i].$2,
                          style: TextStyle(
                              fontSize: 15,
                              color: i == _i ? a.onHeader : a.onHeaderMuted,
                              fontWeight: i == _i ? FontWeight.w700 : FontWeight.w400)),
                    ]),
                  ),
                ),
              ),
            ),
          const Spacer(),
          Divider(color: a.onHeader.withOpacity(.12), height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(_sb.auth.currentUser?.email ?? '',
                  textDirection: TextDirection.ltr,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: a.onHeaderMuted)),
              const SizedBox(height: 6),
              Row(children: [
                Expanded(
                  child: TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: a.onHeader, alignment: AlignmentDirectional.centerStart),
                    onPressed: () =>
                        adminTheme.value = adminTheme.value.id == AdminTheme.ocean.id ? AdminTheme.classic : AdminTheme.ocean,
                    icon: const Icon(Icons.palette_outlined, size: 19),
                    label: Text(a.nameAr, overflow: TextOverflow.ellipsis),
                  ),
                ),
                IconButton(
                  onPressed: () => _sb.auth.signOut(),
                  icon: Icon(Icons.logout, color: a.onHeader),
                  tooltip: 'خروج',
                ),
              ]),
            ]),
          ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 980;
    final page = _pages[_i];
    final body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: EdgeInsets.fromLTRB(wide ? 32 : 16, wide ? 26 : 14, wide ? 32 : 16, 14),
        child: Row(children: [
          if (!wide)
            Builder(
                builder: (ctx) =>
                    IconButton(onPressed: () => Scaffold.of(ctx).openDrawer(), icon: const Icon(Icons.menu_rounded))),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(page.$2, style: TextStyle(fontSize: wide ? 26 : 21, fontWeight: FontWeight.w700, color: context.adm.text)),
              const SizedBox(height: 2),
              Text(page.$3, style: TextStyle(fontSize: 14, color: context.adm.textMuted)),
            ]),
          ),
        ]),
      ),
      Expanded(child: KeyedSubtree(key: ValueKey(_i), child: page.$4())),
    ]);
    return Scaffold(
      drawer: wide ? null : Drawer(width: 264, child: _side(context, drawer: true)),
      body: wide ? Row(children: [_side(context), Expanded(child: body)]) : body,
    );
  }
}

/// بطاقة رقم في الملخص
class _Stat extends StatelessWidget {
  const _Stat(this.icon, this.label, this.value, {required this.fg, required this.bg});
  final IconData icon;
  final String label, value;
  final Color fg, bg;
  @override
  Widget build(BuildContext context) => Card(
        margin: EdgeInsets.zero,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: null,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Row(children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
                child: Icon(icon, color: fg),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text(label, style: TextStyle(color: context.adm.textMuted, fontSize: 13.5), overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(value, style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: context.adm.text)),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      );
}

class SummaryPage extends StatefulWidget {
  const SummaryPage({super.key});
  @override
  State<SummaryPage> createState() => _SummaryPageState();
}

class _SummaryPageState extends State<SummaryPage> {
  late final Future<(Map<String, dynamic>, int)> _future = _load();

  Future<(Map<String, dynamic>, int)> _load() async {
    final s = await _rpc<Map<String, dynamic>>('admin_summary');
    var deletions = 0;
    try {
      final d = await _rpc<List<dynamic>>('admin_deletion_requests');
      deletions = d.where((e) => e['status'] == 'pending').length;
    } catch (_) {}
    return (s, deletions);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: _future,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text(AjilError.parse(snap.error).message));
          final data = snap.data;
          if (data == null) return const Center(child: CircularProgressIndicator());
          final (s, deletions) = data;
          final a = context.adm;
          final f = const MoneyFormat();
          final w = MediaQuery.sizeOf(context).width;
          final cols = w > 1300 ? 4 : (w > 760 ? 2 : 1);
          final cards = [
            _Stat(Icons.storefront_outlined, 'البقالات', '${s['stores']}', fg: a.primary, bg: a.primaryLight),
            _Stat(Icons.workspace_premium_outlined, 'مشتركون يدفعون', '${s['paying']}', fg: a.paid, bg: a.paidBg),
            _Stat(Icons.hourglass_empty_rounded, 'في التجربة', '${s['trial']}', fg: a.info, bg: a.infoBg),
            _Stat(Icons.payments_outlined, 'الدخل الشهري المتوقع',
                f.amount(Decimal.parse('${s['mrr']}'), '${s['mrr_currency'] ?? 'SAR'}', withSymbol: true),
                fg: a.paid, bg: a.paidBg),
            _Stat(Icons.event_busy_outlined, 'منتهية', '${s['expired']}', fg: a.debt, bg: a.debtBg),
            _Stat(Icons.alarm_rounded, 'تنتهي خلال 7 أيام', '${s['expiring_7d']}', fg: a.warn, bg: a.warnBg),
            _Stat(Icons.receipt_long_outlined, 'حركات اليوم', '${s['tx_today']}', fg: a.info, bg: a.infoBg),
            _Stat(Icons.gpp_maybe_outlined, 'تنبيهات سلامة مفتوحة', '${s['open_alerts']}',
                fg: (s['open_alerts'] ?? 0) == 0 ? a.paid : a.debt, bg: (s['open_alerts'] ?? 0) == 0 ? a.paidBg : a.debtBg),
          ];
          final todo = [
            if ((s['expiring_7d'] ?? 0) > 0) (Icons.alarm_rounded, a.warn, '${s['expiring_7d']} اشتراك ينتهي خلال أسبوع — ذكّر أصحابها بالتجديد'),
            if (deletions > 0) (Icons.no_accounts_outlined, a.debt, '$deletions طلب حذف حساب بانتظار المراجعة'),
            if ((s['open_alerts'] ?? 0) > 0) (Icons.gpp_maybe_outlined, a.debt, '${s['open_alerts']} تنبيه سلامة بيانات يحتاج مراجعة'),
          ];
          return ListView(padding: EdgeInsets.fromLTRB(w >= 980 ? 32 : 16, 4, w >= 980 ? 32 : 16, 32), children: [
            GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: cols,
              childAspectRatio: cols == 1 ? 4.2 : 2.7,
              mainAxisSpacing: 14,
              crossAxisSpacing: 14,
              children: cards,
            ),
            const SizedBox(height: 22),
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Text('يحتاج انتباهك', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 10),
                  if (todo.isEmpty)
                    Row(children: [
                      Icon(Icons.check_circle_outline, color: a.paid),
                      const SizedBox(width: 8),
                      Text('لا شيء عاجل — كل شيء على ما يرام', style: TextStyle(color: a.paid)),
                    ]),
                  for (final (icon, color, text) in todo)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(children: [
                        Icon(icon, color: color, size: 20),
                        const SizedBox(width: 10),
                        Expanded(child: Text(text)),
                      ]),
                    ),
                ]),
              ),
            ),
          ]);
        },
      );
}

/// الباقات المتاحة للتفعيل (docs/DECISIONS.md §8) — الحدود في app.plans والأسعار في app.plan_prices
const _plans = [
  ('local', 'آجِل جوال (محلية) — فرع · مستخدم · جهاز'),
  ('cloud', 'سحابة — فرع · مستخدمان · جهازان'),
  ('business', 'تجاري — 3 فروع · 5 مستخدمين'),
  ('enterprise', 'مؤسسات — بلا حد'),
];

String _planName(Object? code) => switch (code) {
      'trial' => 'تجربة',
      'local' => 'محلية',
      'cloud' => 'سحابة',
      'business' => 'تجاري',
      'enterprise' => 'مؤسسات',
      'basic' => 'أساسية (قديمة)',
      'advanced' => 'متقدمة (قديمة)',
      'premium' => 'مميزة (قديمة)',
      null => '—',
      _ => '$code',
    };

/// السعر بالريال السعودي لمدة: السنوي لكل 12 شهراً، والشهري لما دونها (أو جزء من السنوي)
Decimal? _priceFor(List<Map<String, dynamic>> prices, String plan, int months) {
  final p = prices.where((r) => r['plan_code'] == plan).firstOrNull;
  if (p == null) return null;
  final yearly = Decimal.parse('${p['yearly_price']}');
  if (months % 12 == 0) return yearly * Decimal.fromInt(months ~/ 12);
  final monthly = p['monthly_price'];
  if (monthly != null) return Decimal.parse('$monthly') * Decimal.fromInt(months);
  return (yearly * Decimal.fromInt(months) / Decimal.fromInt(12)).toDecimal(scaleOnInfinitePrecision: 2);
}

/// كود التفعيل بمقاطع رباعية كما يُطبع للمندوب: ABCD-EFGH-IJKL
String _dashed(String c) =>
    c.contains('-') ? c : [for (var i = 0; i < c.length; i += 4) c.substring(i, i + 4 > c.length ? c.length : i + 4)].join('-');

class StoresPage extends StatefulWidget {
  const StoresPage({super.key});
  @override
  State<StoresPage> createState() => _StoresPageState();
}

class _StoresPageState extends State<StoresPage> {
  List<Map<String, dynamic>>? _rows;
  String _q = '';
  String _filter = 'all';
  final _dt = intl.DateFormat('yyyy/MM/dd');

  Future<void> _load() async {
    try {
      final r = await _rpc<List<dynamic>>('admin_stores_overview');
      setState(() => _rows = List<Map<String, dynamic>>.from(r));
    } catch (e) {
      if (mounted) _err(context, e);
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _toggleStatus(Map<String, dynamic> r) async {
    final suspend = r['status'] != 'suspended';
    if (suspend) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('إيقاف ${r['name']}؟'),
          content: const Text('لن يستطيع مستخدمو البقالة تسجيل حركات حتى تعيد تفعيلها. البيانات لا تُحذف.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رجوع')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: context.adm.debt),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('إيقاف'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    try {
      await _rpc('admin_set_store_status', {'p_store': r['store_id'], 'p_status': suspend ? 'suspended' : 'active'});
      await _load();
    } catch (e) {
      if (mounted) _err(context, e);
    }
  }

  Future<void> _activate(Map<String, dynamic> s) async {
    String plan = 'cloud';
    int months = 12;
    // خصم ما بقي من سنة المحلية عند الترقية لسحابية، وأسعار الباقات (ريال سعودي)
    var credit = Decimal.zero;
    var prices = <Map<String, dynamic>>[];
    try {
      credit = Decimal.parse('${await _rpc<dynamic>('upgrade_credit', {'p_store': s['store_id'], 'p_currency': 'SAR'})}');
      prices = List<Map<String, dynamic>>.from(await _sb.schema('app').from('plan_prices').select().eq('currency', 'SAR'));
    } catch (_) {}
    const f = MoneyFormat();
    if (!mounted) return;
    final ref = TextEditingController();
    final extra = TextEditingController(text: '0');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          scrollable: true, // الشاشة القصيرة: الحقول تتمرّر بدل أن تتداخل مع الأزرار
          title: Text('تفعيل / تجديد: ${s['name']}'),
          content: SizedBox(
            width: 360,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              DropdownButtonFormField(
                value: plan,
                decoration: const InputDecoration(labelText: 'الباقة'),
                items: [for (final (code, label) in _plans) DropdownMenuItem(value: code, child: Text(label))],
                onChanged: (v) => set(() => plan = v!),
              ),
              DropdownButtonFormField(
                value: months,
                decoration: const InputDecoration(labelText: 'المدة'),
                items: const [
                  DropdownMenuItem(value: 1, child: Text('شهر')),
                  DropdownMenuItem(value: 3, child: Text('3 أشهر')),
                  DropdownMenuItem(value: 6, child: Text('6 أشهر')),
                  DropdownMenuItem(value: 12, child: Text('سنة')),
                ],
                onChanged: (v) => set(() => months = v!),
              ),
              TextField(controller: extra, decoration: const InputDecoration(labelText: 'فروع إضافية'), keyboardType: TextInputType.number),
              TextField(controller: ref, decoration: const InputDecoration(labelText: 'مرجع الدفع (رقم الحوالة…)')),
              const SizedBox(height: 12),
              Builder(builder: (_) {
                final price = _priceFor(prices, plan, months);
                final useCredit = plan != 'local' && credit > Decimal.zero;
                final due = price == null ? null : (useCredit ? price - credit : price);
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (price != null) Text('السعر: ${f.amount(price, 'SAR', withSymbol: true)}'),
                  if (useCredit) Text('خصم ما بقي من المحلية: ${f.amount(credit, 'SAR', withSymbol: true)} — تبدأ الباقة فوراً'),
                  if (due != null)
                    Text('المطلوب: ${f.amount(due < Decimal.zero ? Decimal.zero : due, 'SAR', withSymbol: true)}',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                ]);
              }),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رجوع')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تفعيل')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      await _rpc('activate_subscription', {
        'p_store': s['store_id'],
        'p_plan': plan,
        'p_months': months,
        'p_payment_ref': ref.text.trim().isEmpty ? null : ref.text.trim(),
        'p_extra_branches': int.tryParse(extra.text) ?? 0,
      });
      await _load();
    } catch (e) {
      if (mounted) _err(context, e);
    }
  }

  /// إذن نقل لمرة واحدة (DECISIONS §6): صاحب البقالة يكمل من جواله عبر «استعادة بقالتي»
  Future<void> _grantPermit(Map<String, dynamic> s) async {
    final reason = TextEditingController();
    var skipPassword = false;
    var hours = 48;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          scrollable: true, // الشاشة القصيرة: الحقول تتمرّر بدل أن تتداخل مع الأزرار
          title: Text('سماح بنقل اشتراك ${s['name']}'),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('تأكد من صاحب البقالة أولاً (الوكيل، اسم البقالة والمالك، تقريب الديون، أو البطاقة). '
                  'بعد السماح يفتح «استعادة بقالتي» على جواله الجديد ويتحقق عبر واتساب على ${s['owner_phone']}.',
                  style: TextStyle(color: context.adm.textMuted)),
              const SizedBox(height: 12),
              TextField(
                controller: reason,
                decoration: const InputDecoration(labelText: 'السبب وكيف تأكدت منه (يُسجَّل)'),
                maxLines: 2,
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: skipPassword,
                onChanged: (v) => set(() => skipPassword = v ?? false),
                title: const Text('نسي كلمة مرور البقالة'),
                subtitle: const Text('لا تُطلب منه، ويختار كلمة جديدة عند النقل'),
              ),
              DropdownButtonFormField(
                value: hours,
                decoration: const InputDecoration(labelText: 'صالح لمدة'),
                items: const [
                  DropdownMenuItem(value: 24, child: Text('يوم')),
                  DropdownMenuItem(value: 48, child: Text('يومين')),
                  DropdownMenuItem(value: 168, child: Text('أسبوع')),
                ],
                onChanged: (v) => set(() => hours = v!),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رجوع')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('سماح')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      final r = await _rpc<dynamic>('admin_grant_transfer', {
        'p_store': s['store_id'],
        'p_reason': reason.text,
        'p_skip_password': skipPassword,
        'p_hours': hours,
      });
      if (!mounted) return;
      final exp = intl.DateFormat('d MMMM، h:mm a', 'ar').format(DateTime.parse(r['expires_at']).toLocal());
      _ok(context, 'سُمح بالنقل حتى $exp — يكمل صاحب البقالة من «استعادة بقالتي»');
    } catch (e) {
      if (mounted) _err(context, e);
    }
  }

  /// نسي كلمة المرور (DECISIONS §9ب): واتساب وحده لا يكفي، فيمر عبر الدعم.
  /// صاحب البقالة يكمل من «نسيت كلمة المرور» بالتحقق عبر واتساب.
  Future<void> _grantReset(Map<String, dynamic> s) async {
    final reason = TextEditingController();
    var hours = 48;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          scrollable: true, // الشاشة القصيرة: الحقول تتمرّر بدل أن تتداخل مع الأزرار
          title: Text('سماح باستعادة كلمة مرور ${s['name']}'),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('تأكد من صاحب البقالة أولاً (الوكيل، اسم البقالة والمالك، تقريب الديون، أو البطاقة). '
                  'بعد السماح يفتح «نسيت كلمة المرور» ويتحقق عبر واتساب على ${s['owner_phone']} ويختار كلمة جديدة.',
                  style: TextStyle(color: context.adm.textMuted)),
              const SizedBox(height: 12),
              TextField(
                controller: reason,
                decoration: const InputDecoration(labelText: 'السبب وكيف تأكدت منه (يُسجَّل)'),
                maxLines: 2,
              ),
              DropdownButtonFormField(
                value: hours,
                decoration: const InputDecoration(labelText: 'صالح لمدة'),
                items: const [
                  DropdownMenuItem(value: 24, child: Text('يوم')),
                  DropdownMenuItem(value: 48, child: Text('يومين')),
                  DropdownMenuItem(value: 168, child: Text('أسبوع')),
                ],
                onChanged: (v) => set(() => hours = v!),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رجوع')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('سماح')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      final r = await _rpc<dynamic>('admin_grant_password_reset', {
        'p_store': s['store_id'],
        'p_reason': reason.text,
        'p_hours': hours,
      });
      if (!mounted) return;
      final exp = intl.DateFormat('d MMMM، h:mm a', 'ar').format(DateTime.parse(r['expires_at']).toLocal());
      _ok(context, 'سُمح باستعادة كلمة المرور حتى $exp — يكمل صاحب البقالة من «نسيت كلمة المرور»');
    } catch (e) {
      if (mounted) _err(context, e);
    }
  }

  /// سبب مكتوب (يُسجَّل) — null = تراجع
  Future<String?> _askReason(String title, String hint, {Widget? extra}) async {
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true, // الشاشة القصيرة: الحقول تتمرّر بدل أن تتداخل مع الأزرار
        title: Text(title),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(hint, style: TextStyle(color: context.adm.textMuted)),
            const SizedBox(height: 12),
            if (extra != null) extra,
            TextField(controller: c, maxLines: 2, decoration: const InputDecoration(labelText: 'السبب وكيف تأكدت منه (يُسجَّل)')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رجوع')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تأكيد')),
        ],
      ),
    );
    return ok == true ? c.text : null;
  }

  /// أجهزة البقالة (DECISIONS §9ب): الإبلاغ عن جهاز مسروق عبر الدعم، ورفع قفل الـ 24 ساعة
  Future<void> _devices(Map<String, dynamic> s) async {
    Map<String, dynamic>? data;
    var loading = false;
    final dt = intl.DateFormat('d/M h:mm a', 'ar');
    Future<void> load(void Function(void Function()) set) async {
      loading = true;
      try {
        final r = await _rpc<dynamic>('admin_store_devices', {'p_store': s['store_id']});
        set(() => data = (r as Map).cast<String, dynamic>());
      } catch (e) {
        if (mounted) _err(context, e);
      } finally {
        loading = false;
      }
    }

    String state(Map<String, dynamic> d) {
      if (d['stolen_at'] != null) {
        final by = switch (d['stolen_by']) { 'support' => 'بإبلاغ الدعم', 'restore' => 'من الاسترجاع', _ => 'بإبلاغ المالك' };
        final q = (d['quarantined'] ?? 0) as num;
        return 'مسروق ($by) — فُقد ${dt.format(DateTime.parse(d['lost_at']).toLocal())}${q > 0 ? ' · $q في الحجر' : ''}';
      }
      if (d['revoked_at'] != null) return 'ملغى';
      if (d['approved'] != true) return 'بانتظار الاعتماد';
      if (d['last_sync_at'] == null) return 'لم يتزامن';
      return 'آخر مزامنة ${dt.format(DateTime.parse(d['last_sync_at']).toLocal())}';
    }

    Future<void> report(Map<String, dynamic> d, void Function(void Function()) set) async {
      var hours = 0;
      final reason = await _askReason(
        'إبلاغ عن «${d['label'] ?? 'الجهاز'}» مسروقاً',
        'يُوقف الجهاز، ويخرج كل مستخدمي البقالة من كل الأجهزة، ويُحجز ما يرفعه، وقفل 24 ساعة. '
            'المالك يراجع المحجوز من تطبيقه.',
        extra: StatefulBuilder(
          builder: (_, setH) => DropdownButtonFormField<int>(
            value: hours,
            decoration: const InputDecoration(labelText: 'متى فُقد؟'),
            items: const [
              DropdownMenuItem(value: 0, child: Text('الآن')),
              DropdownMenuItem(value: 1, child: Text('قبل ساعة')),
              DropdownMenuItem(value: 3, child: Text('قبل 3 ساعات')),
              DropdownMenuItem(value: 12, child: Text('قبل 12 ساعة')),
              DropdownMenuItem(value: 24, child: Text('أمس')),
            ],
            onChanged: (v) => setH(() => hours = v ?? 0),
          ),
        ),
      );
      if (reason == null) return;
      try {
        final r = await _rpc<dynamic>('admin_report_stolen', {
          'p_device': d['id'],
          'p_lost_at': DateTime.now().subtract(Duration(hours: hours)).toUtc().toIso8601String(),
          'p_reason': reason,
        });
        if (mounted) _ok(context, 'تم الإبلاغ — خرجت ${r['signed_out']} جلسة');
        await load(set);
      } catch (e) {
        if (mounted) _err(context, e);
      }
    }

    Future<void> unlock(void Function(void Function()) set) async {
      final reason = await _askReason('رفع القفل', 'تأكد أن من يطلب هو صاحب البقالة فعلاً.');
      if (reason == null) return;
      try {
        await _rpc<dynamic>('admin_unlock', {'p_store': s['store_id'], 'p_reason': reason});
        if (mounted) _ok(context, 'رُفع القفل');
        await load(set);
      } catch (e) {
        if (mounted) _err(context, e);
      }
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        if (data == null && !loading) load(set);
        final devices = (data?['devices'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
        final locked = data?['locked_until'];
        return AlertDialog(
          title: Text('أجهزة ${s['name']}'),
          content: SizedBox(
            width: 540,
            child: data == null
                ? const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()))
                : SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      if (locked != null)
                        Card(
                          color: context.adm.debtBg,
                          child: ListTile(
                            leading: Icon(Icons.lock_clock, color: context.adm.debt),
                            title: Text('مقفلة حتى ${dt.format(DateTime.parse(locked).toLocal())}'),
                            subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              const Text('بعد بلاغ سرقة: لا نقل ذاتي ولا اعتماد أجهزة جديدة'),
                              TextButton.icon(
                                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                                onPressed: () => unlock(set),
                                icon: const Icon(Icons.lock_open, size: 18),
                                label: const Text('رفع القفل'),
                              ),
                            ]),
                          ),
                        ),
                      if (devices.isEmpty) Text('لا أجهزة', style: TextStyle(color: context.adm.textMuted)),
                      for (final d in devices)
                        ListTile(
                          leading: CircleAvatar(child: Text('${d['letter'] ?? '?'}')),
                          title: Text('${d['label'] ?? 'جهاز'}'),
                          subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(state(d),
                                style: TextStyle(color: d['stolen_at'] != null ? context.adm.debt : context.adm.textMuted)),
                            if (d['stolen_at'] == null && d['revoked_at'] == null)
                              TextButton.icon(
                                style: TextButton.styleFrom(padding: EdgeInsets.zero, foregroundColor: context.adm.debt),
                                onPressed: () => report(d, set),
                                icon: const Icon(Icons.phonelink_erase, size: 18),
                                label: const Text('إبلاغ عن سرقة'),
                              ),
                          ]),
                        ),
                    ]),
                  ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق'))],
        );
      }),
    );
  }

  /// فقد الرقم أو واتساب: الرقم الجديد يصير رقم البقالة ورقم الدخول
  Future<void> _changePhone(Map<String, dynamic> s) async {
    final phone = TextEditingController();
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true, // الشاشة القصيرة: الحقول تتمرّر بدل أن تتداخل مع الأزرار
        title: Text('تغيير رقم ${s['name']}'),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('الرقم الحالي: ${s['owner_phone']}. بعد التغيير: التحقق عبر واتساب واسترجاع النسخ والدخول '
                '(له ولموظفيه) كلها بالرقم الجديد. تأكد من صاحب البقالة أولاً.',
                style: TextStyle(color: context.adm.textMuted)),
            const SizedBox(height: 12),
            TextField(
              controller: phone,
              textDirection: TextDirection.ltr,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'الرقم الجديد'),
            ),
            TextField(
              controller: reason,
              decoration: const InputDecoration(labelText: 'السبب وكيف تأكدت منه (يُسجَّل)'),
              maxLines: 2,
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رجوع')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تغيير الرقم')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final r = await _sb.functions.invoke('admin-change-phone',
          body: {'store_id': s['store_id'], 'new_phone': phone.text, 'reason': reason.text});
      if (!mounted) return;
      _ok(context, 'رقم البقالة الآن ${(r.data as Map)['phone']}');
    } catch (e) {
      if (mounted) _err(context, e);
    }
    await _load(); // حتى عند الفشل: الرقم قد يكون تغيّر وبقي تحديث حساب الدخول
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    bool expired(Map<String, dynamic> r) => r['expires_at'] != null && DateTime.parse(r['expires_at']).isBefore(now);
    final rows = (_rows ?? const <Map<String, dynamic>>[])
        .where((r) => _q.isEmpty || '${r['name']}'.contains(_q) || '${r['owner_phone']}'.contains(_q))
        .where((r) => switch (_filter) {
              'cloud' => r['plan_code'] != 'local' && r['plan_code'] != 'trial',
              'local' => r['plan_code'] == 'local',
              'trial' => r['plan_code'] == 'trial',
              'expired' => expired(r),
              'suspended' => r['status'] == 'suspended',
              _ => true,
            })
        .toList();
    final pad = MediaQuery.sizeOf(context).width >= 980 ? 32.0 : 16.0;
    return Column(children: [
      Padding(
        padding: EdgeInsets.fromLTRB(pad, 4, pad, 10),
        child: Row(children: [
          Expanded(
            child: TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'بحث بالاسم أو الرقم'),
              onChanged: (v) => setState(() => _q = v),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filledTonal(onPressed: _load, icon: const Icon(Icons.refresh), tooltip: 'تحديث'),
        ]),
      ),
      Padding(
        padding: EdgeInsets.fromLTRB(pad, 0, pad, 10),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            for (final (k, label) in const [
              ('all', 'الكل'),
              ('cloud', 'سحابية'),
              ('local', 'محلية'),
              ('trial', 'تجربة'),
              ('expired', 'منتهية'),
              ('suspended', 'موقوفة'),
            ])
              ChoiceChip(
                label: Text(k == 'all' ? '$label (${_rows?.length ?? 0})' : label),
                selected: _filter == k,
                onSelected: (_) => setState(() => _filter = k),
              ),
          ]),
        ),
      ),
      Expanded(
        child: _rows == null
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(pad, 0, pad, 24),
                child: Card(
                  margin: EdgeInsets.zero,
                  clipBehavior: Clip.antiAlias,
                  child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    columns: const [
                      DataColumn(label: Text('البقالة')),
                      DataColumn(label: Text('الرقم')),
                      DataColumn(label: Text('الباقة')),
                      DataColumn(label: Text('تنتهي')),
                      DataColumn(label: Text('فروع')),
                      DataColumn(label: Text('زبائن')),
                      DataColumn(label: Text('مستخدمون')),
                      DataColumn(label: Text('آخر حركة')),
                    ],
                    rows: [
                      for (final r in rows)
                        DataRow(
                          color: WidgetStatePropertyAll(r['status'] == 'suspended' ? context.adm.debtBg : null),
                          cells: [
                            DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                              PopupMenuButton<String>(
                                tooltip: 'إجراءات',
                                icon: const Icon(Icons.more_vert, size: 20),
                                onSelected: (a) => switch (a) {
                                  'activate' => _activate(r),
                                  'permit' => _grantPermit(r),
                                  'phone' => _changePhone(r),
                                  'reset' => _grantReset(r),
                                  'devices' => _devices(r),
                                  'addons' => showAddonsDialog(context, r),
                                  _ => _toggleStatus(r),
                                },
                                itemBuilder: (_) => [
                                  const PopupMenuItem(value: 'activate', child: Text('تفعيل / تجديد الاشتراك')),
                                  const PopupMenuItem(value: 'addons', child: Text('الإضافات (فروع، مستخدمون، أجهزة، رابط الكشف)')),
                                  if (r['plan_code'] == 'local')
                                    const PopupMenuItem(value: 'permit', child: Text('سماح بنقل الاشتراك لجوال جديد')),
                                  const PopupMenuItem(value: 'reset', child: Text('سماح باستعادة كلمة المرور')),
                                  const PopupMenuItem(value: 'devices', child: Text('الأجهزة والإبلاغ عن سرقة')),
                                  const PopupMenuItem(value: 'phone', child: Text('تغيير رقم البقالة')),
                                  PopupMenuItem(
                                    value: 'status',
                                    child: Text(r['status'] == 'suspended' ? 'إعادة تفعيل البقالة' : 'إيقاف البقالة',
                                        style: TextStyle(color: r['status'] == 'suspended' ? context.adm.paid : context.adm.debt)),
                                  ),
                                ],
                              ),
                              Text('${r['name']}${r['status'] == 'suspended' ? ' (موقوفة)' : ''}'),
                            ])),
                            DataCell(SelectableText('${r['owner_phone']}')),
                            DataCell(Text(_planName(r['plan_code']))),
                            DataCell(Text(
                              r['expires_at'] == null ? '—' : _dt.format(DateTime.parse(r['expires_at']).toLocal()),
                              style: TextStyle(
                                  color: r['expires_at'] != null && DateTime.parse(r['expires_at']).isBefore(DateTime.now())
                                      ? context.adm.debt
                                      : null),
                            )),
                            DataCell(Text('${r['branches']}')),
                            DataCell(Text('${r['customers']}')),
                            DataCell(Text('${r['users']}')),
                            DataCell(Text(r['last_tx_at'] == null ? '—' : _dt.format(DateTime.parse(r['last_tx_at']).toLocal()))),
                          ],
                        ),
                    ],
                  ),
                ),
                ),
              ),
      ),
    ]);
  }
}

class CodesPage extends StatefulWidget {
  const CodesPage({super.key});
  @override
  State<CodesPage> createState() => _CodesPageState();
}

class _CodesPageState extends State<CodesPage> {
  String _plan = 'cloud';
  int _months = 12;
  final _count = TextEditingController(text: '10');
  final _agent = TextEditingController();
  List<String> _new = const [];
  List<Map<String, dynamic>> _all = const [];

  Future<void> _load() async {
    final r = await _sb.schema('app').from('activation_codes').select().order('created_at', ascending: false).limit(300);
    if (mounted) setState(() => _all = List<Map<String, dynamic>>.from(r));
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.fromLTRB(24, 4, 24, 32), children: [
        const Text('توليد أكواد تفعيل (تُباع عند المندوبين)', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SizedBox(
            width: 200,
            child: DropdownButtonFormField(
              value: _plan,
              decoration: const InputDecoration(labelText: 'الباقة'),
              items: [for (final (code, _) in _plans) DropdownMenuItem(value: code, child: Text(_planName(code)))],
              onChanged: (v) => setState(() => _plan = v!),
            ),
          ),
          SizedBox(
            width: 140,
            child: DropdownButtonFormField(
              value: _months,
              decoration: const InputDecoration(labelText: 'المدة'),
              items: const [
                DropdownMenuItem(value: 1, child: Text('شهر')),
                DropdownMenuItem(value: 3, child: Text('3 أشهر')),
                DropdownMenuItem(value: 12, child: Text('سنة')),
              ],
              onChanged: (v) => setState(() => _months = v!),
            ),
          ),
          SizedBox(width: 100, child: TextField(controller: _count, decoration: const InputDecoration(labelText: 'العدد'))),
          SizedBox(width: 200, child: TextField(controller: _agent, decoration: const InputDecoration(labelText: 'المندوب'))),
          FilledButton(
            onPressed: () async {
              try {
                final r = await _rpc<List<dynamic>>('generate_codes', {
                  'p_plan': _plan,
                  'p_months': _months,
                  'p_count': int.tryParse(_count.text) ?? 1,
                  'p_agent': _agent.text.trim().isEmpty ? null : _agent.text.trim(),
                });
                setState(() => _new = r.map((e) => e is Map ? e.values.first.toString() : e.toString()).toList());
                await _load();
              } catch (e) {
                if (context.mounted) _err(context, e);
              }
            },
            child: const Text('توليد'),
          ),
        ]),
        if (_new.isNotEmpty) ...[
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  const Expanded(child: Text('الأكواد الجديدة', style: TextStyle(fontWeight: FontWeight.w700))),
                  TextButton.icon(
                    onPressed: () => Clipboard.setData(ClipboardData(text: _new.join('\n'))),
                    icon: const Icon(Icons.copy),
                    label: const Text('نسخ الكل'),
                  ),
                ]),
                SelectableText(_new.join('\n'), style: const TextStyle(fontFamily: 'monospace', fontSize: 16)),
              ]),
            ),
          ),
        ],
        const SizedBox(height: 24),
        const Text('كل الأكواد', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        for (final c in _all)
          ListTile(
            dense: true,
            title: Text('${_dashed('${c['code']}')} · ${_planName(c['plan_code'])} · ${c['months']} شهر',
                style: const TextStyle(fontFamily: 'monospace')),
            subtitle: Text('${c['agent'] ?? ''}'),
            trailing: Text(c['redeemed_at'] == null ? 'متاح' : 'مستخدم',
                style: TextStyle(color: c['redeemed_at'] == null ? context.adm.paid : context.adm.textMuted)),
          ),
      ]);
}

class AlertsPage extends StatefulWidget {
  const AlertsPage({super.key});
  @override
  State<AlertsPage> createState() => _AlertsPageState();
}

class _AlertsPageState extends State<AlertsPage> {
  List<Map<String, dynamic>> _rows = const [];
  Future<void> _load() async {
    final r = await _sb.schema('app').from('integrity_alerts').select().eq('resolved', false).order('at', ascending: false);
    if (mounted) setState(() => _rows = List<Map<String, dynamic>>.from(r));
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.fromLTRB(24, 4, 24, 32), children: [
        Text('سلسلة بصمات مكسورة = تعديل مباشر على قاعدة البيانات. عدم تطابق رصيد = خلل يحتاج مراجعة.',
            style: TextStyle(color: context.adm.textMuted)),
        const SizedBox(height: 12),
        if (_rows.isEmpty) Text('لا توجد تنبيهات ✓', style: TextStyle(color: context.adm.paid, fontSize: 16)),
        for (final a in _rows)
          Card(
            child: ListTile(
              leading: Icon(a['kind'] == 'chain_broken' ? Icons.link_off : Icons.balance, color: context.adm.debt),
              title: Text(a['kind'] == 'chain_broken' ? 'سلسلة بصمات مكسورة' : 'رصيد غير مطابق'),
              subtitle: SelectableText('${a['store_id']} · ${a['details']}'),
              trailing: TextButton(
                onPressed: () async {
                  await _rpc('admin_resolve_alert', {'p_id': a['id']});
                  await _load();
                },
                child: const Text('تمت المراجعة'),
              ),
            ),
          ),
      ]);
}

/// سجل نقل الاشتراكات وأذونات الدعم وتغييرات الرقم (DECISIONS §6)
class TransfersPage extends StatefulWidget {
  const TransfersPage({super.key});
  @override
  State<TransfersPage> createState() => _TransfersPageState();
}

class _TransfersPageState extends State<TransfersPage> {
  List<Map<String, dynamic>>? _rows;
  final _dt = intl.DateFormat('yyyy/MM/dd h:mm a', 'ar');

  Future<void> _load() async {
    try {
      final r = await _rpc<List<dynamic>>('admin_transfers');
      if (mounted) setState(() => _rows = List<Map<String, dynamic>>.from(r));
    } catch (e) {
      if (mounted) _err(context, e);
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  (IconData, String, String) _describe(Map<String, dynamic> e) => switch (e['kind']) {
        'transfer' => (
            Icons.phonelink_setup,
            e['via'] == 'support' ? 'نقل بإذن الدعم' : 'نقل ذاتي',
            'من الجهاز ${e['from_letter'] ?? '—'} إلى ${e['to_letter']}${e['reason'] != null ? ' · ${e['reason']}' : ''}',
          ),
        'permit' => (
            Icons.verified_user_outlined,
            '${e['purpose'] == 'password' ? 'إذن استعادة كلمة المرور' : 'إذن نقل${e['skip_password'] == true ? ' (بلا كلمة مرور)' : ''}'} — ${switch (e['state']) {
              'active' => 'ساري حتى ${_dt.format(DateTime.parse(e['expires_at']).toLocal())}',
              'used' => 'استُخدم',
              'revoked' => 'أُلغي',
              _ => 'انتهى',
            }}',
            '${e['reason']}',
          ),
        'stolen' => (
            Icons.phonelink_erase,
            'بلاغ جوال مسروق أو مفقود (${e['letter']}) — ${switch (e['by']) {
              'support' => 'من الدعم',
              'restore' => 'من الاسترجاع',
              _ => 'من المالك',
            }}',
            'فُقد ${_dt.format(DateTime.parse(e['lost_at']).toLocal())}'
                '${e['locked_until'] != null && DateTime.parse(e['locked_until']).isAfter(DateTime.now()) ? ' · مقفل حتى ${_dt.format(DateTime.parse(e['locked_until']).toLocal())}' : ''}'
                '${(e['quarantined'] ?? 0) > 0 ? ' · ${e['quarantined']} حركة في الحجر' : ''}'
                '${e['reason'] != null ? ' · ${e['reason']}' : ''}',
          ),
        'unlock' => (Icons.lock_open, 'رفع القفل', '${e['reason']}'),
        _ => (Icons.sim_card_outlined, 'تغيير الرقم', 'من ${e['old_phone']} إلى ${e['phone']} · ${e['reason']}'),
      };

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.fromLTRB(24, 4, 24, 32), children: [
        Row(children: [
          const Spacer(),
          IconButton(onPressed: _load, icon: const Icon(Icons.refresh), tooltip: 'تحديث'),
        ]),
        Text('نقلتان في السنة لكل بقالة ذاتياً؛ ما زاد بإذن من «البقالات» ← إجراءات ← «سماح بنقل الاشتراك».',
            style: TextStyle(color: context.adm.textMuted)),
        const SizedBox(height: 12),
        if (_rows == null) const Center(child: CircularProgressIndicator()),
        if (_rows != null && _rows!.isEmpty) Text('لا توجد عمليات نقل بعد', style: TextStyle(color: context.adm.textMuted)),
        for (final e in _rows ?? const <Map<String, dynamic>>[])
          Builder(builder: (context) {
            final (icon, title, sub) = _describe(e);
            final active = e['kind'] == 'permit' && e['state'] == 'active';
            return Card(
              child: ListTile(
                leading: Icon(icon, color: active ? context.adm.paid : context.adm.textMuted),
                title: Text('${e['store_name']} · $title'),
                subtitle: Text('${_dt.format(DateTime.parse(e['at']).toLocal())} · ${e['phone']}\n$sub'),
                isThreeLine: true,
                trailing: active
                    ? TextButton(
                        onPressed: () async {
                          try {
                            await _rpc('admin_revoke_transfer_permit', {'p_id': e['id']});
                            await _load();
                          } catch (err) {
                            if (context.mounted) _err(context, err);
                          }
                        },
                        child: Text('إلغاء الإذن', style: TextStyle(color: context.adm.debt)),
                      )
                    : null,
              ),
            );
          }),
      ]);
}

// ---------------------------------------------------------------------------
// الإضافات المدفوعة (DECISIONS §10)
// ---------------------------------------------------------------------------
const _addonKinds = [
  ('branch', 'فرع إضافي', Icons.account_tree_outlined),
  ('user', 'مستخدم إضافي', Icons.person_add_alt_outlined),
  ('device', 'جهاز إضافي', Icons.phone_android_outlined),
  ('statement_link', 'رابط الكشف (للمحلية)', Icons.link_rounded),
];

String _addonName(Object? k) => _addonKinds.where((e) => e.$1 == k).map((e) => e.$2).firstOrNull ?? '$k';

/// إضافات بقالة: عرض السارية والمنتهية، منح إضافة بعد الدفع، وإلغاء بسبب
Future<void> showAddonsDialog(BuildContext context, Map<String, dynamic> s) async {
  Map<String, dynamic>? data;
  var loading = false;
  final dt = intl.DateFormat('yyyy/MM/dd');
  final isLocal = s['plan_code'] == 'local';

  Future<void> load(void Function(void Function()) set) async {
    loading = true;
    try {
      final r = await _rpc<dynamic>('admin_store_addons', {'p_store': s['store_id']});
      set(() => data = (r as Map).cast<String, dynamic>());
    } catch (e) {
      if (context.mounted) _err(context, e);
    } finally {
      loading = false;
    }
  }

  Future<void> grant(void Function(void Function()) set) async {
    var kind = isLocal ? 'statement_link' : 'user';
    var months = 12;
    final qty = TextEditingController(text: '1');
    final ref = TextEditingController();
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          scrollable: true, // الشاشة القصيرة: الحقول تتمرّر بدل أن تتداخل مع الأزرار
          title: Text('منح إضافة: ${s['name']}'),
          content: SizedBox(
            width: 400,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              DropdownButtonFormField<String>(
                value: kind,
                decoration: const InputDecoration(labelText: 'الإضافة'),
                items: [
                  for (final (k, label, icon) in _addonKinds)
                    if (isLocal ? k == 'statement_link' : k != 'statement_link')
                      DropdownMenuItem(value: k, child: Row(children: [Icon(icon, size: 18), const SizedBox(width: 8), Text(label)])),
                ],
                onChanged: (v) => setD(() => kind = v!),
              ),
              const SizedBox(height: 12),
              if (kind != 'statement_link') ...[
                TextField(controller: qty, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'الكمية')),
                const SizedBox(height: 12),
              ],
              DropdownButtonFormField<int>(
                value: months,
                decoration: const InputDecoration(labelText: 'المدة'),
                items: const [
                  DropdownMenuItem(value: 1, child: Text('شهر')),
                  DropdownMenuItem(value: 3, child: Text('3 أشهر')),
                  DropdownMenuItem(value: 6, child: Text('6 أشهر')),
                  DropdownMenuItem(value: 12, child: Text('سنة')),
                ],
                onChanged: (v) => setD(() => months = v!),
              ),
              const SizedBox(height: 12),
              TextField(controller: ref, decoration: const InputDecoration(labelText: 'مرجع الدفع (رقم الحوالة…)')),
              const SizedBox(height: 12),
              TextField(controller: note, decoration: const InputDecoration(labelText: 'ملاحظة (اختياري)')),
              const SizedBox(height: 8),
              Text('تبدأ الآن. السعر من «الأسعار» ولا يظهر للبقالة.', style: TextStyle(color: ctx.adm.textMuted, fontSize: 13)),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رجوع')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('منح')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      await _rpc('admin_grant_addon', {
        'p_store': s['store_id'],
        'p_kind': kind,
        'p_qty': kind == 'statement_link' ? 1 : (int.tryParse(qty.text.trim()) ?? 0),
        'p_months': months,
        'p_payment_ref': ref.text.trim(),
        'p_note': note.text.trim(),
      });
      if (context.mounted) _ok(context, 'مُنحت الإضافة');
      await load(set);
    } catch (e) {
      if (context.mounted) _err(context, e);
    }
  }

  Future<void> cancel(Map<String, dynamic> a, void Function(void Function()) set) async {
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true, // الشاشة القصيرة: الحقول تتمرّر بدل أن تتداخل مع الأزرار
        title: Text('إلغاء ${_addonName(a['kind'])}؟'),
        content: SizedBox(
          width: 380,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('ما أُضيف بها (فروع أو مستخدمون) لا يُحذف، لكن لا يمكن إضافة جديد فوق الحد.',
                style: TextStyle(color: ctx.adm.textMuted)),
            const SizedBox(height: 12),
            TextField(controller: c, decoration: const InputDecoration(labelText: 'السبب (يُسجَّل)')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رجوع')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: ctx.adm.debt),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('إلغاء الإضافة'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _rpc('admin_cancel_addon', {'p_id': a['id'], 'p_reason': c.text});
      await load(set);
    } catch (e) {
      if (context.mounted) _err(context, e);
    }
  }

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
      if (data == null && !loading) load(set);
      final items = (data?['items'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
      final l = (data?['limits'] as Map?)?.cast<String, dynamic>();
      String lim(Object? v) => v == null ? 'بلا حد' : '$v';
      return AlertDialog(
        title: Text('إضافات ${s['name']}'),
        content: SizedBox(
          width: 560,
          child: data == null
              ? const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()))
              : SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if (l != null)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(color: ctx.adm.primaryLight, borderRadius: BorderRadius.circular(12)),
                        child: Text(
                          'الحدود الآن (الباقة + الإضافات): الفروع ${lim(l['branches'])} · المستخدمون ${lim(l['users'])} · '
                          'الأجهزة ${lim(l['devices'])} · رابط الكشف ${data!['statement_link'] == true ? 'متاح' : 'غير متاح'}',
                          style: TextStyle(color: ctx.adm.primaryDark, fontWeight: FontWeight.w500),
                        ),
                      ),
                    const SizedBox(height: 12),
                    if (items.isEmpty) Text('لا إضافات بعد', style: TextStyle(color: ctx.adm.textMuted)),
                    for (final a in items)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(_addonKinds.where((e) => e.$1 == a['kind']).map((e) => e.$3).firstOrNull ?? Icons.extension,
                            color: a['active'] == true ? ctx.adm.paid : ctx.adm.textMuted),
                        title: Text('${_addonName(a['kind'])}${a['kind'] == 'statement_link' ? '' : ' × ${a['qty']}'}'),
                        subtitle: Text([
                          '${dt.format(DateTime.parse(a['starts_at']).toLocal())} ← ${dt.format(DateTime.parse(a['expires_at']).toLocal())}',
                          if (a['cancelled_at'] != null) 'ملغاة: ${a['cancel_reason']}'
                          else if (a['active'] != true) 'منتهية',
                          if (a['payment_ref'] != null) 'الدفع: ${a['payment_ref']}',
                        ].join(' · ')),
                        trailing: a['active'] == true
                            ? TextButton(
                                onPressed: () => cancel(a, set),
                                child: Text('إلغاء', style: TextStyle(color: ctx.adm.debt)),
                              )
                            : null,
                      ),
                  ]),
                ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق')),
          FilledButton.icon(onPressed: () => grant(set), icon: const Icon(Icons.add), label: const Text('منح إضافة')),
        ],
      );
    }),
  );
}

// ---------------------------------------------------------------------------
// الأسعار: الباقات والإضافات لكل عملة
// ---------------------------------------------------------------------------
class PricesPage extends StatefulWidget {
  const PricesPage({super.key});
  @override
  State<PricesPage> createState() => _PricesPageState();
}

class _PricesPageState extends State<PricesPage> {
  List<Map<String, dynamic>>? _planRows;
  List<Map<String, dynamic>>? _addonRows;

  Future<void> _load() async {
    try {
      final p = await _sb.schema('app').from('plan_prices').select().order('currency').order('yearly_price');
      final a = await _sb.schema('app').from('addon_prices').select().order('currency').order('kind');
      if (mounted) {
        setState(() {
          _planRows = List<Map<String, dynamic>>.from(p);
          _addonRows = List<Map<String, dynamic>>.from(a);
        });
      }
    } catch (e) {
      if (mounted) _err(context, e);
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _edit({required bool addon, Map<String, dynamic>? row}) async {
    var key = row?[addon ? 'kind' : 'plan_code'] as String? ?? (addon ? 'user' : 'cloud');
    final cur = TextEditingController(text: row?['currency'] as String? ?? 'YER');
    final yearly = TextEditingController(text: row == null ? '' : '${row['yearly_price']}');
    final monthly = TextEditingController(text: row?['monthly_price'] == null ? '' : '${row!['monthly_price']}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          scrollable: true, // الشاشة القصيرة: الحقول تتمرّر بدل أن تتداخل مع الأزرار
          title: Text(row == null ? 'سعر جديد' : 'تعديل السعر'),
          content: SizedBox(
            width: 380,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              DropdownButtonFormField<String>(
                value: key,
                decoration: InputDecoration(labelText: addon ? 'الإضافة' : 'الباقة'),
                items: addon
                    ? [for (final (k, label, _) in _addonKinds) DropdownMenuItem(value: k, child: Text(label))]
                    : [for (final (code, _) in _plans) DropdownMenuItem(value: code, child: Text(_planName(code)))],
                onChanged: row == null ? (v) => set(() => key = v!) : null,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: cur,
                enabled: row == null,
                textDirection: TextDirection.ltr,
                decoration: const InputDecoration(labelText: 'العملة (YER، SAR، USD…)'),
              ),
              const SizedBox(height: 12),
              TextField(controller: yearly, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'السعر السنوي')),
              if (!addon) ...[
                const SizedBox(height: 12),
                TextField(
                    controller: monthly,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'السعر الشهري (فارغ = سنوي فقط)')),
              ],
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رجوع')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final y = Decimal.tryParse(yearly.text.trim());
    final m = monthly.text.trim().isEmpty ? null : Decimal.tryParse(monthly.text.trim());
    final c = cur.text.trim().toUpperCase();
    if (y == null || y < Decimal.zero || c.length != 3) {
      if (mounted) _err(context, 'x: اكتب سعراً صحيحاً وعملة من 3 أحرف');
      return;
    }
    try {
      final t = _sb.schema('app').from(addon ? 'addon_prices' : 'plan_prices');
      await t.upsert({
        if (addon) 'kind': key else 'plan_code': key,
        'currency': c,
        'yearly_price': y.toString(),
        if (!addon) 'monthly_price': m?.toString(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });
      await _load();
    } catch (e) {
      if (mounted) _err(context, e);
    }
  }

  Future<void> _delete({required bool addon, required Map<String, dynamic> row}) async {
    try {
      var q = _sb.schema('app').from(addon ? 'addon_prices' : 'plan_prices').delete().eq('currency', row['currency']);
      q = addon ? q.eq('kind', row['kind']) : q.eq('plan_code', row['plan_code']);
      await q;
      await _load();
    } catch (e) {
      if (mounted) _err(context, e);
    }
  }

  Widget _table({required bool addon}) {
    final rows = (addon ? _addonRows : _planRows) ?? const [];
    const f = MoneyFormat();
    String money(Object? v, String cur) => v == null ? '—' : f.amount(Decimal.parse('$v'), cur, withSymbol: true);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: Text(addon ? 'أسعار الإضافات (سنوياً لكل وحدة)' : 'أسعار الباقات',
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            ),
            OutlinedButton.icon(onPressed: () => _edit(addon: addon), icon: const Icon(Icons.add), label: const Text('سعر جديد')),
          ]),
          const SizedBox(height: 8),
          if (rows.isEmpty) Padding(padding: const EdgeInsets.all(12), child: Text('لا أسعار', style: TextStyle(color: context.adm.textMuted))),
          for (final r in rows)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(addon ? _addonName(r['kind']) : _planName(r['plan_code'])),
              subtitle: Text(addon
                  ? '${r['currency']} · ${money(r['yearly_price'], r['currency'])} سنوياً'
                  : '${r['currency']} · ${money(r['yearly_price'], r['currency'])} سنوياً'
                      '${r['monthly_price'] == null ? '' : ' · ${money(r['monthly_price'], r['currency'])} شهرياً'}'),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(onPressed: () => _edit(addon: addon, row: r), icon: const Icon(Icons.edit_outlined), tooltip: 'تعديل'),
                IconButton(
                    onPressed: () => _delete(addon: addon, row: r),
                    icon: Icon(Icons.delete_outline, color: context.adm.debt),
                    tooltip: 'حذف السعر'),
              ]),
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final pad = w >= 980 ? 32.0 : 16.0;
    if (_planRows == null) return const Center(child: CircularProgressIndicator());
    return ListView(padding: EdgeInsets.fromLTRB(pad, 4, pad, 32), children: [
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: context.adm.infoBg, borderRadius: BorderRadius.circular(12)),
        child: Text('الأسعار للوكلاء ولوحة الإدارة فقط — التطبيق لا يعرض أي سعر. '
            'سعّر لكل بلد بعملته (اليمن YER، السعودية SAR…).',
            style: TextStyle(color: context.adm.info)),
      ),
      const SizedBox(height: 14),
      if (w >= 1200)
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: _table(addon: false)),
          const SizedBox(width: 14),
          Expanded(child: _table(addon: true)),
        ])
      else ...[
        _table(addon: false),
        const SizedBox(height: 14),
        _table(addon: true),
      ],
    ]);
  }
}

// ---------------------------------------------------------------------------
// طلبات حذف الحساب
// ---------------------------------------------------------------------------
class DeletionsPage extends StatefulWidget {
  const DeletionsPage({super.key});
  @override
  State<DeletionsPage> createState() => _DeletionsPageState();
}

class _DeletionsPageState extends State<DeletionsPage> {
  List<Map<String, dynamic>>? _rows;
  final _dt = intl.DateFormat('yyyy/MM/dd h:mm a', 'ar');

  Future<void> _load() async {
    try {
      final r = await _rpc<List<dynamic>>('admin_deletion_requests');
      if (mounted) setState(() => _rows = List<Map<String, dynamic>>.from(r));
    } catch (e) {
      if (mounted) _err(context, e);
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _process(Map<String, dynamic> r, bool approve) async {
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true, // الشاشة القصيرة: الحقول تتمرّر بدل أن تتداخل مع الأزرار
        title: Text(approve ? 'تنفيذ حذف ${r['store_name']}؟' : 'رفض طلب ${r['store_name']}'),
        content: SizedBox(
          width: 440,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(
              approve
                  ? 'لا رجعة: تُمحى أسماء الزبائن وأرقامهم، تتوقف الروابط، يُقفل الدخول، تُحذف النسخ الاحتياطية، '
                      'ويُحرَّر رقم البقالة. السجل المالي يبقى بلا أسماء. اتصل بالمالك على ${r['phone']} للتأكد أولاً.'
                  : 'اكتب سبب الرفض — يظهر للمالك في التطبيق.',
              style: TextStyle(color: ctx.adm.textMuted),
            ),
            const SizedBox(height: 12),
            TextField(
                controller: note,
                maxLines: 2,
                decoration: InputDecoration(labelText: approve ? 'كيف تأكدت من المالك (يُسجَّل)' : 'سبب الرفض')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رجوع')),
          FilledButton(
            style: approve ? FilledButton.styleFrom(backgroundColor: ctx.adm.debt) : null,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(approve ? 'حذف نهائياً' : 'رفض'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _rpc('admin_process_deletion', {'p_id': r['id'], 'p_approve': approve, 'p_note': note.text});
      if (mounted) _ok(context, approve ? 'نُفّذ الحذف' : 'رُفض الطلب');
      await _load();
    } catch (e) {
      if (mounted) _err(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final pad = w >= 980 ? 32.0 : 16.0;
    final a = context.adm;
    return ListView(padding: EdgeInsets.fromLTRB(pad, 4, pad, 32), children: [
      Row(children: [
        Expanded(
          child: Text('المالك يطلب من التطبيق: الإعدادات ← حذف الحساب. نفّذ خلال 30 يوماً بعد التأكد منه.',
              style: TextStyle(color: a.textMuted)),
        ),
        IconButton(onPressed: _load, icon: const Icon(Icons.refresh), tooltip: 'تحديث'),
      ]),
      const SizedBox(height: 10),
      if (_rows == null) const Center(child: CircularProgressIndicator()),
      if (_rows != null && _rows!.isEmpty)
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Row(children: [
              Icon(Icons.check_circle_outline, color: a.paid),
              const SizedBox(width: 10),
              const Text('لا توجد طلبات حذف'),
            ]),
          ),
        ),
      for (final r in _rows ?? const <Map<String, dynamic>>[])
        Card(
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
            leading: CircleAvatar(
              backgroundColor: switch (r['status']) { 'pending' => a.warnBg, 'done' => a.debtBg, _ => a.background },
              child: Icon(
                switch (r['status']) {
                  'pending' => Icons.hourglass_top_rounded,
                  'done' => Icons.delete_forever_outlined,
                  'rejected' => Icons.block,
                  _ => Icons.undo
                },
                color: switch (r['status']) { 'pending' => a.warn, 'done' => a.debt, _ => a.textMuted },
              ),
            ),
            title: Text('${r['store_name']} · ${switch (r['status']) {
              'pending' => 'بانتظار المراجعة',
              'done' => 'نُفّذ',
              'rejected' => 'مرفوض',
              _ => 'ألغاه المالك'
            }}'),
            subtitle: Text([
              '${_dt.format(DateTime.parse(r['requested_at']).toLocal())} · ${r['phone']}',
              if (r['reason'] != null) 'السبب: ${r['reason']}',
              if (r['note'] != null) 'ملاحظة الدعم: ${r['note']}',
            ].join('\n')),
            isThreeLine: true,
            trailing: r['status'] == 'pending'
                ? Wrap(spacing: 6, children: [
                    TextButton(onPressed: () => _process(r, false), child: const Text('رفض')),
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: a.debt, minimumSize: const Size(0, 38)),
                      onPressed: () => _process(r, true),
                      child: const Text('تنفيذ الحذف'),
                    ),
                  ])
                : null,
          ),
        ),
    ]);
  }
}
