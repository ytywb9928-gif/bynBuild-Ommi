import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'notify.dart';
import 'templates.dart';

// ───────────────────────── أخطاء ─────────────────────────
class AppError implements Exception {
  final String msg;
  final bool auth;
  final int? code;
  AppError(this.msg, {this.auth = false, this.code});
  @override
  String toString() => msg;
}

String errText(Object e) {
  if (e is AppError) return e.msg;
  if (e is SocketException || e is http.ClientException) {
    return 'لا يوجد اتصال بالإنترنت أو تعذّر الوصول إلى الخادم.';
  }
  if (e is TimeoutException) return 'انتهت مهلة الاتصال، حاول مرة أخرى.';
  if (e is HandshakeException) return 'تعذّر إنشاء اتصال آمن. تحقق من الإنترنت والتاريخ والوقت.';
  if (e is FormatException) return 'ورد رد غير مفهوم من الخادم. حاول مرة أخرى.';
  return 'حدث خطأ غير متوقع: $e';
}

/// Client ID لتطبيق GitHub OAuth (Device Flow). يُحقن وقت البناء من متغيّر المستودع GH_CLIENT_ID
/// (أو ضعه هنا مباشرة). هو معرّف عام وليس سرًّا، ويُعدّ مرة واحدة فقط من المطوّر وليس من المستخدم.
const String kGithubClientId = String.fromEnvironment('GH_CLIENT_ID');

/// رابط العودة الخاص بالتطبيق (Deep Link) بعد تفويض OpenRouter.
const String kOrCallback = 'appforge://openrouter/callback';
const String kAiModel = 'openrouter/free';
const List<String> kAiFallback = ['openrouter/free', 'meta-llama/llama-3.3-70b-instruct:free'];
const int kMaxTokens = 3500;

class DeviceCode {
  final String deviceCode, userCode, uri;
  final int interval, expiresIn;
  DeviceCode(this.deviceCode, this.userCode, this.uri, this.interval, this.expiresIn);
}

// ───────────────────────── الجلسة: الربط المحفوظ للأبد ─────────────────────────
class Session extends ChangeNotifier {
  Session._();
  static final Session i = Session._();

  late SharedPreferences prefs;
  String token = '', login = '', aiKey = '';
  bool _cancel = false;
  bool orPending = false;
  String? linkError;
  String _lastCode = '';
  String ghClientId = '';
  bool _deviceDone = false;

  /// Client ID المحقون وقت البناء (GH_CLIENT_ID) له الأولوية، وإلا المحفوظ يدويًا.
  String get clientId => kGithubClientId.isNotEmpty ? kGithubClientId : ghClientId;

  bool get ghLinked => token.isNotEmpty;
  bool get aiLinked => aiKey.isNotEmpty;
  bool get ready => ghLinked && aiLinked;

  Future<void> load() async {
    prefs = await SharedPreferences.getInstance();
    token = prefs.getString('token') ?? '';
    login = prefs.getString('login') ?? '';
    aiKey = prefs.getString('aiKey') ?? '';
    ghClientId = prefs.getString('ghClientId') ?? '';
  }

  Future<void> _persist() async {
    await prefs.setString('token', token);
    await prefs.setString('login', login);
    await prefs.setString('aiKey', aiKey);
  }

  /// يتأكد بصمت أن الربطين ما زالا صالحين (لا يمسح شيئًا عند انقطاع الإنترنت).
  Future<void> validate() async {
    if (token.isNotEmpty) {
      try {
        final r = await http.get(Uri.parse('https://api.github.com/user'), headers: {'Authorization': 'Bearer $token', 'Accept': 'application/vnd.github+json'}).timeout(const Duration(seconds: 15));
        if (r.statusCode == 401) {
          token = '';
          login = '';
          await _persist();
          notifyListeners();
        }
      } catch (_) {}
    }
    if (aiKey.isNotEmpty) {
      try {
        final r = await http.get(Uri.parse('https://openrouter.ai/api/v1/auth/key'), headers: {'Authorization': 'Bearer $aiKey'}).timeout(const Duration(seconds: 15));
        if (r.statusCode == 401) {
          aiKey = '';
          await _persist();
          notifyListeners();
        }
      } catch (_) {}
    }
  }

  Future<void> unlinkGithub() async {
    token = '';
    login = '';
    await _persist();
    notifyListeners();
  }

  Future<void> unlinkAi() async {
    aiKey = '';
    await _persist();
    notifyListeners();
  }

  // ── GitHub Device Flow ──
  Future<void> saveClientId(String input) async {
    final v = input.replaceAll(RegExp(r'\s+'), '');
    if (!RegExp(r'^[A-Za-z0-9._-]{8,}$').hasMatch(v)) throw AppError('الـ Client ID غير صحيح. انسخه كاملًا من إعدادات GitHub OAuth App.');
    ghClientId = v;
    await prefs.setString('ghClientId', v);
    notifyListeners();
  }

  Future<DeviceCode> startDevice() async {
    _cancel = false;
    _deviceDone = false;
    if (clientId.isEmpty) throw AppError('أدخل الـ Client ID أو التوكن في الأسفل لإتمام ربط GitHub.');
    http.Response res;
    try {
      res = await http
          .post(Uri.parse('https://github.com/login/device/code'),
              headers: {'Accept': 'application/json', 'Content-Type': 'application/json'},
              body: jsonEncode({'client_id': clientId, 'scope': 'repo workflow'}))
          .timeout(const Duration(seconds: 30));
    } on TimeoutException {
      throw AppError('انتهت مهلة الاتصال. تحقق من الإنترنت وأعد المحاولة.');
    } on SocketException {
      throw AppError('لا يوجد اتصال بالإنترنت.');
    } on http.ClientException {
      throw AppError('لا يوجد اتصال بالإنترنت.');
    }
    dynamic j;
    try {
      j = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      throw AppError('رد غير مفهوم من GitHub (${res.statusCode}).');
    }
    if (j is! Map || j['device_code'] == null) {
      final e = (j is Map ? (j['error_description'] ?? j['error']) : null)?.toString() ?? 'فشل بدء الربط.';
      throw AppError('GitHub: $e\nتأكد أن Device Flow مفعّل في إعدادات تطبيق OAuth.');
    }
    return DeviceCode(
      j['device_code'].toString(),
      j['user_code'].toString(),
      (j['verification_uri'] ?? 'https://github.com/login/device').toString(),
      (j['interval'] as num?)?.toInt() ?? 5,
      (j['expires_in'] as num?)?.toInt() ?? 900,
    );
  }

