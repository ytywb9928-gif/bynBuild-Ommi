import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'builder.dart';
import 'notify.dart';
import 'offline.dart';
import 'quality.dart';
import 'sdk.dart';
import 'store.dart';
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

/// يُرمى عند تعذّر كل مزوّدي الذكاء الاصطناعي؛ عندها يُكمل البناء بالمولّد المدمج.
class AiUnavailable extends AppError {
  AiUnavailable(super.msg);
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
const List<String> kGeminiModels = ['gemini-2.5-flash', 'gemini-flash-latest'];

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
  String ghClientId = '', geminiKey = '';
  bool autoUpload = true;
  bool _deviceDone = false;
  int _gen = 0;

  /// يزداد عند تسجيل الخروج حتى تتوقف كل العمليات المرتبطة بالحساب القديم.
  int epoch = 0;
  String customUrl = '', customKey = '', customModel = '';
  bool get customLinked => customKey.isNotEmpty && customUrl.isNotEmpty && customModel.isNotEmpty;

  /// Client ID المحقون وقت البناء (GH_CLIENT_ID) له الأولوية، وإلا المحفوظ يدويًا.
  String get clientId => kGithubClientId.isNotEmpty ? kGithubClientId : ghClientId;

  bool get ghLinked => token.isNotEmpty;
  bool get aiLinked => aiKey.isNotEmpty;
  bool get geminiLinked => geminiKey.isNotEmpty;
  List<Map<String, String>> extraKeys = [];
  List<String> extraFeatures = [];

  /// معرّفات عامة تُدمج في التطبيقات المولّدة (Supabase / Firebase / Stripe Payment Link).
  Map<String, String> appCfg = {};

  Future<void> saveAppCfg(Map<String, String> input, String newCodes) async {
    final c = {for (final e in input.entries) e.key: e.value.trim()};
    c['sbUrl'] = (c['sbUrl'] ?? '').replaceAll(RegExp(r'/+$'), '');
    for (final k in ['sbUrl', 'stripe']) {
      if (c[k]!.isNotEmpty && !c[k]!.startsWith('https://')) throw AppError('الرابط يجب أن يبدأ بـ https://');
    }
    if (c.values.any((v) => v.startsWith('sk_') || v.startsWith('rk_') || v.startsWith('sb_secret_') || _isServiceRole(v))) {
      throw AppError('هذا مفتاح سرّي ولا يجوز وضعه داخل التطبيق. استخدم المعرّف العام فقط.');
    }
    final codes = newCodes.split(RegExp(r'[,\n ]+')).where((e) => e.isNotEmpty).toList();
    if (codes.any((e) => e.length < 8)) throw AppError('كود التفعيل يجب ألا يقل عن 8 أحرف.');
    c['codes'] = codes.isEmpty ? (appCfg['codes'] ?? '') : codes.map((e) => sha256.convert(utf8.encode(e.toUpperCase())).toString()).join(',');
    appCfg = c;
    await prefs.setString('appCfg', jsonEncode(c));
    notifyListeners();
  }

