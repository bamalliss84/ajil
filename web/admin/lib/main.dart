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
  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: SizedBox(
            width: 380,
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Text('آجِل — إدارة المنصة', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 16),
                  TextField(controller: _email, decoration: const InputDecoration(labelText: 'البريد')),
                  TextField(controller: _pw, obscureText: true, decoration: const InputDecoration(labelText: 'كلمة المرور')),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: () async {
                      try {
                        await _sb.auth.signInWithPassword(email: _email.text.trim(), password: _pw.text);
                      } catch (e) {
                        if (context.mounted) _err(context, e);
                      }
                    },
                    child: const Text('دخول'),
                  ),
                ]),
              ),
            ),
          ),
        ),
      );
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _i = 0;
  @override
  Widget build(BuildContext context) => Scaffold(
        body: Row(children: [
          NavigationRail(
            selectedIndex: _i,
            labelType: NavigationRailLabelType.all,
            onDestinationSelected: (i) => setState(() => _i = i),
            leading: IconButton(
              onPressed: () => adminTheme.value = adminTheme.value.id == AdminTheme.ocean.id ? AdminTheme.classic : AdminTheme.ocean,
              icon: Icon(Icons.palette_outlined, color: context.adm.onHeader),
              tooltip: 'المظهر: ${context.adm.nameAr}',
            ),
            trailing:
                IconButton(onPressed: () => _sb.auth.signOut(), icon: Icon(Icons.logout, color: context.adm.onHeader), tooltip: 'خروج'),
            destinations: const [
              NavigationRailDestination(icon: Icon(Icons.dashboard_outlined), label: Text('الملخص')),
              NavigationRailDestination(icon: Icon(Icons.store_outlined), label: Text('البقالات')),
              NavigationRailDestination(icon: Icon(Icons.qr_code_2), label: Text('الأكواد')),
              NavigationRailDestination(icon: Icon(Icons.health_and_safety_outlined), label: Text('السلامة')),
              NavigationRailDestination(icon: Icon(Icons.swap_horiz), label: Text('النقل')),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(
              child: [const SummaryPage(), const StoresPage(), const CodesPage(), const AlertsPage(), const TransfersPage()][_i]),
        ]),
      );
}

class SummaryPage extends StatelessWidget {
  const SummaryPage({super.key});
  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: _rpc<Map<String, dynamic>>('admin_summary'),
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text(AjilError.parse(snap.error).message));
          final s = snap.data;
          if (s == null) return const Center(child: CircularProgressIndicator());
          final f = const MoneyFormat();
          final cards = [
            ('البقالات', '${s['stores']}'),
            ('مشتركون يدفعون', '${s['paying']}'),
            ('في التجربة', '${s['trial']}'),
            ('منتهية', '${s['expired']}'),
            ('تنتهي خلال 7 أيام', '${s['expiring_7d']}'),
            ('الدخل الشهري المتوقع', f.amount(Decimal.parse('${s['mrr']}'), '${s['mrr_currency'] ?? 'SAR'}', withSymbol: true)),
            ('حركات اليوم', '${s['tx_today']}'),
            ('تنبيهات سلامة مفتوحة', '${s['open_alerts']}'),
          ];
          return GridView.count(
            padding: const EdgeInsets.all(24),
            crossAxisCount: MediaQuery.sizeOf(context).width > 1100 ? 4 : 2,
            childAspectRatio: 2.4,
            mainAxisSpacing: 16,
            crossAxisSpacing: 16,
            children: [
              for (final (k, v) in cards)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                      Text(k, style: TextStyle(color: context.adm.textMuted)),
                      Text(v, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
                    ]),
                  ),
                ),
            ],
          );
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
    final rows = (_rows ?? const <Map<String, dynamic>>[])
        .where((r) => _q.isEmpty || '${r['name']}'.contains(_q) || '${r['owner_phone']}'.contains(_q))
        .toList();
    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(16),
        child: Row(children: [
          Expanded(
            child: TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'بحث بالاسم أو الرقم'),
              onChanged: (v) => setState(() => _q = v),
            ),
          ),
          IconButton(onPressed: _load, icon: const Icon(Icons.refresh), tooltip: 'تحديث'),
        ]),
      ),
      Expanded(
        child: _rows == null
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 16),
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
                                  _ => _toggleStatus(r),
                                },
                                itemBuilder: (_) => [
                                  const PopupMenuItem(value: 'activate', child: Text('تفعيل / تجديد الاشتراك')),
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
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(24), children: [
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
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(24), children: [
        const Text('تنبيهات سلامة البيانات (الفحص اليومي)', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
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
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(24), children: [
        Row(children: [
          const Expanded(child: Text('النقل وأذونات الدعم', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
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