  void cancelDevice() => _cancel = true;

  /// خطوة تحقق واحدة: 'ok' نجاح، 'pending' بانتظار الموافقة، 'slow' أبطئ.
  Future<String> _deviceStep(DeviceCode d) async {
    final res = await http
        .post(Uri.parse('https://github.com/login/oauth/access_token'),
            headers: {'Accept': 'application/json', 'Content-Type': 'application/json'},
            body: jsonEncode({
              'client_id': clientId,
              'device_code': d.deviceCode,
              'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
            }))
        .timeout(const Duration(seconds: 30));
    dynamic j;
    try {
      j = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      return 'pending';
    }
    if (j is! Map) return 'pending';
    final t = j['access_token']?.toString();
    if (t != null && t.isNotEmpty) {
      await _acceptToken(t);
      _deviceDone = true;
      return 'ok';
    }
    switch (j['error']) {
      case 'authorization_pending':
        return 'pending';
      case 'slow_down':
        return 'slow';
      case 'expired_token':
        throw AppError('انتهت صلاحية الكود. أعد المحاولة.');
      case 'access_denied':
        throw AppError('تم رفض الطلب من GitHub.');
      default:
        throw AppError('GitHub: ${j['error_description'] ?? j['error'] ?? 'خطأ'}');
    }
  }

  /// زر «إتمام التحقق»: فحص فوري لحالة الموافقة.
  Future<bool> checkDeviceNow(DeviceCode d) async {
    if (_deviceDone) return true;
    try {
      return await _deviceStep(d) == 'ok';
    } on TimeoutException {
      throw AppError('انتهت مهلة الاتصال. تحقق من الإنترنت وأعد المحاولة.');
    } on SocketException {
      throw AppError('لا يوجد اتصال بالإنترنت.');
    } on http.ClientException {
      throw AppError('لا يوجد اتصال بالإنترنت.');
    }
  }

  Future<void> pollDevice(DeviceCode d) async {
    var wait = d.interval < 5 ? 5 : d.interval;
    final end = DateTime.now().add(Duration(seconds: d.expiresIn));
    while (DateTime.now().isBefore(end)) {
      await Future.delayed(Duration(seconds: wait));
      if (_deviceDone) return;
      if (_cancel) throw AppError('تم إلغاء الربط.');
      String r;
      try {
        r = await _deviceStep(d);
      } on SocketException {
        continue;
      } on TimeoutException {
        continue;
      } on http.ClientException {
        continue;
      }
      if (r == 'ok') return;
      if (r == 'slow') wait += 5;
    }
    throw AppError('انتهت صلاحية الكود. أعد المحاولة.');
  }

  /// ربط سريع بـ Personal Access Token (صلاحيات repo و workflow).
  Future<void> linkGithubToken(String input) async {
    final t = input.replaceAll(RegExp(r'\s+'), '');
    if (t.isEmpty) throw AppError('الصق التوكن أولًا.');
    try {
      await _acceptToken(t);
    } on TimeoutException {
      throw AppError('انتهت مهلة الاتصال. تحقق من الإنترنت وأعد المحاولة.');
    } on SocketException {
      throw AppError('لا يوجد اتصال بالإنترنت.');
    } on http.ClientException {
      throw AppError('لا يوجد اتصال بالإنترنت.');
    }
  }

  Future<void> _acceptToken(String t) async {
    final res = await http.get(Uri.parse('https://api.github.com/user'), headers: {
      'Authorization': 'Bearer $t',
      'Accept': 'application/vnd.github+json',
      'X-GitHub-Api-Version': '2022-11-28',
    }).timeout(const Duration(seconds: 30));
    if (res.statusCode == 401) throw AppError('التوكن غير صالح أو منتهي.');
    if (res.statusCode != 200) throw AppError('تعذّر التحقق من حساب GitHub (${res.statusCode}).');
    final j = jsonDecode(utf8.decode(res.bodyBytes));
    final l = (j is Map ? j['login'] : null)?.toString() ?? '';
    if (l.isEmpty) throw AppError('تعذّر قراءة حساب GitHub.');
    token = t;
    login = l;
    await _persist();
    Notifier.i.info('تم الربط بنجاح ✅');
    notifyListeners();
  }

  // ── OpenRouter OAuth PKCE عبر Deep Link: appforge://openrouter/callback ──
  static String _rand(int n) {
    const a = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    final r = Random.secure();
    return List.generate(n, (_) => a[r.nextInt(a.length)]).join();
  }

  void cancelQuick() {
    orPending = false;
    notifyListeners();
  }

