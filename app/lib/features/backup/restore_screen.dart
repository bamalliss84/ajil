import 'package:ajil_core/ajil_core.dart';
import 'package:decimal/decimal.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' as intl;

import '../../core/config.dart';
import '../../core/theme.dart';
import '../../data/remote/remote_api.dart' show PhoneProof;
import '../../state/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/lost_time.dart';
import '../../widgets/phone_verify.dart';

/// «استعادة بقالتي» على جوال جديد (docs/DECISIONS.md §5) — بلا دعم ولا وكيل:
/// 1) تحقق عبر واتساب  2) النسخ الأحدث أولاً (الأحدث مختارة)  3) «استرجاع» ← المفتاح من الخادم ← الدفتر هنا.
/// بديل: «من ملف» لنسخة أرسلتها لنفسك.
class RestoreScreen extends ConsumerStatefulWidget {
  const RestoreScreen({super.key});
  @override
  ConsumerState<RestoreScreen> createState() => _RestoreScreenState();
}

class _RestoreScreenState extends ConsumerState<RestoreScreen> {
  final _phone = TextEditingController();
  bool _busy = false;
  String? _token;
  List<Map<String, dynamic>> _stores = const [];
  String? _selected; // معرّف النسخة
  DateTime? _lostAt; // الجوال القديم مفقود أو مسروق منذ (§9ب)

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

  Future<void> _open(PhoneProof? proof) async {
    if (proof == null) return;
    await _run(() async {
      final phone = Identity.normalizePhone(_phone.text, countryCode: AppConfig.countryCode);
      final r = await ref.read(sessionProvider).api.restoreOpen(phone, proof);
      final stores = (r['stores'] as List).cast<Map<String, dynamic>>();
      setState(() {
        _token = r['token'] as String;
        _stores = stores;
        _selected = _bestBackup();
      });
    });
  }

  /// نسخة رُفعت بعد وقت الفقد (بلاغ سابق من الخادم، أو الوقت المختار هنا) — قد تكون من السارق
  bool _afterLoss(Map<String, dynamic> b) =>
      b['after_loss'] == true || (_lostAt != null && DateTime.parse('${b['created_at']}').isAfter(_lostAt!));

  /// الأحدث، وبعد الفقد: آخر نسخة قبله
  String? _bestBackup() {
    final all = _stores.expand((s) => (s['backups'] as List)).cast<Map<String, dynamic>>().toList();
    return (all.where((b) => !_afterLoss(b)).firstOrNull ?? all.firstOrNull)?['id'] as String?;
  }

  Future<void> _setLost() async {
    final at = await pickLostTime(context, title: 'متى فقدت جوالك القديم؟');
    if (at == null) return;
    setState(() {
      _lostAt = at;
      _selected = _bestBackup();
    });
  }

  Map<String, dynamic>? _storeOf(String storeId) => _stores.where((st) => st['store_id'] == storeId).firstOrNull;

