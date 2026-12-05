import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'notify.dart';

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

// ───────────────────────── الجلسة (الدخول + الذكاء الاصطناعي محليًا) ─────────────────────────
/// Client ID لتطبيق GitHub OAuth (يجب تفعيل Device Flow فيه). اتركه فارغًا ليُدخله المستخدم من الشاشة.
const String kDefaultClientId = '';

const kProviders = <String, String>{'gemini': 'Gemini', 'openai': 'OpenAI', 'anthropic': 'Anthropic', 'groq': 'Groq', 'openrouter': 'OpenRouter', 'deepseek': 'DeepSeek'};
const kDefaultModels = <String, String>{
  'gemini': 'gemini-3.5-flash',
  'openai': 'gpt-4.1',
  'anthropic': 'claude-sonnet-5-5',
  'groq': 'llama-3.3-70b-versatile',
  'openrouter': 'openrouter/free',
  'deepseek': 'deepseek-chat',
};

class DeviceCode {
  final String deviceCode, userCode, uri;
  final int interval, expiresIn;
  DeviceCode(this.deviceCode, this.userCode, this.uri, this.interval, this.expiresIn);
}

class Session extends ChangeNotifier {
  Session._();
  static final Session i = Session._();

  late SharedPreferences prefs;
  String token = '', login = '', clientId = '';
  String provider = 'gemini', aiKey = '', aiModel = '';
  Map<String, String> keys = {}, models = {};
  bool aiOk = false;
  String? error;
  bool _cancel = false;

  bool get ready => token.isNotEmpty && aiOk && aiKey.isNotEmpty;
  String get aiName => kProviders[provider] ?? provider;
  String get effectiveClientId => clientId.trim().isNotEmpty ? clientId.trim() : kDefaultClientId;

  Future<void> load() async {
    prefs = await SharedPreferences.getInstance();
    token = prefs.getString('token') ?? '';
    login = prefs.getString('login') ?? '';
    clientId = prefs.getString('clientId') ?? '';
    provider = prefs.getString('provider') ?? 'gemini';
    if (!kProviders.containsKey(provider)) provider = 'gemini';
    aiKey = prefs.getString('aiKey') ?? '';
    aiModel = prefs.getString('aiModel') ?? '';
    try {
      final m = jsonDecode(prefs.getString('aiKeys') ?? '{}') as Map;
      m.forEach((k, v) {
        if (kProviders.containsKey(k) && v is Map && (v['k'] ?? '').toString().isNotEmpty) {
          keys[k.toString()] = v['k'].toString();
          models[k.toString()] = (v['m'] ?? '').toString();
        }
      });
    } catch (_) {}
    if (aiKey.isNotEmpty && !keys.containsKey(provider)) {
      keys[provider] = aiKey;
      models[provider] = aiModel;
    }
    aiOk = prefs.getBool('aiOk') ?? false;
  }

  Future<void> _persist() async {
    await prefs.setString('token', token);
    await prefs.setString('login', login);
    await prefs.setString('clientId', clientId);
    await prefs.setString('provider', provider);
    await prefs.setString('aiKey', aiKey);
    await prefs.setString('aiModel', aiModel);
    await prefs.setString('aiKeys', jsonEncode({for (final e in keys.entries) e.key: {'k': e.value, 'm': models[e.key] ?? ''}}));
    await prefs.setBool('aiOk', aiOk);
  }

  Future<void> setClientId(String v) async {
    clientId = v.trim();
    await _persist();
    notifyListeners();
  }