  static bool _isServiceRole(String v) {
    final parts = v.split('.');
    if (parts.length != 3) return false;
    try {
      return utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))).contains('service_role');
    } catch (_) {
      return false;
    }
  }
  static const _aiTypes = ['gemini', 'openrouter', 'openai'];
  bool get hasAi => aiLinked || geminiLinked || customLinked || extraKeys.any((e) => _aiTypes.contains(e['type']));
  String withFeatures(String r) => extraFeatures.isEmpty || !hasAi ? r : '$r\nAdditional required features: ${extraFeatures.join('; ')}';

  /// الجاهزية تتطلب GitHub فقط (يبني الـ APK)؛ مفاتيح الذكاء الاصطناعي اختيارية.
  bool get ready => ghLinked;

  Future<void> load() async {
    prefs = await SharedPreferences.getInstance();
    token = prefs.getString('token') ?? '';
    login = prefs.getString('login') ?? '';
    aiKey = prefs.getString('aiKey') ?? '';
    ghClientId = prefs.getString('ghClientId') ?? '';
    geminiKey = prefs.getString('geminiKey') ?? '';
    autoUpload = prefs.getBool('autoUpload') ?? true;
    customUrl = prefs.getString('customUrl') ?? '';
    customKey = prefs.getString('customKey') ?? '';
    customModel = prefs.getString('customModel') ?? '';
    try {
      extraKeys = (jsonDecode(prefs.getString('extraKeys') ?? '[]') as List).map((e) => Map<String, String>.from((e as Map).map((k, v) => MapEntry(k.toString(), v.toString())))).toList();
    } catch (_) {
      extraKeys = [];
    }
    try {
      extraFeatures = List<String>.from(jsonDecode(prefs.getString('extraFeatures') ?? '[]') as List);
    } catch (_) {
      extraFeatures = [];
    }
    try {
      appCfg = Map<String, String>.from(jsonDecode(prefs.getString('appCfg') ?? '{}') as Map);
    } catch (_) {
      appCfg = {};
    }
    // ترقية آمنة: لا تُحذف أي بيانات، فقط يُرفع رقم النسخة.
    if ((prefs.getInt('schema') ?? 0) < 4) await prefs.setInt('schema', 4);
  }

  Future<void> _saveExtras() async {
    await prefs.setString('extraKeys', jsonEncode(extraKeys));
    await prefs.setString('extraFeatures', jsonEncode(extraFeatures));
    notifyListeners();
  }

  Future<void> addFeature(String f) async {
    final t = f.trim();
    if (t.length < 3 || extraFeatures.contains(t)) return;
    extraFeatures.add(t);
    await _saveExtras();
  }

  Future<void> removeFeature(String f) async {
    extraFeatures.remove(f);
    await _saveExtras();
  }

  Future<void> linkService(String svc, String name) async {
    extraKeys.removeWhere((e) => e['svc'] == svc && (e['key'] ?? '').isEmpty);
    extraKeys.add({'id': 'svc_$svc', 'type': 'service', 'key': '', 'label': name, 'svc': svc, 'url': '', 'model': ''});
    await _saveExtras();
  }

  Future<void> removeExtra(String id) async {
    extraKeys.removeWhere((e) => e['id'] == id);
    await _saveExtras();
  }

  /// تنظيف المفتاح: إزالة المسافات والأسطر وعلامات الاقتباس/الأقواس المحيطة.
  static String cleanKey(String s) => s.replaceAll(RegExp(r'\s+'), '').replaceAll(RegExp(r'''^[\'"`<(\[]+|[\'"`>)\],.;]+$'''), '');

  static String detectKeyType(String k) {
    if (k.startsWith('AIza')) return 'gemini';
    if (k.toLowerCase().startsWith('sk-or-')) return 'openrouter';
    if (RegExp(r'^(ghp_|gho_|ghu_|ghs_|github_pat_)').hasMatch(k)) return 'github';
    if (k.startsWith('sk-') || k.startsWith('gsk_') || k.startsWith('xai-')) return 'openai';
    return 'other';
  }

  /// يقبل أي مفتاح: يتعرّف على نوعه بمرونة ويحفظه ويفعّله فورًا. يرجع وصف ما تم.
  Future<String> addAnyKey(String input, {String label = '', String svc = '', String url = '', String model = ''}) async {
    final k = cleanKey(input);
    if (k.isEmpty) throw AppError('المفتاح فارغ.');
    if (k.length < 8) throw AppError('المفتاح قصير جدًا أو تالف.');
    if (extraKeys.any((e) => e['key'] == k) || k == geminiKey || k == aiKey || k == token) return 'المفتاح محفوظ مسبقًا ✓';
    final t = detectKeyType(k);
    String id() => _rid(6);
    Future<void> addExtra(String type, {String u = '', String m = ''}) async {
      extraKeys.add({'id': id(), 'type': type, 'key': k, 'label': label, 'svc': svc, 'url': u, 'model': m});
      await _saveExtras();
    }
    switch (t) {
      case 'gemini':
        if (!geminiLinked) {
          await saveGeminiKey(k);
          return 'تم التعرّف عليه: Gemini — مفعّل ✅';
        }
        await addExtra('gemini');
        return 'مفتاح Gemini إضافي — يُستخدم تلقائيًا عند تعطّل الأول ✅';
      case 'openrouter':
        if (!aiLinked) {
          await _linkWithKey(k);
          return 'تم التعرّف عليه: OpenRouter — مفعّل ✅';
        }
        await addExtra('openrouter');
        return 'مفتاح OpenRouter إضافي — احتياطي تلقائي ✅';
      case 'github':
        if (!ghLinked) {
          await linkGithubToken(k);
          return 'تم ربط GitHub ✅';
        }
        await addExtra('github');
        return 'رمز GitHub إضافي محفوظ ✅';
      case 'openai':
        var u = url.trim().replaceAll(RegExp(r'/+$'), ''), m = model.trim();
        if (u.isEmpty) {
          if (k.startsWith('gsk_')) {
            u = 'https://api.groq.com/openai/v1';
            m = m.isEmpty ? 'llama-3.3-70b-versatile' : m;
          } else if (k.startsWith('xai-')) {
            u = 'https://api.x.ai/v1';
            m = m.isEmpty ? 'grok-3-mini' : m;
          } else {
            u = 'https://api.openai.com/v1';
            m = m.isEmpty ? 'gpt-4o-mini' : m;
          }
        }
        m = m.isEmpty ? 'gpt-4o-mini' : m;
        try {
          final r = await http.get(Uri.parse('$u/models'), headers: {'Authorization': 'Bearer $k'}).timeout(const Duration(seconds: 15));
          if (r.statusCode == 401 || r.statusCode == 403) throw AppError('رفض المزوّد هذا المفتاح (${r.statusCode}).');
        } on AppError {
          rethrow;
        } catch (_) {}
        await addExtra('openai', u: u, m: m);
        return 'مزوّد متوافق مع OpenAI — مفعّل ✅';
      default:
        await addExtra('other');
        return 'تم حفظ المفتاح وربطه ✅';
    }
  }

  Future<void> _persist() async {
    await prefs.setString('token', token);
    await prefs.setString('login', login);
    await prefs.setString('aiKey', aiKey);
    await prefs.setString('geminiKey', geminiKey);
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

  /// تسجيل خروج كامل: يمسح التوكن والحساب ويصفّر ربط المستودعات.
  Future<void> logoutGithub() async {
    epoch++;
    cancelDevice();
    token = '';
    login = '';
    _deviceDone = false;
    await prefs.remove('token');
    await prefs.remove('login');
    Job.resetAll();
    Projects.i.detachRepos((_) => true);
    notifyListeners();
  }

  /// يتحقق من مزوّد متوافق مع OpenAI (رابط + مفتاح + اسم الموديل) ثم يحفظه.
  Future<void> saveCustom(String url, String key, String model) async {
    final u = url.trim().replaceAll(RegExp(r'/+$'), ''), k = key.trim(), m = model.trim();
    if (!u.startsWith('https://') || k.isEmpty || m.isEmpty) throw AppError('أدخل رابطًا يبدأ بـ https:// والمفتاح واسم الموديل.');
    final res = await http.get(Uri.parse('$u/models'), headers: {'Authorization': 'Bearer $k'}).timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) throw AppError('تعذّر التحقق من المفتاح (${res.statusCode}).');
    await _setCustom(u, k, m);
  }

  Future<void> unlinkCustom() => _setCustom('', '', '');

  Future<void> _setCustom(String u, String k, String m) async {
    customUrl = u;
    customKey = k;
    customModel = m;
    await prefs.setString('customUrl', u);
    await prefs.setString('customKey', k);
    await prefs.setString('customModel', m);
    notifyListeners();
  }

  Future<void> unlinkGithub() async {
    token = '';
    login = '';
    await _persist();
    notifyListeners();
  }

  Future<void> setAutoUpload(bool v) async {
    autoUpload = v;
    await prefs.setBool('autoUpload', v);
    notifyListeners();
  }

  Future<void> unlinkGemini() async {
    geminiKey = '';
    await _persist();
    notifyListeners();
  }

  /// يحفظ مفتاح Gemini بمرونة: لا يرفضه بسبب الصيغة، ويرفض فقط ما يردّه الخادم صراحةً أنه غير صالح.
  Future<void> saveGeminiKey(String input) async {
    final k = cleanKey(input);
    if (k.isEmpty) throw AppError('الصق مفتاح Gemini أولًا.');
    if (k.length < 12) throw AppError('المفتاح قصير جدًا أو تالف.');
    var note = 'تم حفظ مفتاح Gemini ✅';
    try {
      final res = await http
          .get(Uri.parse('https://generativelanguage.googleapis.com/v1beta/models?pageSize=1'), headers: {'x-goog-api-key': k})
          .timeout(const Duration(seconds: 20));
      if (res.statusCode == 400 || res.statusCode == 401 || res.statusCode == 403) {
        throw AppError('رفضت Google هذا المفتاح (${res.statusCode}). تأكد أنه منسوخ كاملًا وأن Generative Language API مفعّلة.');
      }
      if (res.statusCode != 200 && res.statusCode != 429) note = 'تم حفظ المفتاح (تعذّر التحقق الآن: ${res.statusCode}) ✅';
    } on AppError {
      rethrow;
    } catch (_) {
      note = 'تم حفظ المفتاح بدون تحقق (لا إنترنت) ✅';
    }
    geminiKey = k;
    await _persist();
    Notifier.i.info(note);
    notifyListeners();
  }

  Future<void> clearAppData() async {
    await prefs.remove('projects');
    Projects.i.clear();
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
    _gen++;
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

  void cancelDevice() {
    _cancel = true;
    _gen++;
  }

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
      if (_cancel) throw AppError('تم إلغاء الربط.');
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
    final gen = _gen;
    var wait = d.interval < 5 ? 5 : d.interval;
    final end = DateTime.now().add(Duration(seconds: d.expiresIn));
    while (DateTime.now().isBefore(end)) {
      await Future.delayed(Duration(seconds: wait));
      if (_deviceDone) return;
      if (_cancel || gen != _gen) throw AppError('تم إلغاء الربط.');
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
    final ep = epoch;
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
    if (ep != epoch) throw AppError('تم إلغاء الربط.');
    token = t;
    login = l;
    await _persist();
    Projects.i.detachRepos((repo) => repo.split('/').first.toLowerCase() != l.toLowerCase());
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
    if (v.isEmpty && code == raw && raw.length >= 20) {
      await _linkWithKey(raw);
      return;
    }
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
  Future<(String, bool)> _chat(String model, String system, String prompt, {required String key, required String url}) async {
    final res = await http
        .post(Uri.parse('$url/chat/completions'),
            headers: {'content-type': 'application/json', 'authorization': 'Bearer $key', 'X-Title': 'AppForge'},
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

  // ── Gemini: generateContent مع maxOutputTokens = 3500 ──
  Future<(String, bool)> _gemini(String model, String system, String prompt, {(String, String)? image, String? key}) async {
    final res = await http
        .post(Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent'),
            headers: {'content-type': 'application/json', 'x-goog-api-key': key ?? geminiKey},
            body: jsonEncode({
              'systemInstruction': {
                'parts': [
                  {'text': system}
                ]
              },
              'contents': [
                {
                  'role': 'user',
                  'parts': [
                    {'text': prompt},
                    if (image != null) {'inlineData': {'mimeType': image.$1, 'data': image.$2}},
                  ]
                }
              ],
              'generationConfig': {'maxOutputTokens': kMaxTokens, 'temperature': 0.7},
            }))
        .timeout(const Duration(minutes: 4));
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
      final code = res.statusCode >= 400 ? res.statusCode : 500;
      final badKey = code == 401 || (code == 400 && msg.toLowerCase().contains('api key')) || (code == 403 && msg.toLowerCase().contains('api key'));
      throw AppError('الذكاء الاصطناعي ($code): $msg', auth: badKey, code: code);
    }
    final cands = j['candidates'];
    if (cands is List && cands.isNotEmpty && cands[0] is Map) {
      final c0 = cands[0] as Map;
      final parts = (c0['content'] is Map ? (c0['content'] as Map)['parts'] : null);
      final text = parts is List ? parts.map((x) => x is Map ? (x['text'] ?? '').toString() : '').join() : '';
      return (text, c0['finishReason'] == 'MAX_TOKENS');
    }
    return ('', false);
  }

  /// يحوّل صورة تصميم إلى وصف تطبيق (يتطلب مفتاح Gemini).
  Future<String> describeImage(Uint8List bytes, String mime) async {
    if (!geminiLinked) throw AppError('تحليل الصورة يحتاج مفتاح Gemini.');
    final r = await _gemini(kGeminiModels.first, 'You turn UI screenshots into concise app specifications.',
        'Describe in Arabic, in under 120 words, the app to build from this design: its type, screens, features and main color as #RRGGBB. Output only the description.',
        image: (mime, base64Encode(bytes)));
    if (r.$1.trim().isEmpty) throw AppError('رد فارغ من الذكاء الاصطناعي.');
    return r.$1.trim();
  }

  List<_AiStep> _plan() => [
        if (geminiLinked) for (final m in kGeminiModels) _AiStep('Gemini', m, geminiKey, '', 'g'),
        if (aiLinked) for (final m in kAiFallback) _AiStep('OpenRouter', m, aiKey, 'https://openrouter.ai/api/v1', 'o'),
        if (customLinked) _AiStep('API', customModel, customKey, customUrl, 'c'),
        for (final e in extraKeys) ...[
          if (e['type'] == 'gemini') for (final m in kGeminiModels) _AiStep('Gemini', m, e['key']!, '', e['id']!),
          if (e['type'] == 'openrouter') for (final m in kAiFallback) _AiStep('OpenRouter', m, e['key']!, 'https://openrouter.ai/api/v1', e['id']!),
          if (e['type'] == 'openai') _AiStep('API', e['model'] ?? 'gpt-4o-mini', e['key']!, e['url'] ?? '', e['id']!),
        ],
      ];

  Future<void> _dropKey(_AiStep st) async {
    switch (st.src) {
      case 'g':
        await unlinkGemini();
      case 'o':
        await unlinkAi();
      case 'c':
        await unlinkCustom();
      default:
        await removeExtra(st.src);
    }
  }

  /// يجرّب كل المفاتيح بالتتابع (Gemini ← OpenRouter ← API ← الإضافية). عند حد المعدل أو العطل ينتقل للتالي تلقائيًا.
  /// يرجع (النص، هل انقطع بسبب الحد). يرمي AiUnavailable إذا تعذّر كل شيء.
  Future<(String, bool)> ai(String system, String prompt, {void Function(String)? log}) async {
    if (!hasAi) throw AiUnavailable('لا يوجد ذكاء اصطناعي مربوط.');
    AppError? last;
    final dead = <String>{};
    for (var pass = 0; pass < 3; pass++) {
      var rate = false;
      final plan = _plan().where((x) => !dead.contains(x.src)).toList();
      if (plan.isEmpty) break;
      for (final st in plan) {
        if (dead.contains(st.src)) continue;
        try {
          final r = st.who == 'Gemini' ? await _gemini(st.model, system, prompt, key: st.key) : await _chat(st.model, system, prompt, key: st.key, url: st.url);
          if (r.$1.trim().isNotEmpty) return r;
          last = AppError('رد فارغ من الذكاء الاصطناعي.');
        } on AppError catch (e) {
          last = e;
          if (e.auth) {
            dead.add(st.src);
            await _dropKey(st);
            log?.call('🔑 مفتاح ${st.who} لم يعد صالحًا — الانتقال لمفتاح آخر.');
            continue;
          }
          if (e.code == 429) rate = true;
          log?.call('↪️ تعذّر الموديل (${st.model}) — تجربة بديل…');
        } on TimeoutException {
          last = AppError('انتهت مهلة الاتصال بالذكاء الاصطناعي.');
          log?.call('↪️ انتهت مهلة الموديل (${st.model}) — تجربة بديل…');
        } on SocketException {
          last = AppError('لا يوجد اتصال بالإنترنت.');
          log?.call('↪️ لا يوجد اتصال بالإنترنت.');
        } on http.ClientException {
          last = AppError('لا يوجد اتصال بالإنترنت.');
          log?.call('↪️ لا يوجد اتصال بالإنترنت.');
        }
      }
      if (!hasAi) break;
      if (pass < 2) {
        log?.call(rate ? '⏳ حد معدل الطلبات، إعادة المحاولة بعد قليل…' : '⏳ إعادة المحاولة…');
        await Future.delayed(Duration(seconds: rate ? 15 : 4));
      }
    }
    throw AiUnavailable(last?.msg ?? 'فشل الاتصال بالذكاء الاصطناعي.');
  }
}

class _AiStep {
  final String who, model, key, url, src;
  const _AiStep(this.who, this.model, this.key, this.url, this.src);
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

  /// طلبات القراءة تُعاد تلقائيًا عند انقطاع الشبكة أو أخطاء الخادم المؤقتة.
  static Future<dynamic> api(String method, String path, {Object? body, Map<String, String>? headers, bool raw = false}) async {
    for (var i = 0;; i++) {
      try {
        return await _once(method, path, body: body, headers: headers, raw: raw);
      } on AppError catch (e) {
        if (method != 'GET' || i >= 3 || (e.code ?? 0) < 500) rethrow;
      } on SocketException {
        if (method != 'GET' || i >= 3) rethrow;
      } on TimeoutException {
        if (method != 'GET' || i >= 3) rethrow;
      } on http.ClientException {
        if (method != 'GET' || i >= 3) rethrow;
      }
      await Future.delayed(Duration(seconds: 2 << i));
    }
  }

  static Future<dynamic> _once(String method, String path, {Object? body, Map<String, String>? headers, bool raw = false}) async {
    final used = Session.i.token;
    final req = http.Request(method, Uri.parse(path.startsWith('http') ? path : 'https://api.github.com$path'));
    req.headers.addAll(_h(headers));
    if (body != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(body);
    }
    final res = await http.Response.fromStream(await _c.send(req).timeout(const Duration(seconds: 60)));
    if (res.statusCode == 401) {
      if (used == Session.i.token) await Session.i.unlinkGithub();
      throw AppError('انتهى ربط GitHub. أعد الربط.', auth: true, code: 401);
    }
    if (res.statusCode >= 400) {
      var msg = '';
      try {
        msg = (jsonDecode(utf8.decode(res.bodyBytes)) as Map)['message'].toString();
      } catch (_) {}
      final hint = res.statusCode == 404 ? ' — المستودع أو الصلاحية غير موجودة (تأكد أن الرمز يملك repo و workflow). جارٍ الإصلاح تلقائيًا.' : '';
      throw AppError('GitHub (${res.statusCode}): $msg$hint', code: res.statusCode);
    }
    if (raw) return utf8.decode(res.bodyBytes);
    if (res.bodyBytes.isEmpty) return null;
    return jsonDecode(utf8.decode(res.bodyBytes));
  }

  static Future<bool> repoExists(String repo) async {
    try {
      await api('GET', '/repos/$repo');
      return true;
    } on AppError catch (e) {
      if (e.code == 404) return false;
      rethrow;
    }
  }

  static Future<Map<String, dynamic>> createRepo(String name, bool private, String desc) async {
    final r = await api('POST', '/user/repos', body: {'name': name, 'private': private, 'description': desc, 'auto_init': true});
    return Map<String, dynamic>.from(r as Map);
  }

  /// يدفع الملفات في commit واحد ويرجع sha.
  static Future<String> push(String repo, String branch, Map<String, String> files, String msg, {Map<String, List<int>> binary = const {}}) async {
    for (var i = 0;; i++) {
      try {
        return await _push(repo, branch, files, msg, binary);
      } on AppError catch (e) {
        if (e.code != 422 || i >= 2) rethrow;
        await Future.delayed(const Duration(seconds: 3));
      }
    }
  }

  static Future<List<Map<String, dynamic>>> _blobs(String repo, Map<String, List<int>> binary) async => [
        for (final e in binary.entries)
          {'path': e.key, 'mode': '100644', 'type': 'blob', 'sha': (await api('POST', '/repos/$repo/git/blobs', body: {'content': base64Encode(e.value), 'encoding': 'base64'}))['sha']},
      ];

  /// ينشر نسخة الويب على فرع gh-pages ويفعّل GitHub Pages ويرجع الرابط.
  static Future<String> pages(String repo, Map<String, String> files) async {
    final t = await api('POST', '/repos/$repo/git/trees', body: {
      'tree': [for (final e in {...files, '.nojekyll': '\n'}.entries) {'path': e.key, 'mode': '100644', 'type': 'blob', 'content': e.value}]
    });
    final c = await api('POST', '/repos/$repo/git/commits', body: {'message': 'AppForge web', 'tree': t['sha'], 'parents': <String>[]});
    try {
      await api('POST', '/repos/$repo/git/refs', body: {'ref': 'refs/heads/gh-pages', 'sha': c['sha']});
    } on AppError catch (e) {
      if (e.code != 422) rethrow;
      await api('PATCH', '/repos/$repo/git/refs/heads/gh-pages', body: {'sha': c['sha'], 'force': true});
    }
    try {
      await api('POST', '/repos/$repo/pages', body: {'source': {'branch': 'gh-pages', 'path': '/'}});
    } on AppError catch (e) {
      if (e.code != 409) rethrow;
    }
    final parts = repo.split('/');
    return 'https://${parts[0].toLowerCase()}.github.io/${parts[1]}/';
  }

  static Future<String> _push(String repo, String branch, Map<String, String> files, String msg, Map<String, List<int>> binary) async {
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
      ...await _blobs(repo, binary),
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
  String upload, uploadedAt, releaseUrl; // upload: none | uploading | uploaded | failed
  String engine = 'builtin', webUrl = ''; // engine: builtin | ai | remix
  bool custom = false, community = false;
  bool login = false;
  String pay = 'free'; // free | paid | subscription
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
    this.upload = 'none',
    this.uploadedAt = '',
    this.releaseUrl = '',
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
        'upload': upload,
        'uploadedAt': uploadedAt,
        'releaseUrl': releaseUrl,
        'run': run,
        'history': history,
        'engine': engine,
        'webUrl': webUrl,
        'custom': custom,
        'community': community,
        'login': login,
        'pay': pay,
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
        upload: j['upload'] == 'uploading' ? 'none' : (j['upload'] ?? 'none'),
        uploadedAt: j['uploadedAt'] ?? '',
        releaseUrl: j['releaseUrl'] ?? '',
        run: j['run'] ?? 0,
        history: List<String>.from(j['history'] ?? []),
      )
        ..engine = j['engine'] ?? 'builtin'
        ..webUrl = j['webUrl'] ?? ''
        ..custom = j['custom'] == true
        ..community = j['community'] == true
        ..login = j['login'] == true
        ..pay = j['pay'] ?? 'free';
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

  Project create(String idea, {String? title, String kind = 'app'}) {
    final first = idea.trim().split(RegExp(r'[\n.!؟]')).first.trim();
    final p = Project(
      id: _rid(10),
      name: title ?? (first.runes.length <= 30 ? first : String.fromCharCodes(first.runes.take(30))),
      kind: kind,
      appId: 'com.forge.a${_rid(8)}',
      created: DateTime.now().toIso8601String().substring(0, 10),
    );
    items.insert(0, p);
    save();
    return p;
  }

  /// يفصل المشاريع عن مستودعات حساب سابق (تبقى الملفات المولّدة على الجهاز).
  void detachRepos(bool Function(String repo) test) {
    var changed = false;
    for (final p in items) {
      if (p.repo.isEmpty || !test(p.repo)) continue;
      if (p.apk.isNotEmpty) {
        try {
          File(p.apk).deleteSync();
        } catch (_) {}
      }
      p.repo = p.apk = p.releaseUrl = p.uploadedAt = p.webUrl = '';
      p.branch = 'main';
      p.run = 0;
      p.upload = 'none';
      p.status = 'local';
      p.community = false;
      p.appId = 'com.forge.a${_rid(8)}';
      changed = true;
    }
    if (changed) save();
  }

  List<Project> get uploaded => items.where((e) => e.upload == 'uploaded').toList();
  int get uploadedCount => uploaded.length;

  /// يحذف ملفات APK المنزّلة من الجهاز مع إبقاء المشاريع.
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

  void clear() {
    for (final p in List<Project>.from(items)) {
      if (p.apk.isNotEmpty) {
        try {
          final f = File(p.apk);
          if (f.existsSync()) f.deleteSync();
        } catch (_) {}
      }
    }
    for (final p in items) {
      LocalStore.delete(p.id);
    }
    Job.resetAll();
    items = [];
    save();
  }

  void remove(Project p) {
    if (p.apk.isNotEmpty) {
      try {
        final f = File(p.apk);
        if (f.existsSync()) f.deleteSync();
      } catch (_) {}
    }
    LocalStore.delete(p.id);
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
GAME RULES: build a real complete game matching the description: 2D canvas, or light 3D with raw WebGL or canvas projection when asked. requestAnimationFrame with a fixed timestep, smooth physics (gravity, velocity, friction, collisions), devicePixelRatio scaling, particles and screen shake, synthesized sound effects with a mute button, at least 5 levels with distinct layouts and rising difficulty, score, lives, start/level/pause/game-over/win overlays, responsive multi-touch controls plus keyboard, auto-pause on visibilitychange, progress and best score saved in localStorage.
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
  static void resetAll() => _all.clear();

  int _ep = 0;
  void _guard() {
    if (_ep != Session.i.epoch) throw AppError('أُلغيت العملية بسبب تسجيل الخروج.');
  }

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
    await _exec((e) => e == null ? _generateAll(Session.i.withFeatures(request), edit: false) : _fixFiles(e));
  }

  Future<void> edit(String request) async {
    p.history.add(request);
    await _exec((e) => e == null ? _generateAll(Session.i.withFeatures(request), edit: true) : _fixFiles(e));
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

  /// بناء APK من الملفات المحفوظة دون إعادة توليد.
  Future<void> build() => _exec((e) => e == null ? _current() : _fixFiles(e));

  /// يطبّق الاسم/اللون/الأيقونة الجديدة.
  Future<void> applyIdentity() => _exec((e) async {
        if (e != null) return _fixFiles(e);
        return p.engine == 'builtin' ? _offline() : _current();
      });

  /// يستخرج الحسابات والدفع من الوصف (الأحدث يغلب)، وتبقى محفوظة مع المشروع.
  void _features() {
    if (p.history.isEmpty) return;
    final last = p.history.last;
    var login = wantsLogin(last);
    // الشبكات والمتاجر المدمجة لها حساباتها الخاصة ما لم يُطلب Google/Facebook صراحة.
    if (login == true && (p.kind == 'social' || p.kind == 'store' || (p.kind == 'app' && const ['social', 'store'].contains(detectKind(last)))) && !RegExp(r'google|facebook|جوجل|غوغل|فيسبوك', caseSensitive: false).hasMatch(last)) login = null;
    if (login != null) p.login = login;
    p.pay = wantsPay(last) ?? p.pay;
  }

  Future<Map<String, String>> _current() async {
    var f = await LocalStore.read(p.id);
    if (f.isEmpty && p.repo.isNotEmpty) f = await GH.readFiles(p.repo, p.branch, kWww);
    f.removeWhere((k, _) => k.endsWith('backend.js') || k.endsWith('sdk.js'));
    return f.length >= 3 ? f : _offline();
  }

  Future<void> _exec(Future<Map<String, String>> Function(String? err) produce, {String? initialErr}) async {
    if (busy) return;
    busy = true;
    _ep = Session.i.epoch;
    error = null;
    notice = null;
    logs.clear();
    stage = 0;
    p.status = 'building';
    notifyListeners();
    Notifier.i.begin(p.name);
    try {
      String? err = initialErr;
      for (var attempt = 1; attempt <= 3; attempt++) {
        _features();
        final web = await produce(err);
        final page = web['$kWww/index.html'];
        if (page != null) web['$kWww/index.html'] = withSdkTag(page);
        await LocalStore.write(p.id, web);
        _save();
        if (!Session.i.ghLinked) {
          p.status = 'local';
          log('✅ المشروع جاهز على جهازك. صدّر نسخة الويب، أو اربط GitHub لبناء APK.');
          Notifier.i.done(p.name, 'نسخة الويب جاهزة');
          return;
        }
        await _ensureRepo();
        stage = 4;
        log('📤 رفع الملفات إلى GitHub…');
        final icon = await LocalStore.icon(p.id);
        final files = {...projectFiles(p, customIcon: icon != null), ...web};
        if (p.engine != 'builtin') {
          final kind = p.kind, color = p.color, orientation = p.orientation;
          for (final e in offlineFiles(p, p.history.isEmpty ? p.name : p.history.join('\n')).entries) {
            files['fallback/${e.key.split('/').last}'] = e.key.endsWith('.html') ? withSdkTag(e.value) : e.value;
          }
          p.kind = kind;
          p.color = color;
          p.orientation = orientation;
        }
        _guard();
        final msg = 'AppForge: ${p.history.isEmpty ? 'build' : p.history.last.replaceAll('\n', ' ')}';
        final sha = await _pushHealed(files, String.fromCharCodes(msg.runes.take(70)), {if (icon != null) 'app/src/main/res/drawable-nodpi/ic_user.png': icon});
        log('⏳ بدأ البناء على GitHub Actions…');
        final run = await _awaitRun(sha);
        final done = await _watch(run);
        if (done['conclusion'] == 'success') {
          // البناء نجح: نسجّل رقمه فورًا ليظهر زر «تثبيت» حتى لو تعثّر التنزيل، ويعيد الزر المحاولة.
          p.run = (done['run_number'] as num?)?.toInt() ?? p.run;
          p.status = 'ok';
          _save();
          notifyListeners();
          try {
            await _getApk(done);
          } catch (e) {
            if (e is AppError && e.auth) rethrow;
            p.status = 'ok';
            error = null;
            notice = 'اكتمل البناء ✅ لكن تعذّر تنزيل الملف تلقائيًا. اضغط «تثبيت» للمحاولة مجددًا.';
            log('✅ اكتمل البناء — اضغط «تثبيت».');
            Notifier.i.done(p.name, 'APK جاهز للتثبيت');
            return;
          }
          if (Session.i.autoUpload) await _upload(quiet: true);
          Notifier.i.done(p.name, 'APK جاهز للتثبيت');
          await install();
          return;
        }
        log('🔧 معالجة مشكلة البناء تلقائيًا…');
        err = await _failureLog(done['id'] as int);
        failLog = err;
      }
      p.status = 'failed';
      throw AppError('فشل البناء بعد 3 محاولات. اضغط «إصلاح تلقائي» أو عدّل الوصف.');
    } catch (e) {
      if (p.status == 'building') p.status = _ep == Session.i.epoch ? 'failed' : 'local';
      error = errText(e);
      logs.add('⚠️ $error');
      Notifier.i.fail(p.name, error!);
    } finally {
      busy = false;
      progress = null;
      Notifier.i.endProgress();
      _save();
      notifyListeners();
    }
  }

  /// دفع الملفات مع إصلاح صامت: 404 (مستودع محذوف/غير موجود) ← إعادة إنشائه، وانقطاع الشبكة ← إعادة المحاولة.
  Future<String> _pushHealed(Map<String, String> files, String msg, Map<String, List<int>> binary) async {
    for (var i = 0;; i++) {
      try {
        return await GH.push(p.repo, p.branch, files, msg, binary: binary);
      } on AppError catch (e) {
        if (e.auth || i >= 3) rethrow;
        if (e.code == 404) {
          log('🛟 إصلاح تلقائي: التحقق من المستودع…');
          var ok = false;
          try {
            ok = await GH.repoExists(p.repo);
          } catch (_) {}
          if (!ok) {
            p.repo = '';
            p.run = 0;
            _save();
            await _createRepo();
            _save();
            log('📦 أُنشئ مستودع جديد تلقائيًا.');
          } else {
            await Future.delayed(const Duration(seconds: 3));
          }
          continue;
        }
        if ((e.code ?? 0) >= 500 || e.code == 409 || e.code == 422) {
          await Future.delayed(Duration(seconds: 3 * (i + 1)));
          continue;
        }
        rethrow;
      } on SocketException {
        if (i >= 3) rethrow;
        await Future.delayed(Duration(seconds: 3 * (i + 1)));
      } on TimeoutException {
        if (i >= 3) rethrow;
        await Future.delayed(Duration(seconds: 3 * (i + 1)));
      } on http.ClientException {
        if (i >= 3) rethrow;
        await Future.delayed(Duration(seconds: 3 * (i + 1)));
      }
    }
  }

  /// زر «تثبيت»: يثبّت الملف المحلي، أو ينزّله من إصدار GitHub أولًا إن لم يكن موجودًا.
  Future<void> getAndInstall() async {
    if (busy) return;
    notice = null;
    error = null;
    if (p.apk.isNotEmpty && File(p.apk).existsSync()) return install();
    if (p.repo.isEmpty || (p.run == 0 && p.status != 'ok')) {
      notice = 'ابنِ التطبيق أولًا ثم اضغط تثبيت.';
      notifyListeners();
      return;
    }
    busy = true;
    _ep = Session.i.epoch;
    notifyListeners();
    try {
      await _getApk({'run_number': p.run});
      busy = false;
      await install();
    } catch (e) {
      error = errText(e);
      notice = 'تعذّر التنزيل. افتح صفحة الإصدارات ونزّل APK يدويًا.';
    } finally {
      busy = false;
      progress = null;
      _save();
      notifyListeners();
    }
  }

  Future<void> _ensureRepo() async {
    if (p.repo.isNotEmpty) return;
    await _createRepo();
    _save();
  }

  Future<void> _createRepo() async {
    stage = 1;
    log('📦 إنشاء مستودع GitHub…');
    for (var i = 0; i < 3; i++) {
      final name = 'forge-${_rid(6)}';
      try {
        final repo = await GH.createRepo(name, true, 'Built by AppForge: ${p.name}');
        _guard();
        p.repo = repo['full_name'] as String;
        p.branch = (repo['default_branch'] ?? 'main').toString();
        return;
      } on AppError catch (e) {
        if (e.code == 422 && i < 2) continue;
        rethrow;
      }
    }
  }

  // ── التصدير والنشر ──
  Future<Map<String, String>> _webFiles() async {
    final f = await _current();
    return {for (final e in f.entries) e.key.split('/').last: e.key.endsWith('.html') ? withSdkTag(e.value) : e.value, 'backend.js': backendFor(p), 'sdk.js': sdkFor(p)};
  }

  Future<void> _task(Future<void> Function() act) async {
    if (busy) return;
    busy = true;
    _ep = Session.i.epoch;
    error = null;
    notice = null;
    notifyListeners();
    try {
      await act();
    } catch (e) {
      error = errText(e);
    } finally {
      busy = false;
      Notifier.i.endProgress();
      _save();
      notifyListeners();
    }
  }

  /// ملف HTML واحد يعمل في أي متصفح (لا يحتاج أي ربط).
  Future<void> exportHtml() => _task(() async {
        final f = await _webFiles();
        final path = await LocalStore.singleHtml(p.id, f);
        final r = await OpenFilex.open(path, type: 'text/html');
        notice = r.type == ResultType.done ? 'تم تصدير نسخة الويب.' : 'حُفظ الملف في: $path';
      });

  Future<void> _publishPages() async {
    await _ensureRepo();
    await GH.api('PATCH', '/repos/${p.repo}', body: {'private': false});
    final files = await _webFiles();
    _guard();
    final url = await GH.pages(p.repo, files);
    p.webUrl = url;
    await GH.api('PATCH', '/repos/${p.repo}', body: {'homepage': url});
    log('🌐 $url');
  }

  Future<void> publishWeb() => _task(() async {
        await _publishPages();
        notice = 'نُشر رابط الويب. قد يستغرق ظهوره دقيقة أو دقيقتين.';
      });

  Future<void> publishCommunity() => _task(() async {
        if (p.status != 'ok') throw AppError('ابنِ التطبيق أولًا ثم ارفعه.');
        await _publishPages();
        await GH.api('PUT', '/repos/${p.repo}/topics', body: {'names': ['appforge-app']});
        await GH.api('PATCH', '/repos/${p.repo}', body: {'description': p.name});
        p.community = true;
        notice = 'نُشر في المجتمع ✅';
      });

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
      if (i == 6) throw AiUnavailable('لم يكتمل الملف');
      log('✂️ استكمال الملف (جزء ${i + 2})…');
    }
    final cut = out.indexOf(endMark);
    if (cut >= 0) out = out.substring(0, cut);
    return '${out.trimRight()}\n';
  }

  /// يولّد ملفات الويب بالذكاء الاصطناعي إن وُجد، وإلا بالمولّد المدمج. لا يتوقف البناء عند تعذّر الذكاء الاصطناعي.
  Future<Map<String, String>> _generateAll(String request, {required bool edit}) async {
    if (!edit && p.kind == 'app') p.kind = detectKind(request);
    if (edit) return _editApp(request);
    // الشبكات الاجتماعية والمتاجر تستخدم المعمارية المدمجة المختبرة، والذكاء الاصطناعي يخصّص هويتها.
    if (p.kind == 'social' || p.kind == 'store') {
      // الوصف المفصّل يُبنى كاملًا بالذكاء الاصطناعي، والقصير يستخدم المعمارية المختبرة.
      if (Session.i.hasAi && request.length > 280) return _generateOrFallback(request);
      if (Session.i.hasAi && !p.custom) await _brand(request);
      p.engine = 'builtin';
      return _offline();
    }
    return _generateOrFallback(request);
  }

  Future<Map<String, String>> _generateOrFallback(String request) async {
    if (Session.i.hasAi) {
      try {
        final f = await _generateAi(request);
        if (!_healthy(f)) throw AiUnavailable('ملفات ناقصة');
        p.engine = 'ai';
        return f;
      } on AppError catch (e) {
        log('🛟 ${e.msg} — متابعة بنسخة مستقرة.');
      }
    } else {
      log('🧩 البناء الاحترافي المدمج يعمل بدون مفاتيح.');
    }
    p.engine = 'builtin';
    return _offline();
  }

  /// التعديل: يغيّر الكود الحالي نفسه (لا يعيد توليده) فتبقى مفاتيح التخزين والبيانات كما هي.
  Future<Map<String, String>> _editApp(String request) async {
    stage = 2;
    log('📖 قراءة الكود الحالي…');
    final before = await _current();
    if (Session.i.hasAi) {
      final cur = {for (final e in before.entries) e.key.split('/').last: e.value};
      final code = cur.entries.map((e) => '=== ${e.key} ===\n${e.value}').join('\n');
      var note = '';
      for (var i = 0; i < 2; i++) {
        try {
          stage = 3;
          log('✏️ تطبيق التعديل على الكود…');
          final patch = await _genFile('$kPatchSystem\n$kSdkRules', 'CHANGE REQUEST:\n$request\n\nCURRENT FILES:\n$code\n$note\nFinish with @@DONE', '@@DONE');
          final next = applyPatch(cur, patch);
          var out = next == null ? null : {for (final e in next.entries) '$kWww/${e.key}': e.value};
          if (out != null && _healthy(out)) {
            out = await _review(out, request, before: before);
            p.engine = 'ai';
            return out;
          }
          note = 'Your previous edit blocks did not apply. Copy SEARCH lines exactly and make each unique.';
        } on AppError catch (e) {
          log('🛟 ${e.msg}');
          break;
        }
      }
      notice = 'تعذّر تطبيق التعديل. بقي التطبيق كما هو، جرّب وصفًا أدق.';
      return before;
    }
    if (p.engine == 'builtin') {
      final next = _offline();
      final same = next.entries.every((e) => before[e.key] == e.value || before[e.key] == withSdkTag(e.value));
      if (same && wantsLogin(request) == null && wantsPay(request) == null) {
        notice = 'بدون مفتاح ذكاء اصطناعي تُطبَّق فقط تعديلات: اللون، المظهر، الأقسام الجاهزة، الدخول والدفع.';
      }
      return next;
    }
    if (wantsLogin(request) == null && wantsPay(request) == null) notice = 'تعديل كود هذا التطبيق يحتاج مفتاح ذكاء اصطناعي. بقي التطبيق كما هو.';
    return before;
  }

  bool _healthy(Map<String, String> f) {
    final html = (f['$kWww/index.html'] ?? '').toLowerCase();
    return html.contains('<body') && html.contains('</html>') && html.contains('app.js') && (f['$kWww/app.js'] ?? '').length > 200 && (f['$kWww/style.css'] ?? '').contains('{');
  }

  Future<void> _brand(String request) async {
    try {
      log('🧭 تحليل الفكرة والتخطيط…');
      final r = await _genFile(kPlanSystem, '$request\n\nFinish with @@DONE', '@@DONE');
      final j = jsonDecode(r.substring(r.indexOf('{'), r.lastIndexOf('}') + 1)) as Map;
      final nm = (j['name'] ?? '').toString().trim();
      if (nm.isNotEmpty) p.name = String.fromCharCodes(nm.runes.take(30));
      final col = (j['color'] ?? '').toString();
      if (RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(col)) p.color = col;
    } catch (_) {
      log('🛟 متابعة بالهوية الافتراضية.');
    }
  }

  Map<String, String> _offline() {
    stage = 3;
    log('🧱 توليد الهيكل والمنطق والتصميم (معمارية منظّمة)…');
    final f = offlineFiles(p, p.history.isEmpty ? p.name : p.history.join('\n'));
    _save();
    return f;
  }

  Future<Map<String, String>> _generateAi(String request) async {
    stage = 2;
    log('🧭 تحليل الفكرة والتخطيط…');
    var plan = <String, dynamic>{};
    try {
      for (var t = 0; t < 2; t++) {
        try {
          final r = await _genFile(kPlanSystem, '$request\n\nFinish with @@DONE', '@@DONE');
          plan = Map<String, dynamic>.from(jsonDecode(r.substring(r.indexOf('{'), r.lastIndexOf('}') + 1)) as Map);
          break;
        } on AppError {
          rethrow;
        } catch (_) {
          if (t == 1) rethrow;
          log('🔧 إعادة صياغة الخطة…');
        }
      }
      final nm = (plan['name'] ?? '').toString().trim();
      if (nm.isNotEmpty && !p.custom) p.name = nm.runes.length <= 30 ? nm : String.fromCharCodes(nm.runes.take(30));
      final col = (plan['color'] ?? '').toString();
      if (!p.custom && RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(col)) p.color = col;
      if (p.kind != 'social' && p.kind != 'store') p.kind = plan['kind'] == 'game' ? 'game' : 'app';
      final o = (plan['orientation'] ?? 'any').toString();
      p.orientation = (o == 'portrait' || o == 'landscape') ? o : 'any';
      if (plan['accounts'] == true && wantsLogin(request) != false) p.login = true;
      if (wantsPay(request) == null && const ['paid', 'subscription'].contains(plan['monetization'])) p.pay = plan['monetization'] as String;
    } on AppError {
      rethrow;
    } catch (_) {
      plan = {'name': p.name, 'kind': p.kind};
    }
    _save();
    final sys = '$kBaseRules\n$kSdkRules\n$kArchRules${p.kind == 'game' ? '\n$kGameRules' : ''}';
    final screens = plan['screens'] is List ? plan['screens'] as List : const [];
    final base = 'USER REQUEST:\n$request\n\nPLAN:\n${jsonEncode(plan)}\n';
    stage = 3;

    log('🧱 كتابة الهيكل…');
    final html = await _genChecked(
      sys,
      '$base\nWrite index.html: the STRUCTURE only. Start with <!DOCTYPE html>; include <meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no,viewport-fit=cover">, <link rel="stylesheet" href="style.css"> in head and <script src="app.js"></script> at the end of body. Include every screen of the plan and the navigation (initially hidden ones carry class "hidden"), and every element listed in the plan\'s "elements" with exactly that id. Give every dynamic or interactive element an id or class; ids are unique. Use real content and labels for the project (never paste the request text). No inline CSS or JS, no onclick attributes. Finish with <!--END-->',
      '<!--END-->',
      html: true,
    );
    final contract = idContract(html);

    // التطبيقات الكبيرة: نواة ثم دفعات شاشات (3 لكل دفعة). الألعاب ملف واحد متماسك.
    final batches = <List>[
      if (p.kind != 'game' && screens.length > 3)
        for (var i = 0; i < screens.length && i < 12; i += 3) screens.sublist(i, min(i + 3, min(screens.length, 12))),
    ];
    log('⚙️ كتابة المنطق…');
    var js = await _genChecked(
      sys,
      batches.isEmpty
          ? '$base\nHere is index.html (use ONLY ids/classes that exist in it):\n$html\nELEMENT CONTRACT: $contract\nWrite app.js: ALL the logic, complete and working. Initialize after DOMContentLoaded. Finish with /*END*/'
          : '$base\nHere is index.html:\n$html\nWrite the CORE of app.js only: define window.App = {store (localStorage, keys prefixed "app:"), ui helpers, register(screenId, init), go(screenId)}, wire navigation, and on DOMContentLoaded run every registered init. Screen logic is added later in separate blocks. Finish with /*END*/',
      '/*END*/',
      js: true,
    );
    final core = js;
    for (var i = 0; i < batches.length; i++) {
      log('🧩 دفعة الشاشات ${i + 1}/${batches.length}…');
      final part = await _genChecked(
        sys,
        '$base\nindex.html:\n$html\nELEMENT CONTRACT: $contract\nCORE already written:\n$core\nWrite the complete logic for ONLY these screens: ${jsonEncode(batches[i])}\nOutput one IIFE ";(function(){ ... })();" that uses window.App.register. Do not redefine the core. Finish with /*END*/',
        '/*END*/',
        js: true,
      );
      js = '$js\n$part';
    }

    log('🎨 كتابة التصميم…');
    final classes = <String>{
      ...RegExp(r'''classList\.(?:add|remove|toggle|contains)\(\s*['"]([\w-]+)['"]''').allMatches(js).map((m) => m.group(1)!),
      ...RegExp(r'''className\s*=\s*['"]([^'"]+)['"]''').allMatches(js).expand((m) => m.group(1)!.split(' ')),
    }..removeWhere((e) => e.isEmpty);
    final css = await _genChecked(
      sys,
      '$base\nHere is index.html:\n$html\nELEMENT CONTRACT: $contract\nClasses toggled or created by JavaScript: ${classes.join(', ')}\nWrite style.css following the plan\'s distinct visual identity with theme color ${p.color}: modern, responsive, readable on small phones, RTL-safe (logical properties), full-screen without page scroll for games, with .hidden{display:none!important}. Style every id and class used in index.html and every class toggled by JavaScript, including empty, loading and error states. Finish with /*END*/',
      '/*END*/',
      css: true,
    );
    final page = html.contains('backend.js') ? html : html.replaceFirst(RegExp(r'<script[^>]*app\.js'), '<script src="backend.js" data-fab="1"></script>\n<script src="app.js');
    return _review({'$kWww/index.html': page, '$kWww/app.js': js, '$kWww/style.css': css}, request);
  }

  /// يولّد جزءًا ويتحقق منه (أقواس/توازن). عند الخلل يعيد توليده مرة واحدة بصمت.
  Future<String> _genChecked(String system, String user, String endMark, {bool html = false, bool js = false, bool css = false}) async {
    var out = '';
    String? bad;
    for (var t = 0; t < 2; t++) {
      try {
        out = await _genFile(system, t == 0 ? user : '$user\n\nIMPORTANT: a previous attempt had a defect ($bad). Write the file again completely and carefully, with balanced brackets and quotes.', endMark, html: html);
      } on AiUnavailable catch (e) {
        if (t == 1 || !e.msg.contains('لم يكتمل')) rethrow;
        log('🔧 إعادة توليد الجزء…');
        bad = 'incomplete output';
        continue;
      }
      bad = js ? jsBalanceError(out) : (css ? cssBalanceError(out) : null);
      if (bad == null) return out;
      if (t == 0) log('🔧 تصحيح تلقائي لجزء من الكود…');
    }
    return out;
  }

  /// مراجعة ذاتية صامتة: فحص ثابت ← إصلاح بالذكاء الاصطناعي (تعديلات صغيرة) ← تنظيف حتمي ← سدّ المعرّفات الناقصة.
  /// before: عند التعديل تُتجاهل الملاحظات الموجودة أصلًا، ويُمنع حذف مفاتيح التخزين القديمة.
  Future<Map<String, String>> _review(Map<String, String> files, String request, {Map<String, String>? before}) async {
    var cur = tidyWeb(files);
    final ignore = before == null ? <String>{} : lintWeb(before).map((e) => e.key).toSet();
    List<WebIssue> issues() {
      final l = lintWeb(cur, request: before == null ? request : '').where((e) => !ignore.contains(e.key)).toList();
      if (before != null) {
        final lost = lostStorageKeys(_baseNames(before), _baseNames(cur));
        if (lost.isNotEmpty) l.add(WebIssue('app.js', 'saved-data keys were removed (old data would be lost): ${lost.take(8).join(', ')}. Restore them exactly'));
      }
      return l;
    }

    for (var round = 0; round < 2; round++) {
      final found = issues();
      if (found.isEmpty) return cur;
      if (!Session.i.hasAi) break;
      log('🔍 مراجعة ذاتية: إصلاح ${found.length} ملاحظة…');
      try {
        final names = found.map((e) => e.file).toSet();
        final b = _baseNames(cur);
        final size = names.fold<int>(0, (a, n) => a + (b[n]?.length ?? 0));
        if (size > 60000) break;
        final code = [
          for (final n in {...names, if (names.contains('app.js')) 'index.html'}) '=== $n ===\n${b[n] ?? ''}',
        ].join('\n');
        final patch = await _genFile(
          '$kReviewSystem\n$kPatchSystem',
          'DEFECTS:\n${found.map((e) => '- $e').join('\n')}\n\nFILES:\n$code\nFinish with @@DONE',
          '@@DONE',
        );
        final next = applyPatch(b, patch);
        if (next == null) continue;
        final cand = tidyWeb({for (final e in next.entries) '$kWww/${e.key}': e.value});
        if (!_healthy(cand)) continue;
        final prev = cur;
        cur = cand;
        if (issues().length > found.length) cur = prev;
      } on AppError catch (e) {
        log('🛟 ${e.msg}');
        break;
      }
    }
    return stubMissing(cur);
  }

  Map<String, String> _baseNames(Map<String, String> f) => {for (final e in f.entries) e.key.split('/').last: e.value};

  // ── إصلاح تلقائي: أي فشل في كود مولّد بالذكاء الاصطناعي يُستبدل بالنسخة المستقرة ──
  Future<Map<String, String>> _fixFiles(String err) async {
    stage = 3;
    if (p.engine == 'builtin') return _offline();
    if (Session.i.hasAi) {
      try {
        final cur = await _current();
        final names = ['app.js', 'index.html', 'style.css'].where((n) => err.contains(n) && cur['$kWww/$n'] != null);
        for (final n in names.toList()) {
          log('🔧 إصلاح $n…');
          final end = n.endsWith('.html') ? '<!--END-->' : '/*END*/';
          cur['$kWww/$n'] = await _genFile(
            kBaseRules,
            'The build failed. Return the COMPLETE corrected $n. Keep everything that works.\n\nBUILD LOG:\n${_tail(err, 4000)}\n\nCURRENT $n:\n${cur['$kWww/$n']}\n\nFinish with $end',
            end,
            html: n.endsWith('.html'),
          );
        }
        if (_healthy(cur)) return cur;
      } on AppError catch (e) {
        log('🛟 ${e.msg}');
      }
    }
    p.engine = 'builtin';
    return _offline();
  }

  Future<Map<String, dynamic>> _awaitRun(String sha) async {
    stage = 5;
    for (var i = 0; i < 60; i++) {
      _guard();
      Map<String, dynamic>? r;
      try {
        r = await GH.runFor(p.repo, sha);
      } on AppError catch (e) {
        if (e.auth || (e.code != 404 && (e.code ?? 0) < 500)) rethrow;
      }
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
      _guard();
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
    final n = (run['run_number'] as num?)?.toInt() ?? 0;
    stage = 6;
    log('📥 تنزيل ملف APK…');
    dynamic rel;
    for (var i = 0; i < (n > 0 ? 8 : 0) && rel == null; i++) {
      try {
        rel = await GH.api('GET', '/repos/${p.repo}/releases/tags/build-$n');
      } on AppError catch (e) {
        if (e.code != 404) rethrow;
        await Future.delayed(const Duration(seconds: 3));
      }
    }
    if (rel == null) {
      try {
        rel = await GH.api('GET', '/repos/${p.repo}/releases/latest');
      } catch (_) {}
    }
    if (rel == null) throw AppError('لم يتم العثور على ملف APK في إصدارات المستودع.');
    final assets = (rel['assets'] as List).where((x) => x['name'].toString().endsWith('.apk')).toList();
    if (assets.isEmpty) throw AppError('لم يتم العثور على ملف APK في الإصدار.');
    if ((rel['body'] ?? '').toString().contains('healed')) {
      final f = offlineFiles(p, p.history.isEmpty ? p.name : p.history.join('\n'));
      await LocalStore.write(p.id, f);
      p.engine = 'builtin';
      log('🛟 صُحّح الكود تلقائيًا باستخدام النسخة المستقرة.');
    }
    final uri = await GH.redirect('/repos/${p.repo}/releases/assets/${assets.first['id']}', accept: 'application/octet-stream');
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/${p.id}-$n.apk');
    _guard();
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
    if (n > 0) p.run = n;
    p.upload = 'none';
    p.status = 'ok';
    failLog = null;
    _save();
    log('✅ التطبيق جاهز (بناء رقم $n)');
  }

  /// رفع التطبيق: يتأكد أن APK منشور في إصدار GitHub للمستودع ويسجّله كتطبيق مرفوع.
  Future<void> upload() => _upload(quiet: false);

  Future<void> _upload({required bool quiet}) async {
    if (p.repo.isEmpty || p.run == 0 || p.status != 'ok') {
      notice = 'ابنِ التطبيق أولًا ثم ارفعه.';
      notifyListeners();
      return;
    }
    p.upload = 'uploading';
    notice = null;
    _save();
    notifyListeners();
    try {
      dynamic rel;
      for (var i = 0; i < 4 && rel == null; i++) {
        try {
          rel = await GH.api('GET', '/repos/${p.repo}/releases/tags/build-${p.run}');
        } on AppError catch (e) {
          if (e.code != 404 || i == 3) rethrow;
          await Future.delayed(const Duration(seconds: 3));
        }
      }
      final apks = (rel['assets'] as List).where((x) => x['name'].toString().endsWith('.apk')).toList();
      if (apks.isEmpty) throw AppError('لم يتم العثور على ملف APK في إصدار GitHub.');
      p.upload = 'uploaded';
      p.uploadedAt = DateTime.now().toIso8601String().substring(0, 16).replaceFirst('T', ' ');
      p.releaseUrl = (rel['html_url'] ?? 'https://github.com/${p.repo}/releases').toString();
      log('☁️ تم رفع التطبيق إلى GitHub (إصدار build-${p.run}).');
      Notifier.i.info('تم رفع التطبيق ✅');
    } catch (e) {
      p.upload = 'failed';
      if (!quiet) notice = 'تعذّر الرفع: ${errText(e)}';
      log('⚠️ تعذّر رفع التطبيق: ${errText(e)}');
    } finally {
      _save();
      notifyListeners();
    }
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
    _ep = Session.i.epoch;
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
        if (Session.i.autoUpload) await _upload(quiet: true);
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
