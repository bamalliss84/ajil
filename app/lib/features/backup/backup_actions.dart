import 'dart:typed_data';

import 'package:ajil_core/ajil_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' as intl;
import 'package:share_plus/share_plus.dart';

import '../../state/providers.dart';
import '../../widgets/common.dart';

/// اسم ملف النسخة: آجل-<البقالة>-<التاريخ>.ajil
String backupFileName(BackupMeta m) {
  final safe = m.storeName.replaceAll(RegExp(r'[\\/:*?"<>|\s]+'), '-');
  return 'آجل-$safe-${intl.DateFormat('yyyy-MM-dd-HHmm').format(m.createdAt.toLocal())}.${BackupFile.extension}';
}

/// «نسخ الآن»: تُنشأ النسخة وتُرفع للخادم إن توفر النت، وإلا نعرض إرسالها لنفسك
Future<void> backupNowUi(BuildContext context, WidgetRef ref) async {
  final s = ref.read(sessionProvider);
  try {
    final r = await s.backupNow();
    if (!context.mounted) return;
    if (r.uploaded) {
      showOk(context, 'حُفظت نسخة مشفّرة على خادم آجِل');
      return;
    }
    final share = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('لم تُرفع النسخة'),
        content: Text(AjilError.isConnectivity(r.error)
            ? 'لا يوجد اتصال الآن. تُرفع تلقائياً عند توفر النت — أو أرسلها لنفسك في واتساب الآن.'
            : '${AjilError.parse(r.error).message}\n\nيمكنك إرسال النسخة لنفسك في واتساب.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('لاحقاً')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('أرسلها لنفسي')),
        ],
      ),
    );
    if (share == true) await _share(r.file, r.meta);
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}

/// «أرسل نسخة لنفسك»: الملف مشفّر — لا يُفتح إلا بعد التحقق من رقمك عند الاسترجاع
Future<void> shareBackupUi(BuildContext context, WidgetRef ref) async {
  try {
    final r = await ref.read(sessionProvider).backupNow();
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