  // ── GitHub Device Flow ──
  Future<DeviceCode> startDevice() async {
    error = null;
    _cancel = false;
    final cid = effectiveClientId;
    if (cid.isEmpty) {
      throw AppError('أدخل GitHub Client ID أولًا (من إعدادات «Client ID» أسفل الشاشة) أو استخدم الدخول بالكود.');
    }
    final res = await http
        .post(Uri.parse('https://github.com/login/device/code'),
            headers: {'Accept': 'application/json', 'Content-Type': 'application/json'},
            body: jsonEncode({'client_id': cid, 'scope': 'repo workflow'}))
        .timeout(const Duration(seconds: 30));
    dynamic j;
    try {
      j = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      throw AppError('رد غير مفهوم من GitHub (${res.statusCode}).');
    }
    if (j is! Map || j['device_code'] == null) {
      final e = (j is Map ? (j['error_description'] ?? j['error']) : null)?.toString() ?? 'فشل بدء الدخول.';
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

  /// ينتظر موافقة المستخدم في المتصفح ثم يحفظ التوكن تلقائيًا.
  Future<void> pollDevice(DeviceCode d) async {
    var wait = d.interval < 5 ? 5 : d.interval;
    final end = DateTime.now().add(Duration(seconds: d.expiresIn));
    while (DateTime.now().isBefore(end)) {
      await Future.delayed(Duration(seconds: wait));
      if (_cancel) throw AppError('تم إلغاء الدخول.');
      http.Response res;
      try {
        res = await http
            .post(Uri.parse('https://github.com/login/oauth/access_token'),
                headers: {'Accept': 'application/json', 'Content-Type': 'application/json'},
                body: jsonEncode({
                  'client_id': effectiveClientId,
                  'device_code': d.deviceCode,
                  'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
                }))
            .timeout(const Duration(seconds: 30));
      } on SocketException {
        continue;
      } on TimeoutException {
        continue;
      } on http.ClientException {
        continue;
      }
      dynamic j;
      try {
        j = jsonDecode(utf8.decode(res.bodyBytes));
      } catch (_) {
        continue;
      }
      if (j is! Map) continue;
      final t = j['access_token']?.toString();
      if (t != null && t.isNotEmpty) {
        await _acceptToken(t);
        return;
      }
      switch (j['error']) {
        case 'authorization_pending':
          break;
        case 'slow_down':
          wait += 5;
          break;
        case 'expired_token':
          throw AppError('انتهت صلاحية الكود. أعد المحاولة.');
        case 'access_denied':
          throw AppError('تم رفض الطلب من GitHub.');
        default:
          throw AppError('GitHub: ${j['error_description'] ?? j['error'] ?? 'خطأ'}');
      }
    }
    throw AppError('انتهت صلاحية الكود. أعد المحاولة.');
  }

  /// الدخول بتوكن شخصي (PAT).
  Future<void> loginWithToken(String raw) async {
    final t = raw.trim();
    if (t.isEmpty) throw AppError('الصق التوكن أولًا.');
    await _acceptToken(t);
  }

  Future<void> _acceptToken(String t) async {
    final res = await http.get(Uri.parse('https://api.github.com/user'), headers: {
      'Authorization': 'Bearer $t',
      'Accept': 'application/vnd.github+json',
      'X-GitHub-Api-Version': '2022-11-28',
    }).timeout(const Duration(seconds: 30));
    if (res.statusCode == 401) throw AppError('التوكن غير صالح أو منتهي.');
    if (res.statusCode != 200) throw AppError('تعذّر التحقق من الحساب (${res.statusCode}).');
    final sc = res.headers['x-oauth-scopes'];
    if (sc != null) {
      final have = sc.split(',').map((e) => e.trim()).toSet();
      if (!have.contains('repo') || !have.contains('workflow')) {
        throw AppError('التوكن ينقصه صلاحية ${[if (!have.contains('repo')) 'repo', if (!have.contains('workflow')) 'workflow'].join(' و ')}. أنشئ توكنًا بالصلاحيتين repo وworkflow.');
      }
    }
    final j = jsonDecode(utf8.decode(res.bodyBytes));
    final l = (j is Map ? j['login'] : null)?.toString() ?? '';
    if (l.isEmpty) throw AppError('تعذّر قراءة حساب GitHub.');
    token = t;
    login = l;
    error = null;
    await _persist();
    notifyListeners();
  }

  // ── الذكاء الاصطناعي مباشرة من الهاتف ──
  Future<String> _call({required String prov, required String key, required String model, required String system, required String prompt, int maxTokens = 3500}) async {
    final m = model.trim().isEmpty ? kDefaultModels[prov]! : model.trim();
    
    Future<Map> post(Uri u, Map<String, String> h, Object body) async {
      final res = await http.post(u, headers: {'content-type': 'application/json', ...h}, body: jsonEncode(body)).timeout(const Duration(minutes: 8));
      dynamic j;
      try {
        j = jsonDecode(utf8.decode(res.bodyBytes));
      } catch (_) {
        throw AppError('رد غير مفهوم من $prov (${res.statusCode}).');
      }
      if (j is! Map) throw AppError('رد غير مفهوم من $prov.');
      if (res.statusCode >= 400) {
        final e = j['error'];
        final msg = (e is Map ? e['message'] : e)?.toString() ?? 'HTTP ${res.statusCode}';
        const human = {
          401: 'مفتاح الذكاء الاصطناعي غير صالح',
          402: 'الرصيد غير كافٍ في حساب المزوّد',
          403: 'المفتاح غير مسموح له بهذا الطلب',
          404: 'الموديل غير موجود أو غير متاح',
          413: 'الطلب كبير جدًا',
          429: 'تم تجاوز حد الطلبات',
        };
        final h = human[res.statusCode] ?? 'الذكاء الاصطناعي';
        throw AppError('$h: $msg', auth: res.statusCode == 401 || res.statusCode == 403 || (res.statusCode == 400 && msg.toLowerCase().contains('api key')), code: res.statusCode);
      }
      return j;
    }

    if (prov == 'gemini') {
      final j = await post(
        Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/$m:generateContent'),
        {'x-goog-api-key': key},
        {
          'systemInstruction': {'parts': [{'text': system}]},
          'contents': [{'role': 'user', 'parts': [{'text': prompt}]}],
          'generationConfig': {'maxOutputTokens': maxTokens < 8192 ? 8192 : maxTokens},
        },
      );
      final cands = j['candidates'];
      List parts = [];
      if (cands is List && cands.isNotEmpty) {
        final content = (cands[0] as Map)['content'];
        if (content is Map && content['parts'] is List) parts = content['parts'] as List;
      }
      return parts.where((p) => p is Map && p['thought'] != true).map((p) => ((p as Map)['text'] ?? '').toString()).join();
    }
    if (prov == 'openai' || prov == 'groq' || prov == 'openrouter' || prov == 'deepseek') {
      final j = await post(
        Uri.parse(const {
              'groq': 'https://api.groq.com/openai/v1/chat/completions',
              'openrouter': 'https://openrouter.ai/api/v1/chat/completions',
              'deepseek': 'https://api.deepseek.com/chat/completions',
            }[prov] ??
            'https://api.openai.com/v1/chat/completions'),
        {'authorization': 'Bearer $key'},
        {
          'model': m,
          if (prov == 'openai') 'max_completion_tokens': maxTokens else 'max_tokens': maxTokens,
          'messages': [
            {'role': 'system', 'content': system},
            {'role': 'user', 'content': prompt},
          ],
        },
      );
      final ch = j['choices'];
      if (ch is List && ch.isNotEmpty) {
        final msg = (ch[0] as Map)['message'];
        if (msg is Map && msg['content'] != null) return msg['content'].toString();
      }
      return '';
    }
    final j = await post(
      Uri.parse('https://api.anthropic.com/v1/messages'),
      {'x-api-key': key, 'anthropic-version': '2023-06-01'},
      {
        'model': m,
        'max_tokens': maxTokens,
        'system': system,
        'messages': [
          {'role': 'user', 'content': prompt},
        ],
      },
    );
    final cs = j['content'];
    if (cs is List) return cs.map((c) => (c is Map ? (c['text'] ?? '') : '').toString()).join();
    return '';
  }

  static bool _swap(AppError e) {
    final c = e.code;
    if (c == null) return false;
    if (c == 400) return RegExp(r'token|context|length|max|model|credit|limit|quota|balance|key', caseSensitive: false).hasMatch(e.msg);
    return c == 401 || c == 402 || c == 403 || c == 404 || c == 408 || c == 413 || c == 429 || c >= 500;
  }

  /// يجرّب المزوّد الحالي ثم الموديل الافتراضي ثم باقي المزوّدين المحفوظين تلقائيًا.
  Future<String> ai({required String system, required String prompt, void Function(String)? log}) async {
    if (aiKey.isEmpty) throw AppError('أضف مفتاح الذكاء الاصطناعي أولًا.', auth: true);
    final order = <(String, String, String)>[];
    final seen = <String>{};
    void add(String p, String k, String m) {
      if (k.isEmpty || !seen.add('$p|$m')) return;
      order.add((p, k, m));
    }

    add(provider, aiKey, aiModel);
    if (aiModel.trim().isNotEmpty) add(provider, aiKey, '');
    if (provider == 'openrouter') {
      add('openrouter', aiKey, 'openrouter/free');
      add('openrouter', aiKey, 'meta-llama/llama-3.3-70b-instruct:free');
    }
    keys.forEach((p, k) {
      if (p != provider) add(p, k, models[p] ?? '');
    });
    AppError? last;
    var text = prompt;
    for (var pass = 0; pass < 3; pass++) {
      var sizeOrRate = true, onlyRate = true;
      for (final o in order) {
        try {
          return await _call(prov: o.$1, key: o.$2, model: o.$3, system: system, prompt: text);
        } on AppError catch (e) {
          last = e;
          if (!_swap(e)) rethrow;
          if (e.code != 429) onlyRate = false;
          if (!const [400, 402, 413, 429].contains(e.code)) sizeOrRate = false;
          log?.call('↪️ تعذّر ${kProviders[o.$1]} (${e.code}) — تجربة بديل…');
        } on TimeoutException {
          last = AppError('انتهت مهلة الاتصال بالذكاء الاصطناعي.');
          onlyRate = false;
          sizeOrRate = false;
          log?.call('↪️ انتهت مهلة ${kProviders[o.$1]} — تجربة بديل…');
        }
      }
      if (pass == 2 || !sizeOrRate) break;
      if (onlyRate) {
        log?.call('⏳ حد معدل الطلبات، إعادة المحاولة بعد قليل…');
        await Future.delayed(const Duration(seconds: 12));
      }
      if (text.length > 5000) {
        final h = (text.length * 0.25).round(), t = (text.length * 0.35).round();
        text = '${text.substring(0, h)}\n…[trimmed]…\n${text.substring(text.length - t)}';
        log?.call('✂️ تقليص حجم الطلب وإعادة المحاولة…');
      }
    }
    throw last ?? AppError('فشل الاتصال بالذكاء الاصطناعي.');
  }

  // ── الربط السريع بضغطة واحدة: OpenRouter OAuth (PKCE + استقبال محلي على الهاتف) ──
  HttpServer? _srv;

  static String _rand(int n) {
    const a = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    final r = Random.secure();
    return List.generate(n, (_) => a[r.nextInt(a.length)]).join();
  }

  Future<void> cancelQuick() async {
    final s = _srv;
    _srv = null;
    try {
      await s?.close(force: true);
    } catch (_) {}
  }

  Future<void> quickOpenRouter() async {
    error = null;
    await cancelQuick();
    final v = _rand(64);
    final ch = base64Url.encode(sha256.convert(ascii.encode(v)).bytes).replaceAll('=', '');
    final srv = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _srv = srv;
    final cb = 'http://localhost:${srv.port}/callback';
    final u = Uri.https('openrouter.ai', '/auth', {'callback_url': cb, 'code_challenge': ch, 'code_challenge_method': 'S256'});
    String? code;
    try {
      final ok = await launchUrl(u, mode: LaunchMode.externalApplication);
      if (!ok) throw AppError('تعذّر فتح المتصفح.');
      await for (final req in srv.timeout(const Duration(minutes: 5))) {
        final c = req.uri.path == '/callback' ? req.uri.queryParameters['code'] : null;
        req.response.headers.contentType = ContentType('text', 'html', charset: 'utf-8');
        if (c != null && c.isNotEmpty) {
          req.response.write('<html><head><meta name="viewport" content="width=device-width,initial-scale=1"></head><body dir="rtl" style="font-family:sans-serif;text-align:center;padding:60px 20px;background:#080b24;color:#fff"><h2>تم الربط ✅</h2><p>ارجع الآن إلى تطبيق AppForge.</p></body></html>');
          await req.response.close();
          code = c;
          break;
        }
        req.response.statusCode = 404;
        await req.response.close();
      }
    } on TimeoutException {
      throw AppError('انتهت مهلة الربط. أعد المحاولة.');
    } finally {
      await cancelQuick();
    }
    if (code == null) throw AppError('تم إلغاء الربط.');
    final res = await http
        .post(Uri.parse('https://openrouter.ai/api/v1/auth/keys'),
            headers: {'content-type': 'application/json'},
            body: jsonEncode({'code': code, 'code_verifier': v, 'code_challenge_method': 'S256'}))
        .timeout(const Duration(seconds: 30));
    dynamic j;
    try {
      j = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {}
    final key = (j is Map ? j['key'] : null)?.toString() ?? '';
    if (res.statusCode != 200 || key.isEmpty) {
      throw AppError(res.statusCode == 403 ? 'انتهت صلاحية الكود. أعد المحاولة.' : 'فشل الربط مع OpenRouter (${res.statusCode}).');
    }
    _remember('openrouter', key, '');
    aiOk = true;
    await _persist();
    notifyListeners();
  }

  /// يختبر المفتاح فعليًا ثم يحفظه محليًا على الهاتف.
  Future<void> saveAi(String prov, String key, String model) async {
    final k = key.trim();
    if (k.isEmpty) throw AppError('الصق مفتاح API أولًا.');
    final t = await _call(prov: prov, key: k, model: model, system: 'Reply with exactly: OK', prompt: 'ping');
    if (t.trim().isEmpty) throw AppError('الذكاء الاصطناعي لم يرد.');
    _remember(prov, k, model.trim());
    aiOk = true;
    await _persist();
    notifyListeners();
  }

  Future<int> _keyStatus(String prov, String key) async {
    try {
      final Uri u;
      final Map<String, String> h;
      switch (prov) {
        case 'openrouter':
          u = Uri.parse('https://openrouter.ai/api/v1/auth/key');
          h = {'Authorization': 'Bearer $key'};
        case 'deepseek':
          u = Uri.parse('https://api.deepseek.com/models');
          h = {'Authorization': 'Bearer $key'};
        case 'groq':
          u = Uri.parse('https://api.groq.com/openai/v1/models');
          h = {'Authorization': 'Bearer $key'};
        case 'openai':
          u = Uri.parse('https://api.openai.com/v1/models');
          h = {'Authorization': 'Bearer $key'};
        case 'anthropic':
          u = Uri.parse('https://api.anthropic.com/v1/models');
          h = {'x-api-key': key, 'anthropic-version': '2023-06-01'};
        default:
          u = Uri.parse('https://generativelanguage.googleapis.com/v1beta/models');
          h = {'x-goog-api-key': key};
      }
      final r = await http.get(u, headers: h).timeout(const Duration(seconds: 15));
      return r.statusCode;
    } catch (_) {
      return 0;
    }
  }

  /// فحص تلقائي لصلاحية توكن GitHub ومفاتيح الذكاء الاصطناعي عند التشغيل.
  Future<void> validate() async {
    var changed = false;
    if (token.isNotEmpty) {
      try {
        final r = await http.get(Uri.parse('https://api.github.com/user'), headers: {
          'Authorization': 'Bearer $token',
          'Accept': 'application/vnd.github+json',
        }).timeout(const Duration(seconds: 15));
        if (r.statusCode == 401) {
          token = '';
          login = '';
          error = 'انتهت صلاحية توكن GitHub. سجّل الدخول من جديد.';
          changed = true;
        }
      } catch (_) {}
    }
    for (final e in keys.entries.toList()) {
      final st = await _keyStatus(e.key, e.value);
      if (st == 401 || st == 403 || (e.key == 'gemini' && st == 400)) {
        keys.remove(e.key);
        models.remove(e.key);
        if (provider == e.key) {
          provider = keys.isNotEmpty ? keys.keys.first : provider;
          aiKey = keys[provider] ?? '';
          aiModel = models[provider] ?? '';
        }
        if (aiKey.isEmpty) aiOk = false;
        error = 'مفتاح ${kProviders[e.key]} غير صالح وتم حذفه. أضف مفتاحًا جديدًا.';
        changed = true;
      }
    }
    if (changed) {
      await _persist();
      notifyListeners();
    }
  }

  Future<void> logout() async {
    token = '';
    login = '';
    await _persist();
    notifyListeners();
  }

  void _remember(String prov, String key, String model) {
    keys.remove(prov);
    keys[prov] = key;
    models[prov] = model;
    provider = prov;
    aiKey = key;
    aiModel = model;
  }

  Future<void> resetAi() async {
    aiOk = false;
    await _persist();
    notifyListeners();
  }

  Future<void> removeProvider(String prov) async {
    keys.remove(prov);
    models.remove(prov);
    if (provider == prov) {
      provider = keys.isNotEmpty ? keys.keys.first : provider;
      aiKey = keys[provider] ?? '';
      aiModel = models[provider] ?? '';
    }
    if (aiKey.isEmpty) aiOk = false;
    await _persist();
    notifyListeners();
  }

  Future<void> setPrimary(String prov) async {
    if (!keys.containsKey(prov)) return;
    provider = prov;
    aiKey = keys[prov]!;
    aiModel = models[prov] ?? '';
    await _persist();
    notifyListeners();
  }

  Future<void> continueSaved() async {
    if (aiKey.isEmpty) return;
    aiOk = true;
    await _persist();
    notifyListeners();
  }

  Future<void> clearKeys() async {
    keys.clear();
    models.clear();
    aiKey = '';
    aiModel = '';
    aiOk = false;
    await _persist();
    notifyListeners();
  }
}

// ───────────────────────── GitHub ─────────────────────────
class GH {
  static final http.Client _c = http.Client();

  static Map<String, String> _h([Map<String, String>? extra]) => {
        'Authorization': 'Bearer ${Session.i.token}',
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
        ...?extra,
      };

  static Future<dynamic> api(String method, String path,
      {Object? body, Map<String, String>? headers, bool raw = false}) async {
    final req = http.Request(method, Uri.parse(path.startsWith('http') ? path : 'https://api.github.com$path'));
    req.headers.addAll(_h(headers));
    if (body != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(body);
    }
    final res = await http.Response.fromStream(await _c.send(req).timeout(const Duration(seconds: 60)));
    if (res.statusCode == 401) {
      throw AppError('انتهى ربط GitHub. أعد الربط من الإعدادات.', auth: true, code: 401);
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
    final r = await api('POST', '/user/repos',
        body: {'name': name, 'private': private, 'description': desc, 'auto_init': true});
    return Map<String, dynamic>.from(r as Map);
  }

  static Future<void> setPublic(String repo) async {
    await api('PATCH', '/repos/$repo', body: {'private': false});
  }

  /// يدفع الملفات في commit واحد ويرجع sha.
  static Future<String> push(
      String repo, String branch, Map<String, String> files, List<String> deletes, String msg) async {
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
      for (final d in deletes) {'path': d, 'mode': '100644', 'type': 'blob', 'sha': null},
    ];
    final t = await api('POST', '/repos/$repo/git/trees',
        body: {'base_tree': commit['tree']['sha'], 'tree': tree});
    final c = await api('POST', '/repos/$repo/git/commits',
        body: {'message': msg, 'tree': t['sha'], 'parents': [parent]});
    await api('PATCH', '/repos/$repo/git/refs/heads/$branch', body: {'sha': c['sha']});
    return c['sha'] as String;
  }

  /// يقرأ ملفات lib/*.dart الحالية ليعدّلها الذكاء الاصطناعي.
  static Future<Map<String, String>> readCode(String repo, String branch) async {
    final t = await api('GET', '/repos/$repo/git/trees/$branch?recursive=1');
    final out = <String, String>{};
    var total = 0;
    for (final e in (t['tree'] as List)) {
      final path = e['path'] as String;
      if (e['type'] != 'blob' || !path.startsWith('lib/') || !path.endsWith('.dart')) continue;
      final size = (e['size'] ?? 0) as int;
      if (total + size > 160000) break;
      out[path] = await api('GET', '/repos/$repo/git/blobs/${e['sha']}',
          headers: {'Accept': 'application/vnd.github.raw+json'}, raw: true) as String;
      total += size;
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

  static Future<Map<String, dynamic>> getRun(String repo, int id) async =>
      Map<String, dynamic>.from(await api('GET', '/repos/$repo/actions/runs/$id') as Map);

  static Future<List<dynamic>> jobs(String repo, int id) async =>
      (await api('GET', '/repos/$repo/actions/runs/$id/jobs'))['jobs'] as List;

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
class Project {
  String id, name, color, repo, branch, sha, apk, status, created;
  bool private;
  int run;
  List<String> history;
  Set<String> deps;
  Set<String> perms;

  Project({
    required this.id,
    required this.name,
    this.color = '#7c5cff',
    this.repo = '',
    this.branch = 'main',
    this.sha = '',
    this.apk = '',
    this.status = 'new',
    this.created = '',
    this.private = true,
    this.run = 0,
    List<String>? history,
    Set<String>? deps,
    Set<String>? perms,
  })  : history = history ?? [],
        deps = deps ?? {},
        perms = perms ?? {};

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'color': color,
        'repo': repo,
        'branch': branch,
        'sha': sha,
        'apk': apk,
        'status': status,
        'created': created,
        'private': private,
        'run': run,
        'history': history,
        'deps': deps.toList(),
        'perms': perms.toList(),
      };

  factory Project.fromJson(Map<String, dynamic> j) => Project(
        id: j['id'],
        name: j['name'],
        color: j['color'] ?? '#7c5cff',
        repo: j['repo'] ?? '',
        branch: j['branch'] ?? 'main',
        sha: j['sha'] ?? '',
        apk: j['apk'] ?? '',
        status: j['status'] ?? 'new',
        created: j['created'] ?? '',
        private: j['private'] ?? true,
        run: j['run'] ?? 0,
        history: List<String>.from(j['history'] ?? []),
        deps: Set<String>.from(j['deps'] ?? []),
        perms: Set<String>.from(j['perms'] ?? []),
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

  Project create(String idea, bool private) {
    final r = Random.secure();
    final p = Project(
      id: List.generate(10, (_) => r.nextInt(36).toRadixString(36)).join(),
      name: idea.trim().split(RegExp(r'[\n.!؟]')).first.trim().clip(40),
      private: private,
      created: DateTime.now().toIso8601String().substring(0, 10),
    );
    items.insert(0, p);
    save();
    return p;
  }

  void clearApks() {
    for (final p in items) {
      if (p.apk.isNotEmpty) {
        try {
          final f = File(p.apk);
          if (f.existsSync()) f.deleteSync();
        } catch (_) {}
        p.apk = '';
      }
    }
    save();
  }

  void removeAll() {
    for (final p in List<Project>.of(items)) {
      remove(p);
    }
  }

  void remove(Project p) {
    final f = File(p.apk);
    if (p.apk.isNotEmpty && f.existsSync()) {
      try {
        f.deleteSync();
      } catch (_) {}
    }
    items.remove(p);
    save();
  }
}

extension on String {
  String clip(int n) => runes.length <= n ? this : String.fromCharCodes(runes.take(n));
}

// ───────────────────────── الذكاء الاصطناعي: التعليمات والتحليل ─────────────────────────
const Map<String, String> kDeps = {
  'http': '1.2.2',
  'shared_preferences': '2.3.4',
  'url_launcher': '6.3.1',
  'path_provider': '2.1.5',
  'sqflite': '2.4.1',
  'image_picker': '1.1.2',
  'share_plus': '10.1.3',
  'flutter_local_notifications': '17.2.4',
};
const Set<String> kSafePerms = {'INTERNET', 'ACCESS_NETWORK_STATE', 'VIBRATE', 'WAKE_LOCK', 'POST_NOTIFICATIONS', 'CAMERA'};

const String kSystem = r'''
You are a senior Flutter engineer. You write COMPLETE, compilable Android apps (Flutter 3.27.4, Dart 3.6, null-safety, Material 3).

OUTPUT FORMAT (strict, plain text, NO markdown fences, NO commentary before or after):
@@@META@@@
{"name":"short app name in the user's language","color":"#RRGGBB","permissions":["INTERNET"],"dependencies":["http"],"summary":"one short line: what was built or changed"}
@@@FILE lib/main.dart@@@
<entire file content>
@@@FILE lib/another.dart@@@
<entire file content>
@@@DELETE lib/old.dart@@@
@@@END@@@

RULES:
- Only files under lib/ ending in .dart. Do NOT output pubspec.yaml, android files or workflows: they are generated for you. The Dart package name is forged_app.
- Allowed dependencies (only these, list the ones you import in META): http, shared_preferences, url_launcher, path_provider, sqflite, image_picker, share_plus, flutter_local_notifications. Never import any other package (no intl, no provider, no google_fonts).
- permissions: only what is really needed, from: INTERNET, ACCESS_NETWORK_STATE, VIBRATE, WAKE_LOCK, POST_NOTIFICATIONS, CAMERA. Use INTERNET only if the app uses the network.
- No assets: no image files, no custom fonts, no keys, no fake URLs. Use Material Icons only. If the app needs an API, use a real keyless public API.
- Every feature must really work: no placeholder buttons, no TODO, no fake data shown as real. Handle loading, errors and no-internet states. Persist user data with shared_preferences or sqflite when it makes sense.
- Modern, clean, responsive UI. If the user writes Arabic, all UI text is Arabic and the app is RTL: in MaterialApp use builder: (context, child) => Directionality(textDirection: TextDirection.rtl, child: child!). Do not set locale.
- Write correct imports, avoid deprecated/removed APIs, double-check types and null-safety before answering. Keep code compact but complete.
- When CURRENT FILES are provided, apply the requested change and output ONLY the changed or new files, each in full (never partial files), plus @@@DELETE lines for removed files. Keep everything that already works. lib/main.dart must stay the entry point.
- When a BUILD LOG is provided, find the root cause in the log and fix it; output the changed files in full.
- Always finish with @@@END@@@.
''';


class _Plan {
  Map<String, dynamic> meta = {};
  List<(String, String)> files = [];
  List<String> deletes = [];
}

_Plan? parsePlan(String text, {required bool needMain}) {
  final p = _Plan();
  final m = RegExp(r'@@@META@@@([\s\S]*?)(?=@@@(?:PLAN|DELETE|END)|$)').firstMatch(text);
  if (m != null) {
    try {
      p.meta = Map<String, dynamic>.from(jsonDecode(_cleanCode(m.group(1)!)) as Map);
    } catch (_) {}
  }
  final seen = <String>{};
  final fre = RegExp(r'^[ \t]*[-*]?[ \t]*(lib/[A-Za-z0-9_/\-]+\.dart)(?:[ \t]*[|:\-–—][ \t]*(.*))?[ \t]*$', multiLine: true);
  for (final x in fre.allMatches(text)) {
    final path = x.group(1)!;
    if (!path.contains('..') && seen.add(path)) p.files.add((path, (x.group(2) ?? '').trim()));
  }
  for (final x in RegExp(r'^@@@DELETE[ \t]+([^@\r\n]+?)[ \t]*@@@', multiLine: true).allMatches(text)) {
    final d = x.group(1)!.trim();
    if (_pathOk.hasMatch(d)) p.deletes.add(d);
  }
  if (needMain && !seen.contains('lib/main.dart')) p.files.insert(0, ('lib/main.dart', 'app entry point'));
  if (p.files.isEmpty) return null;
  if (p.files.length > 8) p.files = p.files.sublist(0, 8);
  return p;
}

const String kPlanSystem = r'''
You are a senior Flutter engineer (Flutter 3.27.4, Dart 3.6, Material 3). Plan an Android app. Do NOT write code.
OUTPUT FORMAT (strict, plain text, no fences, no commentary):
@@@META@@@
{"name":"short app name in the user's language","color":"#RRGGBB","permissions":["INTERNET"],"dependencies":["http"],"summary":"one short line"}
@@@PLAN@@@
lib/main.dart | what it contains
lib/other.dart | what it contains
@@@DELETE lib/old.dart@@@
@@@END@@@
RULES:
- 1 to 6 files, only under lib/ ending in .dart; lib/main.dart is the entry point. Fewer, compact files are better.
- Allowed dependencies: http, shared_preferences, url_launcher, path_provider, sqflite, image_picker, share_plus, flutter_local_notifications. Allowed permissions: INTERNET, ACCESS_NETWORK_STATE, VIBRATE, WAKE_LOCK, POST_NOTIFICATIONS, CAMERA.
- When CURRENT FILES are given, list ONLY the files that must change or be created, plus @@@DELETE lines for removed files.
- When a BUILD LOG is given, list the files that must change to fix the root cause.
- Every feature must really work. If the user writes Arabic, the UI is Arabic and RTL.
''';

const String kFileSystem = r'''
You are a senior Flutter engineer writing ONE complete Dart file of an Android app (Flutter 3.27.4, Dart 3.6, null-safety, Material 3, package name forged_app).
OUTPUT FORMAT (strict, plain text, no markdown fences, no commentary):
@@@FILE <path>@@@
<entire file content>
@@@END@@@
RULES:
- Output only the requested file, complete and compilable. Never partial code or placeholders/TODO.
- Allowed packages: http, shared_preferences, url_launcher, path_provider, sqflite, image_picker, share_plus, flutter_local_notifications (only those listed as available). Import sibling files with package:forged_app/<file>.dart and use the exact class/function names of the already written files.
- No assets, no fake URLs, Material Icons only, handle loading/error/no-internet states, keep the code compact.
- If the user writes Arabic, all UI text is Arabic and the app is RTL: in MaterialApp use builder: (context, child) => Directionality(textDirection: TextDirection.rtl, child: child!). Do not set locale.
- lib/main.dart must define main() and the root app widget.
- For notifications use flutter_local_notifications: initialize with AndroidInitializationSettings('@mipmap/ic_launcher') and request permission with resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission().
- Always finish with @@@END@@@.
''';

class Gen {
  Map<String, dynamic> meta = {};
  Map<String, String> files = {};
  List<String> deletes = [];
}

String _cleanCode(String s) {
  final lines = s.replaceAll('\r\n', '\n').split('\n');
  while (lines.isNotEmpty && lines.first.trim().isEmpty) {
    lines.removeAt(0);
  }
  while (lines.isNotEmpty && lines.last.trim().isEmpty) {
    lines.removeLast();
  }
  if (lines.isNotEmpty && lines.first.trimLeft().startsWith('```')) lines.removeAt(0);
  if (lines.isNotEmpty && lines.last.trim().startsWith('```')) lines.removeLast();
  return '${lines.join('\n')}\n';
}

final RegExp _pathOk = RegExp(r'^lib/[A-Za-z0-9_/\-]+\.dart$');

/// يرجع null إذا كان الرد ناقصًا أو غير صالح.
Gen? parseGen(String text, {required bool needMain}) {
  final re = RegExp(r'^@@@(META|FILE|DELETE|END)(?:[ \t]+([^\r\n@]*?))?[ \t]*@@@[ \t]*$', multiLine: true);
  final ms = re.allMatches(text).toList();
  final g = Gen();
  var sawEnd = false;
  for (var i = 0; i < ms.length; i++) {
    final m = ms[i];
    final kind = m.group(1)!;
    final arg = (m.group(2) ?? '').trim();
    final end = i + 1 < ms.length ? ms[i + 1].start : text.length;
    final body = text.substring(m.end, end);
    if (kind == 'END') {
      sawEnd = true;
    } else if (kind == 'META') {
      try {
        final cleaned = _cleanCode(body);
        g.meta = Map<String, dynamic>.from(jsonDecode(cleaned) as Map);
      } catch (_) {}
    } else if (kind == 'FILE') {
      if (_pathOk.hasMatch(arg) && !arg.contains('..')) {
        final c = _cleanCode(body);
        if (c.trim().isNotEmpty) g.files[arg] = c;
      }
    } else if (kind == 'DELETE') {
      if (_pathOk.hasMatch(arg)) g.deletes.add(arg);
    }
  }
  if (!sawEnd || g.files.isEmpty) return null;
  if (needMain && !g.files.containsKey('lib/main.dart')) return null;
  return g;
}

String makePubspec(Iterable<String> deps) {
  final b = StringBuffer()
    ..writeln('name: forged_app')
    ..writeln('description: Generated by AppForge')
    ..writeln('publish_to: none')
    ..writeln('version: 1.0.0+1')
    ..writeln('environment:')
    ..writeln('  sdk: ">=3.4.0 <4.0.0"')
    ..writeln('dependencies:')
    ..writeln('  flutter:')
    ..writeln('    sdk: flutter');
  for (final d in deps) {
    if (kDeps.containsKey(d)) b.writeln('  $d: ${kDeps[d]}');
  }
  b
    ..writeln('flutter:')
    ..writeln('  uses-material-design: true');
  return b.toString();
}

// ───────────────────────── محرك البناء ─────────────────────────
class Job extends ChangeNotifier {
  Job(this.p);
  final Project p;
  static final Map<String, Job> _all = {};
  static Job of(Project p) => _all.putIfAbsent(p.id, () => Job(p));

  final List<String> logs = [];
  bool busy = false;
  String? error;
  String? notice;
  String? failLog;
  double? progress;
  int stage = 0;
  static const stages = ['المستودع', 'التخطيط', 'كتابة الكود', 'الرفع', 'البناء', 'التنزيل'];

  void log(String s) {
    logs.add(s);
    if (busy) Notifier.i.progress(p.name, s);
    notifyListeners();
  }

  void _save() => Projects.i.save();

  Future<void> start(String request, {String? initialError, bool record = true}) async {
    if (busy) return;
    if (!Session.i.ready) {
      error = 'اربط GitHub والذكاء الاصطناعي أولًا من الإعدادات.';
      notifyListeners();
      return;
    }
    busy = true;
    error = null;
    notice = null;
    logs.clear();
    p.status = 'building';
    notifyListeners();
    Notifier.i.begin(p.name);
    try {
      if (p.repo.isEmpty) await _createRepo();
      if (record) p.history.add(request);
      _save();
      var err = initialError;
      for (var attempt = 1; attempt <= 3; attempt++) {
        log(err == null ? '🧠 الذكاء الاصطناعي يكتب الكود…' : '🔧 الذكاء الاصطناعي يصلح خطأ البناء…');
        final sha = await _generateAndPush(request, err);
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
    final r = Random.secure();
    for (var i = 0; i < 3; i++) {
      final name = 'forge-${List.generate(6, (_) => r.nextInt(36).toRadixString(36)).join()}';
      try {
        final repo = await GH.createRepo(name, p.private, 'Built by AppForge: ${p.name}');
        p.repo = repo['full_name'] as String;
        p.branch = (repo['default_branch'] ?? 'main') as String;
        _save();
        return;
      } on AppError catch (e) {
        if (e.code != 422) rethrow;
      }
    }
    throw AppError('تعذّر إنشاء المستودع.');
  }

  Future<String> _generateAndPush(String request, String? err) async {
    var current = <String, String>{};
    if (p.sha.isNotEmpty) {
      log('📂 قراءة ملفات التطبيق الحالية…');
      current = await GH.readCode(p.repo, p.branch);
    }
    final gen = await _generate(request, err, current);

    final meta = gen.meta;
    final name = (meta['name'] ?? '').toString().trim();
    if (name.isNotEmpty) p.name = name.clip(30);
    final color = (meta['color'] ?? '').toString();
    if (RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(color)) p.color = color;
    for (final d in (meta['dependencies'] as List? ?? [])) {
      if (kDeps.containsKey(d.toString())) p.deps.add(d.toString());
    }
    for (final x in (meta['permissions'] as List? ?? [])) {
      if (kSafePerms.contains(x.toString())) p.perms.add(x.toString());
    }
    if (p.deps.contains('http')) p.perms.add('INTERNET');
    p.perms.add('POST_NOTIFICATIONS');

    final files = <String, String>{
      ...gen.files,
      'pubspec.yaml': makePubspec(p.deps),
      'appforge.json': const JsonEncoder.withIndent('  ').convert({
        'name': p.name,
        'color': p.color,
        'permissions': p.perms.toList(),
        'queries': p.deps.contains('url_launcher'),
      }),
      '.github/workflows/build.yml': await rootBundle.loadString('assets/build.yml'),
      'tools/patch_android.py': await rootBundle.loadString('assets/patch_android.py'),
    };
    final dels = gen.deletes.where(current.containsKey).toList();
    final summary = (meta['summary'] ?? 'update').toString().replaceAll(RegExp(r'[\r\n]+'), ' ');
    stage = 4;
    log('⬆️ المرحلة 3: رفع الملفات وملف GitHub Actions (${files.length} ملف)…');
    final sha = await GH.push(p.repo, p.branch, files, dels, 'AppForge: ${summary.clip(80)}');
    p.sha = sha;
    _save();
    return sha;
  }


  Future<Gen> _generate(String request, String? err, Map<String, String> current) async {
    const bigModel = false;
    if (bigModel) {
      final prompt = StringBuffer();
      if (current.isNotEmpty) {
        prompt.writeln('CURRENT FILES:');
        current.forEach((k, v) {
          prompt.writeln('@@@FILE $k@@@');
          prompt.writeln(v);
        });
        prompt.writeln('@@@END@@@\n');
      }
      prompt.writeln(current.isEmpty ? 'NEW APP REQUEST:' : 'CHANGE REQUEST (apply it to the current app):');
      prompt.writeln(request);
      if (err != null) {
        prompt.writeln('\nBUILD LOG of the last failed build (fix the root cause):');
        prompt.writeln(err);
      }
      try {
        final text = await Session.i.ai(system: kSystem, prompt: prompt.toString(), log: log);
        final g = parseGen(text, needMain: current.isEmpty);
        if (g != null) return g;
        log('↻ الرد كان ناقصًا، التوليد على دفعات صغيرة…');
      } on AppError catch (e) {
        if (e.code != 400 && e.code != 413) rethrow;
        log('↻ الطلب كبير، التوليد على دفعات صغيرة…');
      }
    }
    return _generateBatched(request, err, current);
  }

  static String _brief(String v, int lines) {
    final l = v.split('\n');
    return l.length <= lines ? v : '${l.take(lines).join('\n')}\n// … (${l.length - lines} more lines)';
  }

  Future<Gen> _generateBatched(String request, String? err, Map<String, String> current) async {
    stage = 2;
    log('🗂️ المرحلة 1: هيكل المشروع وملفات الإعداد…');
    final pc = StringBuffer();
    if (current.isNotEmpty) {
      pc.writeln('CURRENT FILES (abbreviated):');
      var budget = 9000;
      current.forEach((k, v) {
        final b = _brief(v, 25);
        if (budget <= 0) {
          pc.writeln('@@@FILE $k@@@ (omitted)');
          return;
        }
        budget -= b.length;
        pc.writeln('@@@FILE $k@@@\n$b');
      });
      pc.writeln('@@@END@@@\n');
    }
    pc.writeln(current.isEmpty ? 'NEW APP REQUEST:' : 'CHANGE REQUEST:');
    pc.writeln(request);
    if (err != null) pc.writeln('\nBUILD LOG of the last failed build:\n${err.clip(3500)}');
    _Plan? plan;
    for (var i = 0; i < 2 && plan == null; i++) {
      final t = await Session.i.ai(system: kPlanSystem, prompt: pc.toString(), log: log);
      plan = parsePlan(t, needMain: current.isEmpty);
    }
    if (plan == null) throw AppError('تعذّر تخطيط الملفات. حاول مرة أخرى.');
    final g = Gen()
      ..meta = plan.meta
      ..deletes = plan.deletes;
    final n = plan.files.length;
    stage = 3;
    log('🧱 المرحلة 2: الشاشات والمنطق ($n ملفات)…');
    for (var i = 0; i < n; i++) {
      final f = plan.files[i];
      log('🧩 كتابة الملف ${i + 1}/$n: ${f.$1}');
      String? code;
      for (var t = 0; t < 2 && code == null; t++) {
        code = await _genFile(f.$1, f.$2, plan, g.files, current, request, err);
      }
      if (code == null) throw AppError('فشل توليد الملف ${f.$1}. حاول مرة أخرى.');
      g.files[f.$1] = code;
    }
    return g;
  }

  Future<String?> _genFile(String path, String purpose, _Plan plan, Map<String, String> written, Map<String, String> current, String request, String? err) async {
    final ctx = StringBuffer()
      ..writeln('APP REQUEST:\n$request\n')
      ..writeln('FILE PLAN (all files of the app):');
    for (final f in plan.files) {
      ctx.writeln('- ${f.$1} | ${f.$2}');
    }
    final deps = plan.meta['dependencies'];
    if (deps is List && deps.isNotEmpty) ctx.writeln('Dependencies available: ${deps.join(', ')}');
    var budget = 11000;
    if (current.containsKey(path)) {
      final v = current[path]!.clip(14000);
      ctx.writeln('\nCURRENT CONTENT OF $path (modify it, keep what works):\n$v');
    }
    written.forEach((k, v) {
      if (budget <= 0) return;
      final b = v.length <= 2500 ? v : _brief(v, 40);
      budget -= b.length;
      ctx.writeln('\nALREADY WRITTEN $k (use its real class/function names):\n$b');
    });
    if (budget > 0) {
      current.forEach((k, v) {
        if (k == path || written.containsKey(k) || budget <= 0) return;
        final b = _brief(v, 25);
        budget -= b.length;
        ctx.writeln('\nEXISTING $k:\n$b');
      });
    }
    if (err != null) ctx.writeln('\nBUILD LOG of the last failed build:\n${err.clip(3000)}');
    ctx.writeln('\nWrite ONLY this file now, complete: $path\nPurpose: $purpose');
    var out = '';
    for (var round = 0; round < 6; round++) {
      final prompt = round == 0
          ? ctx.toString()
          : '${ctx.toString()}\n\nYOUR PREVIOUS OUTPUT WAS CUT OFF. Its last part was:\n<<<\n${out.substring(max(0, out.length - 1200))}\n>>>\nContinue from the exact character where it stopped. Output ONLY the remaining text (no repetition, no header, no fences) and finish with @@@END@@@.';
      out += await Session.i.ai(system: kFileSystem, prompt: prompt, log: log);
      if (out.contains('@@@END@@@')) break;
      if (round > 0) log('✂️ الملف طويل، متابعة الكتابة…');
    }
    if (!out.contains('@@@END@@@')) return null;
    var body = out.substring(0, out.indexOf('@@@END@@@'));
    body = body.replaceFirst(RegExp(r'^\s*@@@FILE[^\n]*@@@[ \t]*\n?'), '');
    final code = _cleanCode(body);
    return code.trim().isEmpty ? null : code;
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
      if (DateTime.now().difference(t0).inMinutes > 45) throw AppError('استغرق البناء وقتًا طويلًا جدًا.');
      await Future.delayed(const Duration(seconds: 8));
    }
  }

  Future<void> _getApk(Map<String, dynamic> run) async {
    final n = run['run_number'] as int;
    stage = 6;
    log('📥 تنزيل ملف APK…');
    dynamic rel;
    for (var i = 0; i < 6 && rel == null; i++) {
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
    final uri = await GH.redirect('/repos/${p.repo}/releases/assets/${assets.first['id']}',
        accept: 'application/octet-stream');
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
        txt = txt
            .replaceAll(RegExp(r'\x1B\[[0-9;]*m'), '')
            .replaceAll(RegExp(r'^\d{4}-\d{2}-\d{2}T[\d:.]+Z ', multiLine: true), '');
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
    logs.clear();
    notifyListeners();
    Notifier.i.begin(p.name);
    try {
      log('🔎 فحص آخر بناء…');
      final r = await GH.latestRun(p.repo, p.branch);
      if (r == null) throw AppError('لا يوجد أي بناء بعد.');
      final done = await _watch(r);
      if (done['conclusion'] == 'success') {
        if (done['run_number'] != p.run || p.apk.isEmpty || !File(p.apk).existsSync()) {
          await _getApk(done);
        } else {
          log('✅ هذا هو آخر إصدار.');
        }
        Notifier.i.done(p.name, 'APK جاهز للتثبيت');
        await install();
      } else {
        failLog = await _failureLog(done['id'] as int);
        p.status = 'failed';
        error = 'فشل آخر بناء. اضغط «إصلاح تلقائي» ليصلحه الذكاء الاصطناعي.';
        logs.add('⚠️ $error');
        Notifier.i.fail(p.name, error!);
      }
    } catch (e) {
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

  Future<void> fix() =>
      start(p.history.isNotEmpty ? p.history.last : p.name, initialError: failLog ?? 'Build failed', record: false);

  Future<void> publish() async {
    if (p.repo.isEmpty) return;
    if (p.private) {
      await GH.setPublic(p.repo);
      p.private = false;
      _save();
    }
  }
}