  /// يفتح صفحة التفويض. يُحفظ code_verifier على القرص ليكتمل الربط حتى لو أُعيد تشغيل التطبيق.
  Future<void> quickOpenRouter() async {
    linkError = null;
    final v = _rand(64);
    final ch = base64Url.encode(sha256.convert(ascii.encode(v)).bytes).replaceAll('=', '');
    await prefs.setString('orVerifier', v);
    orPending = true;
    notifyListeners();
    final u = Uri.https('openrouter.ai', '/auth', {'callback_url': kOrCallback, 'code_challenge': ch, 'code_challenge_method': 'S256'});
    bool ok = false;
    try {
      ok = await launchUrl(u, mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!ok) {
      orPending = false;
      notifyListeners();
      throw AppError('تعذّر فتح المتصفح.');
    }
  }

  /// يلتقط رابط العودة appforge://openrouter/callback?code=… ويكمل الربط تلقائيًا.
  Future<void> handleLink(Uri u) async {
    if (u.scheme != 'appforge' || u.host != 'openrouter') return;
    final code = u.queryParameters['code'] ?? '';
    if (code.isEmpty || code == _lastCode) return;
    try {
      await completeOpenRouter(code);
    } catch (e) {
      orPending = false;
      linkError = errText(e);
      notifyListeners();
    }
  }

  static final RegExp _orKeyRe = RegExp(r'^sk-or-[A-Za-z0-9]+-[A-Za-z0-9_\-]{8,}$');

  Future<void> _saveAiKey(String key) async {
    aiKey = key;
    orPending = false;
    linkError = null;
    await prefs.remove('orVerifier');
    await _persist();
    Notifier.i.info('تم الربط بنجاح ✅');
    notifyListeners();
  }

  /// معالج ذكي: مفتاح جاهز (sk-or-v1-…) يُتحقق منه ويُحفظ، أما الرابط أو الكود فيُبدَّل عبر OAuth PKCE.
  Future<void> completeOpenRouter(String input) async {
    // تنظيف: إزالة كل المسافات والأسطر الناتجة عن النسخ واللصق، والأقواس/علامات الاقتباس المحيطة.
    var raw = input.replaceAll(RegExp(r'\s+'), '').replaceAll(RegExp('^[\'"`<(\\[]+|[\'"`>)\\],.;]+\$'), '');
    if (raw.isEmpty) throw AppError('الصق المفتاح أو الرابط أو الكود أولًا.');

    if (raw.toLowerCase().startsWith('sk-or-') || _orKeyRe.hasMatch(raw)) {
      await _linkWithKey(raw);
      return;
    }

    var code = raw;
    if (raw.contains('code=') || raw.contains('state=') || raw.contains('#') || raw.contains('://') || raw.contains('?')) {
      String? found;
      try {
        final u = Uri.parse(raw);
        found = u.queryParameters['code'];
        if (found == null || found.isEmpty) {
          final f = u.fragment;
          if (f.contains('code=')) found = Uri.splitQueryString(f.contains('?') ? f.substring(f.indexOf('?') + 1) : f)['code'];
        }
      } catch (_) {}
      found ??= RegExp(r'code=([^&#\s]+)').firstMatch(raw)?.group(1);
      if (found == null || found.isEmpty) throw AppError('لم أجد كود التفويض في الرابط. انسخ الرابط كاملًا أو الصق المفتاح مباشرة.');
      code = Uri.decodeComponent(found);
    }

    final v = (prefs.getString('orVerifier') ?? '').trim();
    if (v.isEmpty) throw AppError('ابدأ الربط من جديد بالضغط على زر الربط.');
    http.Response res;
    try {
      res = await http
          .post(Uri.parse('https://openrouter.ai/api/v1/auth/keys'),
              headers: {'content-type': 'application/json'},
              body: jsonEncode({'code': code, 'code_verifier': v, 'code_challenge_method': 'S256'}))
          .timeout(const Duration(seconds: 30));
    } on TimeoutException {
      throw AppError('انتهت مهلة الاتصال. تحقق من الإنترنت وأعد المحاولة.');
    } catch (_) {
      throw AppError('لا يوجد اتصال بالإنترنت.');
    }
    dynamic j;
    try {
      j = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {}
    final key = (j is Map ? j['key'] : null)?.toString() ?? '';
    if (res.statusCode != 200 || key.isEmpty) {
      if (res.statusCode == 403) throw AppError('انتهت صلاحية الكود. أعد المحاولة.');
      if (res.statusCode == 400) throw AppError('الكود غير صالح أو سبق استخدامه. أعد الربط من جديد، أو الصق مفتاح sk-or-v1-… مباشرة.');
      throw AppError('فشل الربط مع OpenRouter (${res.statusCode}).');
    }
    _lastCode = code;
    await _saveAiKey(key);
  }

  Future<void> _linkWithKey(String key) async {
    http.Response res;
    try {
      res = await http.get(Uri.parse('https://openrouter.ai/api/v1/auth/key'), headers: {'Authorization': 'Bearer $key'}).timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw AppError('انتهت مهلة الاتصال. تحقق من الإنترنت وأعد المحاولة.');
    } catch (_) {
      throw AppError('لا يوجد اتصال بالإنترنت.');
    }
    if (res.statusCode == 200) {
      await _saveAiKey(key);
      return;
    }
    if (res.statusCode == 401 || res.statusCode == 403) throw AppError('المفتاح غير صالح أو منتهي.');
    if (res.statusCode == 429) throw AppError('طلبات كثيرة. انتظر قليلًا ثم أعد المحاولة.');
    throw AppError('تعذّر التحقق من المفتاح (${res.statusCode}).');
  }

  // ── استدعاء الذكاء الاصطناعي: openrouter/free و max_tokens 3500 ──
  Future<(String, bool)> _chat(String model, String system, String prompt) async {
    final res = await http
        .post(Uri.parse('https://openrouter.ai/api/v1/chat/completions'),
            headers: {'content-type': 'application/json', 'authorization': 'Bearer $aiKey', 'X-Title': 'AppForge'},
            body: jsonEncode({
              'model': model,
              'max_tokens': kMaxTokens,
              'messages': [
                {'role': 'system', 'content': system},
                {'role': 'user', 'content': prompt},
              ],
            }))
        .timeout(const Duration(minutes: 6));
    dynamic j;
    try {
      j = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      throw AppError('رد غير مفهوم من الذكاء الاصطناعي (${res.statusCode}).', code: res.statusCode);
    }
    if (j is! Map) throw AppError('رد غير مفهوم من الذكاء الاصطناعي.', code: res.statusCode);
    if (res.statusCode >= 400 || j['error'] != null) {
      final e = j['error'];
      final msg = (e is Map ? e['message'] : e)?.toString() ?? 'HTTP ${res.statusCode}';
      final code = res.statusCode >= 400 ? res.statusCode : ((e is Map ? e['code'] : null) as num?)?.toInt() ?? 500;
      throw AppError('الذكاء الاصطناعي ($code): $msg', auth: code == 401, code: code);
    }
    final ch = j['choices'];
    if (ch is List && ch.isNotEmpty) {
      final c0 = ch[0] as Map;
      final msg = c0['message'];
      final text = (msg is Map ? msg['content'] : null)?.toString() ?? '';
      return (text, c0['finish_reason'] == 'length');
    }
    return ('', false);
  }

  /// يجرّب الموديلات المجانية ويعيد المحاولة عند حد المعدل. يرجع (النص، هل انقطع بسبب الحد).
  Future<(String, bool)> ai(String system, String prompt, {void Function(String)? log}) async {
    if (aiKey.isEmpty) throw AppError('اربط الذكاء الاصطناعي أولًا.', auth: true);
    AppError? last;
    for (var pass = 0; pass < 3; pass++) {
      var rate = false;
      for (final m in kAiFallback) {
        try {
          final r = await _chat(m, system, prompt);
          if (r.$1.trim().isNotEmpty) return r;
          last = AppError('رد فارغ من الذكاء الاصطناعي.');
        } on AppError catch (e) {
          last = e;
          if (e.auth) {
            await unlinkAi();
            rethrow;
          }
          if (e.code == 429) rate = true;
          log?.call('↪️ تعذّر الموديل ($m) — تجربة بديل…');
        } on TimeoutException {
          last = AppError('انتهت مهلة الاتصال بالذكاء الاصطناعي.');
          log?.call('↪️ انتهت مهلة الموديل ($m) — تجربة بديل…');
        }
      }
      if (pass < 2) {
        log?.call(rate ? '⏳ حد معدل الطلبات المجاني، إعادة المحاولة بعد قليل…' : '⏳ إعادة المحاولة…');
        await Future.delayed(Duration(seconds: rate ? 15 : 4));
      }
    }
    throw last ?? AppError('فشل الاتصال بالذكاء الاصطناعي.');
  }
}

// ───────────────────────── GitHub API ─────────────────────────
class GH {
  static final http.Client _c = http.Client();

  static Map<String, String> _h([Map<String, String>? extra]) => {
        'Authorization': 'Bearer ${Session.i.token}',
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
        ...?extra,
      };

  static Future<dynamic> api(String method, String path, {Object? body, Map<String, String>? headers, bool raw = false}) async {
    final req = http.Request(method, Uri.parse(path.startsWith('http') ? path : 'https://api.github.com$path'));
    req.headers.addAll(_h(headers));
    if (body != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(body);
    }
    final res = await http.Response.fromStream(await _c.send(req).timeout(const Duration(seconds: 60)));
    if (res.statusCode == 401) {
      await Session.i.unlinkGithub();
      throw AppError('انتهى ربط GitHub. أعد الربط.', auth: true, code: 401);
    }
    if (res.statusCode >= 400) {
      var msg = '';
      try {
        msg = (jsonDecode(utf8.decode(res.bodyBytes)) as Map)['message'].toString();
      } catch (_) {}
      throw AppError('GitHub (${res.statusCode}): $msg', code: res.statusCode);
    }
    if (raw) return utf8.decode(res.bodyBytes);
    if (res.bodyBytes.isEmpty) return null;
    return jsonDecode(utf8.decode(res.bodyBytes));
  }

  static Future<Map<String, dynamic>> createRepo(String name, bool private, String desc) async {
    final r = await api('POST', '/user/repos', body: {'name': name, 'private': private, 'description': desc, 'auto_init': true});
    return Map<String, dynamic>.from(r as Map);
  }

  /// يدفع الملفات في commit واحد ويرجع sha.
  static Future<String> push(String repo, String branch, Map<String, String> files, String msg) async {
    dynamic ref;
    for (var i = 0; i < 8; i++) {
      try {
        ref = await api('GET', '/repos/$repo/git/ref/heads/$branch');
        break;
      } on AppError catch (e) {
        if (e.code == 404 || e.code == 409) {
          await Future.delayed(const Duration(seconds: 2));
          continue;
        }
        rethrow;
      }
    }
    if (ref == null) throw AppError('تعذّر قراءة فرع المستودع.');
    final parent = ref['object']['sha'] as String;
    final commit = await api('GET', '/repos/$repo/git/commits/$parent');
    final tree = <Map<String, dynamic>>[
      for (final e in files.entries) {'path': e.key, 'mode': '100644', 'type': 'blob', 'content': e.value},
    ];
    final t = await api('POST', '/repos/$repo/git/trees', body: {'base_tree': commit['tree']['sha'], 'tree': tree});
    final c = await api('POST', '/repos/$repo/git/commits', body: {'message': msg, 'tree': t['sha'], 'parents': [parent]});
    await api('PATCH', '/repos/$repo/git/refs/heads/$branch', body: {'sha': c['sha']});
    return c['sha'] as String;
  }

  static Future<Map<String, String>> readFiles(String repo, String branch, String prefix) async {
    final t = await api('GET', '/repos/$repo/git/trees/$branch?recursive=1');
    final out = <String, String>{};
    for (final e in (t['tree'] as List)) {
      final path = e['path'] as String;
      if (e['type'] != 'blob' || !path.startsWith(prefix)) continue;
      out[path] = await api('GET', '/repos/$repo/git/blobs/${e['sha']}', headers: {'Accept': 'application/vnd.github.raw+json'}, raw: true) as String;
    }
    return out;
  }

  static Future<Map<String, dynamic>?> runFor(String repo, String sha) async {
    final j = await api('GET', '/repos/$repo/actions/runs?head_sha=$sha&per_page=5');
    final l = j['workflow_runs'] as List;
    return l.isEmpty ? null : Map<String, dynamic>.from(l.first as Map);
  }

  static Future<Map<String, dynamic>?> latestRun(String repo, String branch) async {
    final j = await api('GET', '/repos/$repo/actions/runs?branch=$branch&per_page=1');
    final l = j['workflow_runs'] as List;
    return l.isEmpty ? null : Map<String, dynamic>.from(l.first as Map);
  }

  static Future<Map<String, dynamic>> getRun(String repo, int id) async => Map<String, dynamic>.from(await api('GET', '/repos/$repo/actions/runs/$id') as Map);

  static Future<List<dynamic>> jobs(String repo, int id) async => (await api('GET', '/repos/$repo/actions/runs/$id/jobs'))['jobs'] as List;

  /// يرجع رابط التحويل (302) بدون إرسال التوكن للموقع الثاني.
  static Future<Uri> redirect(String path, {String accept = 'application/vnd.github+json'}) async {
    final req = http.Request('GET', Uri.parse('https://api.github.com$path'))..followRedirects = false;
    req.headers.addAll(_h({'Accept': accept}));
    final res = await _c.send(req).timeout(const Duration(seconds: 60));
    await res.stream.drain<void>();
    if (res.statusCode == 401) throw AppError('انتهى ربط GitHub. أعد الربط.', auth: true, code: 401);
    final loc = res.headers['location'];
    if ((res.statusCode == 301 || res.statusCode == 302 || res.statusCode == 307) && loc != null) {
      return Uri.parse(loc);
    }
    throw AppError('تعذّر الوصول إلى الملف (${res.statusCode}).', code: res.statusCode);
  }

  static Future<void> download(Uri u, File dest, void Function(double) onProgress) async {
    final res = await _c.send(http.Request('GET', u)).timeout(const Duration(seconds: 60));
    if (res.statusCode != 200) throw AppError('فشل تنزيل الملف (${res.statusCode}).');
    final total = res.contentLength ?? 0;
    var got = 0;
    final sink = dest.openWrite();
    try {
      await for (final chunk in res.stream) {
        sink.add(chunk);
        got += chunk.length;
        if (total > 0) onProgress(got / total);
      }
    } finally {
      await sink.close();
    }
  }
}

// ───────────────────────── المشاريع ─────────────────────────
String _rid(int n) {
  final r = Random.secure();
  return List.generate(n, (_) => r.nextInt(36).toRadixString(36)).join();
}

class Project {
  String id, name, color, kind, orientation, appId, repo, branch, apk, status, created;
  int run;
  List<String> history;

  Project({
    required this.id,
    required this.name,
    this.color = '#7c5cff',
    this.kind = 'app',
    this.orientation = 'any',
    required this.appId,
    this.repo = '',
    this.branch = 'main',
    this.apk = '',
    this.status = 'new',
    this.created = '',
    this.run = 0,
    List<String>? history,
  }) : history = history ?? [];

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'color': color,
        'kind': kind,
        'orientation': orientation,
        'appId': appId,
        'repo': repo,
        'branch': branch,
        'apk': apk,
        'status': status,
        'created': created,
        'run': run,
        'history': history,
      };

  factory Project.fromJson(Map<String, dynamic> j) => Project(
        id: j['id'],
        name: j['name'] ?? '',
        color: j['color'] ?? '#7c5cff',
        kind: j['kind'] ?? 'app',
        orientation: j['orientation'] ?? 'any',
        appId: j['appId'] ?? 'com.forge.a${_rid(8)}',
        repo: j['repo'] ?? '',
        branch: j['branch'] ?? 'main',
        apk: j['apk'] ?? '',
        status: j['status'] ?? 'new',
        created: j['created'] ?? '',
        run: j['run'] ?? 0,
        history: List<String>.from(j['history'] ?? []),
      );
}

class Projects extends ChangeNotifier {
  Projects._();
  static final Projects i = Projects._();
  List<Project> items = [];

