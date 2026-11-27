import 'dart:async';
import 'dart:typed_data';

import 'package:ajil_core/ajil_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme.dart';
import '../../services/local_backup.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';

/// اسم ملف النسخة: آجل-<البقالة>-<التاريخ>.ajil
String backupFileName(BackupMeta m) => LocalBackup.fileName(m);

/// «نسخ الآن»: نافذة تقدّم مثل التحميل (تجهيز ← خادم آجِل ← Google Drive) ثم النتيجة
Future<void> backupNowUi(BuildContext context, WidgetRef ref) async {
  final s = ref.read(sessionProvider);
  final progress = ValueNotifier<_Progress>(_Progress(BackupStep.prepare, null));
  final withDrive = s.driveEmail != null && !s.driveNeedsReconnect;
  unawaited(showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(canPop: false, child: _ProgressDialog(progress, withDrive: withDrive, driveEmail: s.driveEmail)),
  ));
  try {
    final r = await s.backupNow(onProgress: (step, f) => progress.value = _Progress(step, f));
    await Future<void>.delayed(const Duration(milliseconds: 600)); // يرى المستخدم 100٪
    if (!context.mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    final failed = !r.uploaded || (withDrive && !r.driveUploaded);
    if (!failed) {
      showOk(context, withDrive ? 'حُفظت النسخة على خادم آجِل وفي Google Drive' : 'حُفظت نسخة مشفّرة على خادم آجِل');
      return;
    }
    final share = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(r.uploaded || r.driveUploaded ? 'حُفظت النسخة جزئياً' : 'لم تُرفع النسخة'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _ResultLine('خادم آجِل', r.uploaded, r.error),
          if (withDrive) _ResultLine('Google Drive', r.driveUploaded, r.driveError),
          const SizedBox(height: 12),
          const Text('تُعاد المحاولة تلقائياً عند توفر النت — أو أرسل النسخة لنفسك الآن.'),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('لاحقاً')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('أرسلها لنفسي')),
        ],
      ),
    );
    if (share == true) await _share(r.file, r.meta);
  } catch (e) {
    if (context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      showError(context, e);
    }
  } finally {
    progress.dispose();
  }
}

/// ربط Google Drive أو فكّه (الإعدادات)
Future<void> driveUi(BuildContext context, WidgetRef ref) async {
  final s = ref.read(sessionProvider);
  if (s.driveEmail != null && s.driveNeedsReconnect) {
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('اربط Google Drive من جديد'),
        content: Text('توقف الحفظ في Drive على هذا الجوال (بعد الاسترجاع أو مسح بيانات التطبيق). '
            'اختر الحساب ${s.driveEmail} وضع علامة ✓ بجانب Google Drive.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('لاحقاً')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('ربط')),
        ],
      ),
    );
    if (go != true || !context.mounted) return;
  } else if (s.driveEmail != null) {
    final off = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Google Drive'),
        content: Text('تُحفظ نسخة يومية مشفّرة في مجلد «آجِل — نسخ احتياطية» على ${s.driveEmail}.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('إلغاء الربط')),
          FilledButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('حسناً')),
        ],
      ),
    );
    if (off == true) {
      await s.disconnectDrive();
      if (context.mounted) showOk(context, 'أُلغي ربط Google Drive — النسخ على خادم آجِل مستمرة');
    }
    return;
  }
  try {
    final email = await s.connectDrive();
    if (!context.mounted) return;
    showOk(context, 'رُبط Google Drive: $email');
    await backupNowUi(context, ref); // أول نسخة الآن
  } catch (e) {
    if (context.mounted && AjilError.parse(e).code != 'drive_canceled') showError(context, e);
  }
}