  /// بقالة مشتركة: نقل الاشتراك لهذا الجوال بكلمة مرور البقالة (DECISIONS §6)، أو بإذن من الدعم.
  /// [newPassword]: إذن الدعم «بلا كلمة مرور» — تختار كلمة جديدة.
  Future<({bool go, String? password, String? newPassword})> _transferStep(Map<String, dynamic>? store) async {
    if (store == null || store['licensed'] != true) return (go: true, password: null, newPassword: null);
    final left = (store['transfers_left'] as num?)?.toInt() ?? 0;
    final permit = store['permit'] as Map<String, dynamic>?;
    if (permit != null && permit['skip_password'] == true) return _newPasswordStep(store);
    if (left <= 0 && permit == null) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('استُخدمت نقلتا هذه السنة'),
          content: const Text('نقل الاشتراك مسموح مرتين في السنة. تواصل مع الوكيل أو الدعم: بعد التأكد منك يسمحون لك بالنقل، ثم ارجع إلى «استعادة بقالتي» وأكمل من هنا.'),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('حسناً'))],
        ),
      );
      return (go: false, password: null, newPassword: null);
    }
    final c = TextEditingController();
    var hide = true;
    final pw = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('نقل الاشتراك لهذا الجوال'),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('اشتراك «${store['store_name']}» ينتقل لهذا الجوال لبقية مدته، والجوال القديم يصير «قراءة فقط» '
                'عند اتصاله بالإنترنت.\n\n'
                '${permit != null ? 'سمح لك الدعم بهذا النقل (لا يُحسب من نقلتي السنة).' : 'متبقٍ لك ${left == 1 ? 'نقلة واحدة' : 'نقلتان'} هذه السنة.'}'),
            const SizedBox(height: 14),
            TextField(
              controller: c,
              autofocus: true,
              obscureText: hide,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(
                labelText: 'كلمة مرور البقالة',
                suffixIcon: IconButton(
                  icon: Icon(hide ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                  onPressed: () => setD(() => hide = !hide),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text('هي التي اخترتها عند شراء الاشتراك. نسيتها؟ تواصل مع الوكيل.',
                style: TextStyle(fontSize: 13, color: context.ajil.textMuted)),
          ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('رجوع')),
            FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('نقل واسترجاع')),
          ],
        ),
      ),
    );
    if (pw == null || pw.isEmpty) return (go: false, password: null, newPassword: null);
    return (go: true, password: pw, newPassword: null);
  }

  /// إذن الدعم بعد نسيان كلمة المرور: كلمة جديدة تصير كلمة مرور البقالة
  Future<({bool go, String? password, String? newPassword})> _newPasswordStep(Map<String, dynamic> store) async {
    final a = TextEditingController();
    final b = TextEditingController();
    String? err;
    final pw = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('نقل الاشتراك بإذن الدعم'),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('سمح لك الدعم بنقل اشتراك «${store['store_name']}» لهذا الجوال، والجوال القديم يصير «قراءة فقط» '
                'عند اتصاله بالإنترنت.\n\nاختر كلمة مرور جديدة للبقالة — تحتاجها لأي نقل قادم.'),
            const SizedBox(height: 14),
            TextField(
              controller: a,
              autofocus: true,
              obscureText: true,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(labelText: 'كلمة المرور الجديدة'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: b,
              obscureText: true,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: 'تأكيد كلمة المرور', errorText: err),
            ),
          ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('رجوع')),
            FilledButton(
              onPressed: () {
                if (a.text.length < 8) return setD(() => err = 'كلمة المرور 8 أحرف على الأقل');
                if (a.text != b.text) return setD(() => err = 'كلمتا المرور غير متطابقتين');
                Navigator.pop(ctx, a.text);
              },
              child: const Text('نقل واسترجاع'),
            ),
          ],
        ),
      ),
    );
    if (pw == null) return (go: false, password: null, newPassword: null);
    return (go: true, password: null, newPassword: pw);
  }

  Future<void> _restoreSelected() async {
    final store = _stores.firstWhere((st) => (st['backups'] as List).any((b) => b['id'] == _selected));
    final step = await _transferStep(store);
    if (!step.go) return;
    await _run(() async {
      final s = ref.read(sessionProvider);
      final file = await s.api.restoreDownload(_token!, _selected!);
      await s.restoreLocal(
          token: _token!,
          file: file,
          key: store['backup_key'] as String,
          password: step.password,
          newPassword: step.newPassword,
          lostAt: _lostAt,
          fromServer: true,
        );
    });
  }

  Future<void> _fromFile() => _run(() async {
        final picked = await FilePicker.platform.pickFiles(withData: true);
        final bytes = picked?.files.single.bytes;
        if (bytes == null) return;
        final meta = BackupFile.readMeta(bytes);
        if (!mounted) return;
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(meta.storeName),
            content: Text(_describe(meta)),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رجوع')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('استرجاع')),
            ],
          ),
        );
        if (ok != true) return;
        final step = await _transferStep(_storeOf(meta.storeId));
        if (!step.go) return;
        final s = ref.read(sessionProvider);
        final key = await s.api.restoreKey(_token!, meta.storeId);
        await s.restoreLocal(
            token: _token!, file: bytes, key: key, password: step.password, newPassword: step.newPassword, lostAt: _lostAt);
      });

  String _describe(BackupMeta m) {
    final f = ref.read(moneyFormatProvider);
    final bal = m.balances.entries
        .where((e) => Decimal.tryParse(e.value) != Decimal.zero)
        .map((e) => f.amount(Decimal.parse(e.value), e.key, withSymbol: true))
        .join(' · ');
    return '${intl.DateFormat('EEEE d MMMM y — h:mm a', 'ar').format(m.createdAt.toLocal())}\n'
        '${m.customers} زبون · ${m.transactions} حركة${bal.isEmpty ? '' : '\nالأرصدة: $bal'}\n${m.deviceLabel}';
  }

  @override
  Widget build(BuildContext context) {
    final t = context.ajil;
    final backups = <(Map<String, dynamic> store, Map<String, dynamic> b)>[
      for (final s in _stores)
        for (final b in (s['backups'] as List).cast<Map<String, dynamic>>()) (s, b),
    ];
    return Scaffold(
      appBar: const AjilHeader(title: 'استعادة بقالتي'),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        InfoStrip(
          icon: Icons.restore_rounded,
          bg: t.primaryLight,
          fg: t.primaryDark,
          text: 'تحقق من رقم البقالة عبر واتساب، ثم اختر النسخة. يحتاج إنترنت.',
        ),
        const SizedBox(height: 18),
        if (_token == null)
          PhoneVerifyBox(phone: _phone, purpose: 'restore', allowSms: false, onChanged: _open)
        else ...[
          if (_stores.any((s) => s['licensed'] == true)) ...[
            SectionCard(
              margin: const EdgeInsets.only(bottom: 14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(_lostAt == null ? 'جوالك القديم سُرق أو ضاع؟' : 'الجوال القديم مفقود منذ ${formatLostTime(_lostAt!)}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(
                    _lostAt == null
                        ? 'أخبرنا متى فقدته: نختار لك آخر نسخة قبل ذلك، ونعلّم ما رُفع بعده، ونقفل نقل الاشتراك 24 ساعة إلا عبر الدعم.'
                        : 'النسخ بعد هذا الوقت مُعلَّمة ⚠، ويُقفل نقل الاشتراك 24 ساعة بعد النقل إلا عبر الدعم.',
                    style: TextStyle(fontSize: 13, color: t.textMuted)),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    onPressed: _busy ? null : _setLost,
                    child: Text(_lostAt == null ? 'نعم، فقدته' : 'تغيير الوقت'),
                  ),
                ),
              ]),
            ),
          ],
          if (backups.isEmpty)
            Text('لا توجد نسخ على خادم آجِل لهذا الرقم. استرجع من ملف أرسلته لنفسك.',
                style: TextStyle(color: t.textMuted))
          else ...[
            Text('النسخ (الأحدث أولاً)', style: TextStyle(fontWeight: FontWeight.w700, color: t.textMuted)),
            const SizedBox(height: 8),
            for (final (s, b) in backups)
              SectionCard(
                margin: const EdgeInsets.only(bottom: 8),
                padding: EdgeInsets.zero,
                child: RadioListTile<String>(
                  value: b['id'] as String,
                  groupValue: _selected,
                  onChanged: _busy ? null : (v) => setState(() => _selected = v),
                  title: Text(s['store_name'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_describe(BackupMeta.fromJson(Map<String, dynamic>.from(b['meta'] as Map)))),
                    if (_afterLoss(b))
                      Text('⚠ بعد وقت الفقد — قد تكون من الجوال المفقود',
                          style: TextStyle(color: t.debt, fontWeight: FontWeight.w700)),
                  ]),
                ),
              ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _busy || _selected == null ? null : _restoreSelected,
              child: const Text('استرجاع'),
            ),
          ],
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _busy ? null : _fromFile,
            icon: const Icon(Icons.file_open_outlined),
            label: const Text('من ملف'),
          ),
        ],
        if (_busy) const Padding(padding: EdgeInsets.only(top: 16), child: Center(child: CircularProgressIndicator())),
      ]),
    );
  }
}