  void load() {
    try {
      final l = jsonDecode(Session.i.prefs.getString('projects') ?? '[]') as List;
      items = l.map((e) => Project.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    } catch (_) {
      items = [];
    }
  }

  void save() {
    Session.i.prefs.setString('projects', jsonEncode(items.map((e) => e.toJson()).toList()));
    notifyListeners();
  }

  Project create(String idea) {
    final first = idea.trim().split(RegExp(r'[\n.!؟]')).first.trim();
    final p = Project(
      id: _rid(10),
      name: first.runes.length <= 30 ? first : String.fromCharCodes(first.runes.take(30)),
      appId: 'com.forge.a${_rid(8)}',
      created: DateTime.now().toIso8601String().substring(0, 10),
    );
    items.insert(0, p);
    save();
    return p;
  }

  void remove(Project p) {
    if (p.apk.isNotEmpty) {
      try {
        final f = File(p.apk);
        if (f.existsSync()) f.deleteSync();
      } catch (_) {}
    }
    items.remove(p);
    save();
  }
}

// ───────────────────────── تعليمات الذكاء الاصطناعي ─────────────────────────
const String kBaseRules = '''
You are a senior web and game developer. You build OFFLINE single-page apps and 2D games that run inside an Android WebView (Chrome engine, file:// origin).
HARD RULES:
- Plain HTML + CSS + vanilla JavaScript (ES2020) only. NO frameworks, NO CDN, NO external fonts/images/scripts, NO network calls, NO npm. Everything works with no internet.
- No image or audio files: draw with CSS/SVG/canvas and synthesize sounds with the WebAudio API (create/resume the AudioContext on the first touch).
- Mobile first: pointer/touch events, viewport-safe sizes, no hover-only UI, handle resize and orientation, use touch-action:none on game surfaces.
- Persist data with localStorage inside try/catch.
- Haptics: if (window.Android && Android.vibrate) Android.vibrate(25);
- Every feature really works: no placeholder buttons, no TODO, no fake data presented as real, no alert()/confirm()/prompt().
- Use the language of the user's request for all visible text. For Arabic set dir="rtl" lang="ar" on <html> and write RTL-safe CSS.
- Output ONLY the raw file content: no markdown fences, no explanations before or after.
''';

const String kGameRules = '''
GAME RULES: canvas game loop with requestAnimationFrame and fixed timestep, real simple physics (gravity, velocity, friction, collision resolution), several levels/stages with rising difficulty, score and lives, start/pause/game-over/win overlays, synthesized sound effects, auto-pause on visibilitychange, best score saved in localStorage.
''';

const String kPlanSystem = '''
You are a product planner. Analyze the user's app or game idea and reply with ONE JSON object only (no markdown, no text around it):
{"name":"short app name in the user's language (max 24 chars)","kind":"app" or "game","color":"#RRGGBB main brand color","orientation":"portrait" or "landscape" or "any","features":["up to 8 short concrete features"],"design":"one short sentence about the visual style","summary":"one short line"}
kind is "game" for any interactive game, otherwise "app".
''';

String _tail(String s, int n) => s.length <= n ? s : s.substring(s.length - n);

String _cleanOut(String t, {bool html = false}) {
  var s = t.replaceAll(RegExp(r'^```[a-zA-Z]*[ \t]*\r?\n', multiLine: true), '').replaceAll(RegExp(r'^```[ \t]*$', multiLine: true), '');
  if (html) {
    final i = s.toLowerCase().indexOf('<!doctype');
    final k = i >= 0 ? i : s.toLowerCase().indexOf('<html');
    if (k > 0) s = s.substring(k);
  }
  return s;
}

String _dedupe(String prev, String cont) {
  final max = min(min(prev.length, cont.length), 600);
  for (var k = max; k >= 20; k--) {
    if (prev.endsWith(cont.substring(0, k))) return cont.substring(k);
  }
  return cont;
}

// ───────────────────────── مهمة البناء الكاملة ─────────────────────────
class Job extends ChangeNotifier {
  Job(this.p);
  final Project p;
  static final Map<String, Job> _all = {};
  static Job of(Project p) => _all.putIfAbsent(p.id, () => Job(p));