/// «أرسل نسخة لنفسك»: الملف مشفّر — لا يُفتح إلا بعد التحقق من رقمك عند الاسترجاع
Future<void> shareBackupUi(BuildContext context, WidgetRef ref) async {
  try {
    final r = await ref.read(sessionProvider).backupNow(upload: false, toDrive: false);
    await _share(r.file, r.meta);
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}

Future<void> _share(List<int> file, BackupMeta meta) => Share.shareXFiles(
      [XFile.fromData(Uint8List.fromList(file), name: backupFileName(meta), mimeType: 'application/octet-stream')],
      fileNameOverrides: [backupFileName(meta)],
      text: 'نسخة دفتر ${meta.storeName} — آجِل (مشفّرة). احفظها: تستعيد بها بقالتك على جوال جديد.',
    );

class _Progress {
  _Progress(this.step, this.fraction);
  final BackupStep step;
  final double? fraction;
}

class _ProgressDialog extends StatefulWidget {
  const _ProgressDialog(this.progress, {required this.withDrive, this.driveEmail});
  final ValueNotifier<_Progress> progress;
  final bool withDrive;
  final String? driveEmail;

  @override
  State<_ProgressDialog> createState() => _ProgressDialogState();
}

class _ProgressDialogState extends State<_ProgressDialog> {
  // النسبة الظاهرة تتقدّم بسلاسة داخل كل مرحلة (رفع الخادم لا يعطي نسبة، فتزحف نحو نهاية المرحلة)
  double _shown = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 60), (_) => _tick());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// حدود كل مرحلة من الشريط الكلي
  (double, double) _range(BackupStep step) {
    final serverEnd = widget.withDrive ? 0.5 : 1.0;
    return switch (step) {
      BackupStep.prepare => (0, 0.15),
      BackupStep.server => (0.15, serverEnd),
      BackupStep.drive => (0.5, 1.0),
      BackupStep.done => (1.0, 1.0),
    };
  }

  void _tick() {
    final p = widget.progress.value;
    final (a, b) = _range(p.step);
    double target;
    if (p.step == BackupStep.done) {
      target = 1;
    } else if (p.fraction != null) {
      target = a + (b - a) * p.fraction!;
    } else {
      // بلا نسبة معروفة: يقترب من 90٪ من المرحلة ولا يبلغ نهايتها
      target = _shown < a ? a : _shown + (a + (b - a) * 0.9 - _shown) * 0.04;
    }
    final next = target < _shown ? _shown : _shown + (target - _shown) * 0.35;
    if ((next - _shown).abs() > 0.001 || p.step == BackupStep.done) {
      setState(() => _shown = next.clamp(0.0, 1.0));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ajil;
    return ValueListenableBuilder<_Progress>(
      valueListenable: widget.progress,
      builder: (context, p, _) {
        final done = p.step == BackupStep.done;
        final pct = (_shown * 100).round();
        return AlertDialog(
          title: Text(done ? 'اكتمل النسخ' : 'جارٍ النسخ الاحتياطي…'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(value: _shown, minHeight: 10, backgroundColor: c.track, color: c.primary),
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 48,
                child: Text('$pct٪',
                    textAlign: TextAlign.end, style: TextStyle(fontWeight: FontWeight.w700, color: c.text, fontSize: 15)),
              ),
            ]),
            const SizedBox(height: 16),
            _StepLine('تجهيز الدفتر وتشفيره', _state(p.step, BackupStep.prepare)),
            _StepLine('الرفع إلى خادم آجِل', _state(p.step, BackupStep.server)),
            if (widget.withDrive)
              _StepLine(
                  'الرفع إلى Google Drive${p.step == BackupStep.drive && p.fraction != null ? ' ${(p.fraction! * 100).round()}٪' : ''}',
                  _state(p.step, BackupStep.drive),
                  sub: widget.driveEmail),
          ]),
        );
      },
    );
  }

  static int _state(BackupStep now, BackupStep line) =>
      now == BackupStep.done || now.index > line.index ? 2 : (now == line ? 1 : 0);
}

class _StepLine extends StatelessWidget {
  const _StepLine(this.text, this.state, {this.sub});
  final String text;
  final int state; // 0 لم تبدأ، 1 جارية، 2 انتهت
  final String? sub;

  @override
  Widget build(BuildContext context) {
    final c = context.ajil;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        SizedBox(
          width: 22,
          height: 22,
          child: switch (state) {
            2 => Icon(Icons.check_circle_rounded, color: c.paid, size: 22),
            1 => Padding(padding: const EdgeInsets.all(3), child: CircularProgressIndicator(strokeWidth: 2.5, color: c.primary)),
            _ => Icon(Icons.radio_button_unchecked_rounded, color: c.dotEmpty, size: 22),
          },
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(text, style: TextStyle(fontSize: 14.5, color: state == 0 ? c.textMuted : c.text)),
            if (sub != null) Text(sub!, textDirection: TextDirection.ltr, style: TextStyle(fontSize: 12, color: c.textMuted)),
          ]),
        ),
      ]),
    );
  }
}

class _ResultLine extends StatelessWidget {
  const _ResultLine(this.label, this.ok, this.error);
  final String label;
  final bool ok;
  final Object? error;

  @override
  Widget build(BuildContext context) {
    final c = context.ajil;
    final why = ok ? 'تم' : (error == null || AjilError.isConnectivity(error) ? 'لا يوجد اتصال' : AjilError.parse(error).message);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(ok ? Icons.check_circle_rounded : Icons.error_outline_rounded, size: 20, color: ok ? c.paid : c.debt),
        const SizedBox(width: 8),
        Expanded(child: Text('$label: $why', style: TextStyle(fontSize: 14, color: c.text))),
      ]),
    );
  }
}
