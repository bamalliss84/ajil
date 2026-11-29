import 'package:flutter/material.dart';
import 'package:intl/intl.dart' as intl;

/// «متى فقدت الجوال؟» (DECISIONS §9ب): خيارات سريعة أو وقت محدد. null = تراجع.
/// كل ما وصل من الجوال بعد هذا الوقت يُعرض للمراجعة، والنسخ بعده تُعلَّم.
Future<DateTime?> pickLostTime(BuildContext context, {String title = 'متى فقدت الجوال؟'}) async {
  final now = DateTime.now();
  final morning = DateTime(now.year, now.month, now.day, 6);
  final options = <(String, DateTime)>[
    ('الآن', now),
    ('قبل ساعة', now.subtract(const Duration(hours: 1))),
    ('قبل 3 ساعات', now.subtract(const Duration(hours: 3))),
    if (morning.isBefore(now)) ('منذ الصباح (6 صباحاً)', morning),
    ('أمس', now.subtract(const Duration(days: 1))),
  ];
  final picked = await showDialog<Object>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: Text(title),
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Text('إن لم تكن متأكداً اختر وقتاً أبكر — ما وصل من الجوال بعده يُعرض عليك لتقرر فيه.'),
        ),
        for (final (label, at) in options)
          SimpleDialogOption(onPressed: () => Navigator.pop(ctx, at), child: Text(label)),
        SimpleDialogOption(onPressed: () => Navigator.pop(ctx, 'custom'), child: const Text('وقت آخر…')),
      ],
    ),
  );
  if (picked is DateTime) return picked;
  if (picked != 'custom' || !context.mounted) return null;
  final day = await showDatePicker(
    context: context,
    initialDate: now,
    firstDate: now.subtract(const Duration(days: 89)),
    lastDate: now,
  );
  if (day == null || !context.mounted) return null;
  final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(now));
  if (time == null) return null;
  final at = DateTime(day.year, day.month, day.day, time.hour, time.minute);
  return at.isAfter(now) ? now : at;
}

String formatLostTime(DateTime at) => intl.DateFormat('EEEE d MMMM — h:mm a', 'ar').format(at.toLocal());