  final List<String> logs = [];
  bool busy = false;
  String? error, notice, failLog;
  double? progress;
  int stage = 0;
  static const stages = ['المستودع', 'التخطيط', 'الكود', 'الرفع', 'البناء', 'التنزيل'];

  void log(String s) {
    logs.add(s);
    if (busy) Notifier.i.progress(p.name, s);
    notifyListeners();
  }

  void _save() => Projects.i.save();

  Future<void> start(String request) async {
    p.history.add(request);
    await _exec((e) => e == null ? _generateAll(request, edit: false) : _fixFiles(e));
  }

  Future<void> edit(String request) async {
    p.history.add(request);
    await _exec((e) => e == null ? _generateAll(request, edit: true) : _fixFiles(e));
  }

  Future<void> fix() async {
    var err = failLog;
    if (err == null && p.repo.isNotEmpty) {
      try {
        final r = await GH.latestRun(p.repo, p.branch);
        if (r != null && r['conclusion'] == 'failure') err = await _failureLog(r['id'] as int);
      } catch (_) {}
    }
    err ??= 'Unknown build failure';
    final e0 = err;
    await _exec((e) => _fixFiles(e ?? e0), initialErr: e0);
  }

  Future<void> _exec(Future<Map<String, String>> Function(String? err) produce, {String? initialErr}) async {
    if (busy) return;
    if (!Session.i.ready) {
      error = 'اربط الذكاء الاصطناعي وGitHub أولًا.';
      notifyListeners();
      return;
    }
    busy = true;
    error = null;
    notice = null;
    logs.clear();
    stage = 0;
    p.status = 'building';
    notifyListeners();
    Notifier.i.begin(p.name);
    try {
      if (p.repo.isEmpty) await _createRepo();
      _save();
      String? err = initialErr;
      for (var attempt = 1; attempt <= 3; attempt++) {
        final web = await produce(err);
        stage = 4;
        log('📤 رفع الملفات إلى GitHub…');
        final sha = await GH.push(p.repo, p.branch, {...projectFiles(p), ...web}, 'AppForge: ${p.history.isEmpty ? 'build' : p.history.last.replaceAll('\n', ' ').substring(0, min(60, p.history.last.length))}');
        log('⏳ بدأ البناء على GitHub Actions…');
        final run = await _awaitRun(sha);
        final done = await _watch(run);
        if (done['conclusion'] == 'success') {
          await _getApk(done);
          Notifier.i.done(p.name, 'APK جاهز للتثبيت');
          await install();
          return;
        }
        log('❌ فشل البناء، جارٍ قراءة سبب الخطأ…');
        err = await _failureLog(done['id'] as int);
        failLog = err;
      }
      p.status = 'failed';
      throw AppError('فشل البناء بعد 3 محاولات. اضغط «إصلاح تلقائي» أو عدّل الوصف.');
    } catch (e) {
      if (p.status == 'building') p.status = 'failed';
      error = errText(e);
      logs.add('⚠️ $error');
      Notifier.i.fail(p.name, error!);
    } finally {
      busy = false;
      progress = null;
      _save();
      notifyListeners();
    }
  }

