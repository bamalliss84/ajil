import 'dart:async';
import 'dart:convert';

import 'package:ajil_core/ajil_core.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;

import '../data/local/db.dart';

/// نسخة تلقائية في Google Drive الخاص بصاحب البقالة (DECISIONS §5).
/// الصلاحية `drive.file`: التطبيق يرى فقط الملفات التي أنشأها — لا يقرأ بقية ملفات المستخدم.
/// يحتاج OAuth client لـ Android في Google Cloud (الحزمة app.ajil.ajil + بصمة SHA-1) — وإلا `drive_not_configured`.
class DriveBackup {
  DriveBackup(this.db);
  final AppDatabase db;

  static const _scopes = ['https://www.googleapis.com/auth/drive.file'];
  static const folderName = 'آجِل — نسخ احتياطية';
  static const keep = 14; // أحدث 14 نسخة في المجلد، الأقدم إلى سلة المهملات

  static const _kEmail = 'drive_email';
  static const _kFolder = 'drive_folder_id';
  static const _kLast = 'drive_last_upload_at';

  final _gsi = GoogleSignIn(scopes: _scopes);

  Future<String?> connectedEmail() async {
    final v = await db.kvGet(_kEmail);
    return v == null || v.isEmpty ? null : v;
  }

  Future<DateTime?> lastUploadAt() async => DateTime.tryParse(await db.kvGet(_kLast) ?? '');

  /// هل ما زال دخول Google قائماً لهذا التطبيق؟ (يضيع بمسح بيانات التطبيق أو الاسترجاع على جوال آخر)
  /// true = قائم، false = يحتاج ربطاً من جديد، null = لا نعرف الآن (لا نت أو خطأ مؤقت)
  Future<bool?> stillSignedIn() async {
    if (await connectedEmail() == null) return null;
    if (_gsi.currentUser != null) return true;
    try {
      return await _gsi.signInSilently(reAuthenticate: false) != null;
    } on PlatformException catch (e) {
      // sign_in_required = لا دخول محفوظ (مسح البيانات)؛ غير ذلك (لا نت، خطأ مؤقت) لا نحكم
      return e.code == 'sign_in_required' || e.code == 'sign_in_failed' && _map(e).code != 'offline' ? false : null;
    } catch (_) {
      return null;
    }
  }

  /// يختار المستخدم حساب Google ويوافق على الصلاحية ← البريد المربوط
  Future<String> connect() async {
    GoogleSignInAccount? acct;
    try {
      await _gsi.signOut(); // ليظهر اختيار الحساب دائماً
      acct = await _gsi.signIn();
    } on PlatformException catch (e) {
      throw _map(e);
    }
    if (acct == null) throw const AjilError('drive_canceled', 'لم يُختر حساب Google');
    // Google يعرض خانة Drive غير مُعلَّمة: إن لم يعلّمها المالك نطلبها مرة ثانية بشرح واضح
    var granted = false;
    try {
      granted = await _gsi.requestScopes(_scopes);
    } on PlatformException catch (e) {
      throw _map(e);
    }
    if (!granted) {
      await _gsi.signOut();
      throw const AjilError('drive_scope_denied',
          'لم تُعلَّم خانة Google Drive — اضغط «ربط Google Drive» مرة أخرى وضع علامة ✓ بجانب Google Drive');
    }
    await db.kvSet(_kEmail, acct.email);
    await db.kvSet(_kFolder, '');
    return acct.email;
  }

  Future<void> disconnect() async {
    try {
      await _gsi.disconnect();
    } catch (_) {}
    await db.kvSet(_kEmail, '');
    await db.kvSet(_kFolder, '');
  }

  Future<Map<String, String>> _auth() async {
    GoogleSignInAccount? acct = _gsi.currentUser;
    try {
      acct ??= await _gsi.signInSilently(reAuthenticate: false);
    } on PlatformException catch (e) {
      throw _map(e);
    }
    if (acct == null) throw const AjilError('drive_signed_out', 'انتهى ربط Google Drive — اربطه من جديد من الإعدادات');
    return acct.authHeaders;
  }