  Future<void> _createRepo() async {
    stage = 1;
    log('📦 إنشاء مستودع GitHub…');
    for (var i = 0; i < 3; i++) {
      final name = 'forge-${_rid(6)}';
      try {
        final repo = await GH.createRepo(name, true, 'Built by AppForge: ${p.name}');
        p.repo = repo['full_name'] as String;
        p.branch = (repo['default_branch'] ?? 'main').toString();
        return;
      } on AppError catch (e) {
        if (e.code == 422 && i < 2) continue;
        rethrow;
      }
    }
  }

  // ── توليد ملفات الويب على 3 خطوات قصيرة: الهيكل ← المنطق ← التصميم ──
  Future<String> _genFile(String system, String user, String endMark, {bool html = false}) async {
    var out = '';
    for (var i = 0; i < 7; i++) {
      final prompt = i == 0 ? user : '$user\n\n--- YOUR OUTPUT SO FAR ENDS WITH ---\n${_tail(out, 1200)}\n--- CONTINUE EXACTLY AFTER THAT POINT. Output only the remaining part of the file, do not repeat anything, no fences. Finish with $endMark ---';
      final r = await Session.i.ai(system, prompt, log: log);
      var t = _cleanOut(r.$1, html: html && i == 0);
      if (i > 0) t = _dedupe(out, t);
      out += t;
      if (out.contains(endMark) || !r.$2) break;
      log('✂️ استكمال الملف (جزء ${i + 2})…');
    }
    final cut = out.indexOf(endMark);
    if (cut >= 0) out = out.substring(0, cut);
    return '${out.trimRight()}\n';
  }

  Future<Map<String, String>> _generateAll(String request, {required bool edit}) async {
    final cur = <String, String>{};
    final sys = p.kind == 'game' ? '$kBaseRules\n$kGameRules' : kBaseRules;
    var plan = '';
    if (edit) {
      stage = 2;
      log('📖 قراءة الكود الحالي…');
      cur.addAll(await GH.readFiles(p.repo, p.branch, kWww));
      plan = jsonEncode({'name': p.name, 'kind': p.kind, 'color': p.color, 'orientation': p.orientation});
    } else {
      stage = 2;
      log('🧭 تحليل الفكرة والتخطيط…');
      try {
        final r = await Session.i.ai(kPlanSystem, request, log: log);
        final a = r.$1.indexOf('{'), b = r.$1.lastIndexOf('}');
        final j = Map<String, dynamic>.from(jsonDecode(r.$1.substring(a, b + 1)) as Map);
        final nm = (j['name'] ?? '').toString().trim();
        if (nm.isNotEmpty) p.name = nm.runes.length <= 30 ? nm : String.fromCharCodes(nm.runes.take(30));
        final col = (j['color'] ?? '').toString();
        if (RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(col)) p.color = col;
        p.kind = j['kind'] == 'game' ? 'game' : 'app';
        final o = (j['orientation'] ?? 'any').toString();
        p.orientation = (o == 'portrait' || o == 'landscape') ? o : 'any';
        plan = jsonEncode(j);
      } on AppError {
        rethrow;
      } catch (_) {
        plan = jsonEncode({'name': p.name, 'kind': p.kind});
      }
      _save();
    }
    final sysFinal = p.kind == 'game' ? '$kBaseRules\n$kGameRules' : sys;
    stage = 3;
    final base = 'USER REQUEST:\n$request\n\nPLAN:\n$plan\n';
    String curOf(String n) => edit && cur['$kWww/$n'] != null ? '\nCURRENT FILE $n (apply the requested change, keep everything that already works):\n${cur['$kWww/$n']}\n' : '';

    log('🧱 كتابة الهيكل (1/3)…');
    final html = await _genFile(
      sysFinal,
      '$base${curOf('index.html')}\nWrite index.html: the STRUCTURE only. Start with <!DOCTYPE html>; include <meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no,viewport-fit=cover">, <link rel="stylesheet" href="style.css"> in head and <script src="app.js"></script> at the end of body. Include every screen/section/overlay (initially hidden ones carry class "hidden"). Give every dynamic or interactive element an id or class that app.js will use. No inline CSS or JS. At most 150 lines. Finish with <!--END-->',
      '<!--END-->',
      html: true,
    );

    log('⚙️ كتابة المنطق (2/3)…');
    final js = await _genFile(
      sysFinal,
      '$base${curOf('app.js')}\nHere is the final index.html (use ONLY ids/classes that exist in it):\n$html\nWrite app.js: ALL the logic of the ${p.kind == 'game' ? 'game' : 'app'}, complete and working. Initialize after DOMContentLoaded. Keep the code compact but complete. Finish with /*END*/',
      '/*END*/',
    );

    log('🎨 كتابة التصميم (3/3)…');
    final classes = <String>{
      ...RegExp(r'''classList\.(?:add|remove|toggle|contains)\(\s*['"]([\w-]+)['"]''').allMatches(js).map((m) => m.group(1)!),
      ...RegExp(r'''className\s*=\s*['"]([^'"]+)['"]''').allMatches(js).expand((m) => m.group(1)!.split(' ')),
    }..removeWhere((e) => e.isEmpty);
    final css = await _genFile(
      sysFinal,
      '$base${curOf('style.css')}\nHere is the final index.html:\n$html\nClasses toggled or created by JavaScript: ${classes.join(', ')}\nWrite style.css: a modern polished responsive design using the theme color ${p.color}, readable on small phones, RTL-safe (use logical properties), full-screen layout without page scroll for games, with .hidden{display:none!important}. Style every id/class in the HTML and the JS classes above. Finish with /*END*/',
      '/*END*/',
    );
    return {'$kWww/index.html': html, '$kWww/app.js': js, '$kWww/style.css': css};
  }

  // ── إصلاح تلقائي بناءً على سجل البناء ──
  Future<Map<String, String>> _fixFiles(String err) async {
    stage = 3;
    final cur = await GH.readFiles(p.repo, p.branch, kWww);
    final names = ['app.js', 'index.html', 'style.css'].where((n) => err.contains(n) && cur['$kWww/$n'] != null).toList();
    if (names.isEmpty) {
      log('🔧 إعادة تجهيز ملفات البناء…');
      return {};
    }
    final sys = p.kind == 'game' ? '$kBaseRules\n$kGameRules' : kBaseRules;
    final out = <String, String>{};
    for (final n in names) {
      log('🔧 إصلاح $n…');
      final isJs = n.endsWith('.js');
      out['$kWww/$n'] = await _genFile(
        sys,
        'The build failed. Find the root cause in the BUILD LOG and return the COMPLETE corrected $n (never a partial file). Keep everything that already works.\n\nBUILD LOG:\n${_tail(err, 4000)}\n\nCURRENT $n:\n${cur['$kWww/$n']}\n\nFinish with ${n.endsWith('.html') ? '<!--END-->' : '/*END*/'}',
        n.endsWith('.html') ? '<!--END-->' : '/*END*/',
        html: n.endsWith('.html') && !isJs,
      );
    }
    return out;
  }

  Future<Map<String, dynamic>> _awaitRun(String sha) async {
    stage = 5;
    for (var i = 0; i < 60; i++) {
      final r = await GH.runFor(p.repo, sha);
      if (r != null) return r;
      await Future.delayed(const Duration(seconds: 5));
    }
    throw AppError('لم يبدأ البناء. تأكد أن GitHub Actions مفعّل في حسابك.');
  }