  /// يرفع الملف إلى مجلد آجِل في Drive. [onProgress] من 0 إلى 1 حسب البايتات المرسلة.
  Future<void> upload(String name, Uint8List bytes, {void Function(double)? onProgress}) async {
    final headers = await _auth();
    final folder = await _folder(headers);

    const boundary = 'ajil-backup-boundary';
    final head = utf8.encode('--$boundary\r\n'
        'Content-Type: application/json; charset=UTF-8\r\n\r\n'
        '${jsonEncode({'name': name, 'parents': [folder], 'mimeType': 'application/octet-stream'})}\r\n'
        '--$boundary\r\n'
        'Content-Type: application/octet-stream\r\n\r\n');
    final tail = utf8.encode('\r\n--$boundary--\r\n');
    final total = head.length + bytes.length + tail.length;

    final req = http.StreamedRequest(
        'POST', Uri.parse('https://www.googleapis.com/upload/drive/v3/files?uploadType=multipart&fields=id'))
      ..headers.addAll(headers)
      ..headers['Content-Type'] = 'multipart/related; boundary=$boundary'
      ..contentLength = total;
    final client = http.Client();
    try {
      final resF = client.send(req);
      var sent = 0;
      void push(List<int> chunk) {
        req.sink.add(chunk);
        sent += chunk.length;
        onProgress?.call(sent / total);
      }

      push(head);
      const step = 16 * 1024;
      for (var i = 0; i < bytes.length; i += step) {
        push(bytes.sublist(i, i + step > bytes.length ? bytes.length : i + step));
        await Future<void>.delayed(Duration.zero); // يسمح للواجهة بالتحديث
      }
      push(tail);
      await req.sink.close();
      final res = await http.Response.fromStream(await resF.timeout(const Duration(minutes: 2)));
      if (res.statusCode == 404 && res.body.contains('notFound')) {
        await db.kvSet(_kFolder, ''); // المجلد حُذف من Drive: يُنشأ في المرة القادمة
      }
      _check(res);
    } finally {
      client.close();
    }
    await db.kvSet(_kLast, DateTime.now().toUtc().toIso8601String());
    try {
      await _prune(headers, folder);
    } catch (_) {
      // التنظيف ليس ضرورياً لنجاح النسخة
    }
  }

  Future<String> _folder(Map<String, String> headers) async {
    final saved = await db.kvGet(_kFolder);
    if (saved != null && saved.isNotEmpty) return saved;
    final q = "name = '$folderName' and mimeType = 'application/vnd.google-apps.folder' and trashed = false";
    final found = await http.get(
        Uri.https('www.googleapis.com', '/drive/v3/files', {'q': q, 'fields': 'files(id)', 'spaces': 'drive'}),
        headers: headers);
    _check(found);
    final files = (jsonDecode(found.body)['files'] as List);
    String id;
    if (files.isNotEmpty) {
      id = files.first['id'] as String;
    } else {
      final made = await http.post(Uri.parse('https://www.googleapis.com/drive/v3/files?fields=id'),
          headers: {...headers, 'Content-Type': 'application/json'},
          body: jsonEncode({'name': folderName, 'mimeType': 'application/vnd.google-apps.folder'}));
      _check(made);
      id = jsonDecode(made.body)['id'] as String;
    }
    await db.kvSet(_kFolder, id);
    return id;
  }

  /// أحدث [keep] نسخة تبقى، والأقدم إلى سلة مهملات Drive (لا حذف نهائي)
  Future<void> _prune(Map<String, String> headers, String folder) async {
    final res = await http.get(
        Uri.https('www.googleapis.com', '/drive/v3/files', {
          'q': "'$folder' in parents and trashed = false",
          'orderBy': 'createdTime desc',
          'fields': 'files(id)',
          'pageSize': '100',
        }),
        headers: headers);
    _check(res);
    final files = (jsonDecode(res.body)['files'] as List).skip(keep);
    for (final f in files) {
      await http.patch(Uri.parse('https://www.googleapis.com/drive/v3/files/${f['id']}'),
          headers: {...headers, 'Content-Type': 'application/json'}, body: jsonEncode({'trashed': true}));
    }
  }

  static void _check(http.Response r) {
    if (r.statusCode >= 200 && r.statusCode < 300) return;
    if (r.statusCode == 401 || r.statusCode == 403) {
      throw AjilError('drive_denied', 'رفض Google Drive الطلب (${r.statusCode}) — اربط الحساب من جديد');
    }
    if (r.statusCode == 507 || r.body.contains('storageQuotaExceeded')) {
      throw const AjilError('drive_full', 'مساحة Google Drive ممتلئة');
    }
    throw AjilError('drive_failed', 'تعذّر الرفع إلى Google Drive (${r.statusCode})');
  }

  static AjilError _map(PlatformException e) {
    final m = '${e.code} ${e.message}';
    if (m.contains('ApiException: 10') || m.contains('DEVELOPER_ERROR')) {
      return const AjilError('drive_not_configured',
          'الحفظ في Google Drive غير متاح الآن — دفترك محفوظ تلقائياً على خادم آجِل');
    }
    if (m.contains('network') || m.contains('ApiException: 7')) {
      return const AjilError('offline', 'لا يوجد اتصال بالإنترنت');
    }
    if (e.code == 'sign_in_canceled' || m.contains('12501')) {
      return const AjilError('drive_canceled', 'لم يُختر حساب Google');
    }
    return AjilError('drive_failed', 'تعذّر الربط مع Google: ${e.message ?? e.code}');
  }
}