  Future<Map<String, dynamic>> _watch(Map<String, dynamic> run) async {
    final id = run['id'] as int;
    var last = '';
    var fails = 0;
    final t0 = DateTime.now();
    while (true) {
      try {
        final r = await GH.getRun(p.repo, id);
        if (r['status'] == 'completed') return r;
        for (final j in await GH.jobs(p.repo, id)) {
          for (final s in (j['steps'] as List)) {
            final n = s['name'].toString();
            if (s['status'] == 'in_progress' && n != last && !n.startsWith('Post ') && !n.startsWith('Set up')) {
              last = n;
              log('⚙️ $n');
            }
          }
        }
        fails = 0;
      } on AppError {
        rethrow;
      } catch (_) {
        if (++fails > 40) rethrow;
      }
      if (DateTime.now().difference(t0).inMinutes > 40) throw AppError('استغرق البناء وقتًا طويلًا جدًا.');
      await Future.delayed(const Duration(seconds: 8));
    }
  }

  Future<void> _getApk(Map<String, dynamic> run) async {
    final n = run['run_number'] as int;
    stage = 6;
    log('📥 تنزيل ملف APK…');
    dynamic rel;
    for (var i = 0; i < 8 && rel == null; i++) {
      try {
        rel = await GH.api('GET', '/repos/${p.repo}/releases/tags/build-$n');
      } on AppError catch (e) {
        if (e.code != 404) rethrow;
        await Future.delayed(const Duration(seconds: 3));
      }
    }
    if (rel == null) throw AppError('لم يتم العثور على ملف APK في إصدارات المستودع.');
    final assets = (rel['assets'] as List).where((x) => x['name'].toString().endsWith('.apk')).toList();
    if (assets.isEmpty) throw AppError('لم يتم العثور على ملف APK في الإصدار.');
    final uri = await GH.redirect('/repos/${p.repo}/releases/assets/${assets.first['id']}', accept: 'application/octet-stream');
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/${p.id}-$n.apk');
    await GH.download(uri, f, (v) {
      progress = v;
      notifyListeners();
    });
    progress = null;
    if (p.apk.isNotEmpty && p.apk != f.path) {
      try {
        File(p.apk).deleteSync();
      } catch (_) {}
    }
    p.apk = f.path;
    p.run = n;
    p.status = 'ok';
    failLog = null;
    _save();
    log('✅ التطبيق جاهز (بناء رقم $n)');
  }

  /// يفتح مثبّت أندرويد لملف APK.
  Future<void> install() async {
    notice = null;
    if (p.apk.isEmpty || !File(p.apk).existsSync()) {
      notice = 'ملف APK غير موجود على الجهاز. اضغط «تحقق من البناء» لتنزيله.';
      notifyListeners();
      return;
    }
    final r = await OpenFilex.open(p.apk, type: 'application/vnd.android.package-archive');
    if (r.type == ResultType.permissionDenied) {
      notice = 'فعّل «السماح بتثبيت التطبيقات» لـ AppForge من الإعدادات، ثم اضغط تثبيت مرة أخرى.';
    } else if (r.type != ResultType.done) {
      notice = 'تعذّر فتح المثبّت: ${r.message}';
    }
    notifyListeners();
  }

  Future<String> _failureLog(int id) async {
    var stepName = '', jobName = '';
    var stepNo = 0;
    try {
      for (final j in await GH.jobs(p.repo, id)) {
        for (final s in (j['steps'] as List)) {
          if (s['conclusion'] == 'failure') {
            stepName = s['name'].toString();
            stepNo = s['number'] as int;
            jobName = j['name'].toString();
          }
        }
      }
    } catch (_) {}
    var tail = '';
    try {
      final uri = await GH.redirect('/repos/${p.repo}/actions/runs/$id/logs');
      final res = await http.get(uri).timeout(const Duration(seconds: 90));
      final z = ZipDecoder().decodeBytes(res.bodyBytes);
      ArchiveFile? pick;
      for (final f in z.files) {
        if (!f.isFile) continue;
        if (stepNo > 0 && f.name.contains('/') && RegExp('(^|/)${stepNo}_').hasMatch(f.name)) pick = f;
      }
      if (pick == null) {
        for (final f in z.files) {
          if (f.isFile && (pick == null || f.size > pick.size)) pick = f;
        }
      }
      if (pick != null) {
        var txt = utf8.decode(pick.content as List<int>, allowMalformed: true);
        txt = txt.replaceAll(RegExp(r'\x1B\[[0-9;]*m'), '').replaceAll(RegExp(r'^\d{4}-\d{2}-\d{2}T[\d:.]+Z ', multiLine: true), '');
        tail = txt.length > 6000 ? txt.substring(txt.length - 6000) : txt;
      }
    } catch (_) {}
    return 'Failed job: $jobName / step: $stepName\n$tail';
  }

  /// يتابع آخر بناء في المستودع (مفيد إذا أُغلق التطبيق أثناء البناء).
  Future<void> resume() async {
    if (busy || p.repo.isEmpty) return;
    busy = true;
    error = null;
    notice = null;
    p.status = 'building';
    notifyListeners();
    try {
      final r = await GH.latestRun(p.repo, p.branch);
      if (r == null) throw AppError('لا يوجد بناء في المستودع بعد.');
      final done = r['status'] == 'completed' ? r : await _watch(r);
      if (done['conclusion'] == 'success') {
        await _getApk(done);
        Notifier.i.done(p.name, 'APK جاهز للتثبيت');
        await install();
      } else {
        failLog = await _failureLog(done['id'] as int);
        p.status = 'failed';
        throw AppError('فشل البناء. اضغط «إصلاح تلقائي».');
      }
    } catch (e) {
      if (p.status == 'building') p.status = 'failed';
      error = errText(e);
      logs.add('⚠️ $error');
      Notifier.i.fail(p.name, error!);
    } finally {
      busy = false;
      progress = null;
      _save();
      notifyListeners();
    }
  }
}
