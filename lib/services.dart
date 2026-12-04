import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class AppError implements Exception {
  final String msg;
  final int? code;
  AppError(this.msg, [this.code]);
  @override
  String toString() => msg;
}

Future<http.Response> _send(Future<http.Response> Function() f) async {
  try {
    return await f().timeout(const Duration(minutes: 6));
  } on SocketException {
    throw AppError('لا يوجد اتصال بالإنترنت. تحقق من الشبكة وحاول مجددًا.');
  } on TimeoutException {
    throw AppError('انتهت مهلة الطلب. حاول مرة أخرى.');
  } on http.ClientException {
    throw AppError('تعذّر الاتصال بالخادم. تحقق من الإنترنت.');
  }
}

// ───────────── الإعدادات ─────────────
class Settings {
  String ghToken = '', ghUser = '', aiKey = '', provider = 'gemini', model = '';
  static const _s = FlutterSecureStorage();

  static Future<Settings> load() async {
    final s = Settings();
    try {
      s.ghToken = await _s.read(key: 'ghToken') ?? '';
      s.ghUser = await _s.read(key: 'ghUser') ?? '';
      s.aiKey = await _s.read(key: 'aiKey') ?? '';
      s.provider = await _s.read(key: 'provider') ?? 'gemini';
      s.model = await _s.read(key: 'model') ?? '';
    } catch (_) {}
    return s;
  }

  Future<void> save() async {
    await _s.write(key: 'ghToken', value: ghToken);
    await _s.write(key: 'ghUser', value: ghUser);
    await _s.write(key: 'aiKey', value: aiKey);
    await _s.write(key: 'provider', value: provider);
    await _s.write(key: 'model', value: model);
  }

  String get effectiveModel =>
      model.isNotEmpty ? model : (provider == 'claude' ? 'claude-sonnet-5-5' : 'gemini-2.5-flash');
  bool get ready => ghToken.isNotEmpty && aiKey.isNotEmpty;
}

// ───────────── المشاريع ─────────────
class Project {
  String id, title, kind, owner, repo, sha, date;
  bool isPrivate;
  Map<String, String> files;
  Project({
    required this.id,
    required this.title,
    required this.kind,
    required this.owner,
    required this.repo,
    required this.sha,
    required this.date,
    required this.isPrivate,
    required this.files,
  });

  Map<String, dynamic> toJson() => {
        'id': id, 'title': title, 'kind': kind, 'owner': owner, 'repo': repo,
        'sha': sha, 'date': date, 'isPrivate': isPrivate, 'files': files,
      };

  factory Project.fromJson(Map<String, dynamic> j) => Project(
        id: j['id'] as String,
        title: j['title'] as String,
        kind: j['kind'] as String,
        owner: j['owner'] as String,
        repo: j['repo'] as String,
        sha: j['sha'] as String,
        date: j['date'] as String,
        isPrivate: j['isPrivate'] as bool,
        files: Map<String, String>.from(j['files'] as Map),
      );
}

class Repo {
  static Future<List<Project>> all() async {
    final sp = await SharedPreferences.getInstance();
    try {
      final l = jsonDecode(sp.getString('projects') ?? '[]') as List;
      return l.map((e) => Project.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> _save(List<Project> l) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString('projects', jsonEncode(l.map((e) => e.toJson()).toList()));
  }

  static Future<void> upsert(Project p) async {
    final l = await all();
    final i = l.indexWhere((e) => e.id == p.id);
    if (i >= 0) {
      l[i] = p;
    } else {
      l.insert(0, p);
    }
    await _save(l);
  }

  static Future<void> remove(String id) async {
    final l = await all();
    l.removeWhere((e) => e.id == id);
    await _save(l);
  }
}

// ───────────── الذكاء الاصطناعي ─────────────
const kSystem = r'''You are an expert Flutter developer. Output the COMPLETE source files of a Flutter Android project for the user's request.
Output ONLY files in exactly this format, with no other text:
=== FILE: relative/path ===
file content
=== END ===

Rules:
- Allowed files: pubspec.yaml, lib/**/*.dart, and optionally android_permissions.txt (one Android permission per line, e.g. android.permission.VIBRATE; INTERNET is added automatically).
- NEVER output android/, ios/, test/, .github/, binary files, or anything that references assets, fonts, images, or API keys that do not exist. Draw visuals with widgets, CustomPaint and Material icons.
- Flutter 3.27 / Dart 3.6 stable. pubspec.yaml: lowercase_underscore name, sdk '>=3.4.0 <4.0.0', flutter sdk dependency, and as few well-known stable packages as possible.
- Material 3, modern responsive UI, Arabic text, full RTL: in MaterialApp use builder: (c, child) => Directionality(textDirection: TextDirection.rtl, child: child!).
- Every feature must really work: no placeholder buttons, fake data, or TODOs. Handle errors, loading and offline states.
- Games: use only Flutter core (CustomPaint, Ticker/AnimationController, gestures) with a smooth game loop, score, restart, and a saved high score.
- Code must compile cleanly: check imports and null safety. Keep it compact.''';

Never _fail(String who, http.Response r) {
  var m = '';
  try {
    final d = jsonDecode(utf8.decode(r.bodyBytes));
    m = d['error']?['message']?.toString() ?? '';
  } catch (_) {}
  final hint = [400, 401, 403].contains(r.statusCode) ? ' — تحقق من المفتاح والنموذج في الإعدادات' : '';
  throw AppError('خطأ من $who (${r.statusCode})$hint${m.isEmpty ? '' : '\n$m'}');
}

Future<String> askAI(Settings s, String system, String user) async {
  if (s.provider == 'claude') {
    final r = await _send(() => http.post(
          Uri.parse('https://api.anthropic.com/v1/messages'),
          headers: {
            'x-api-key': s.aiKey,
            'anthropic-version': '2023-06-01',
            'content-type': 'application/json',
          },
          body: jsonEncode({
            'model': s.effectiveModel,
            'max_tokens': 16000,
            'system': system,
            'messages': [
              {'role': 'user', 'content': user}
            ],
          }),
        ));
    if (r.statusCode != 200) _fail('Claude', r);
    final d = jsonDecode(utf8.decode(r.bodyBytes));
    final t = (d['content'] as List).map((b) => b['type'] == 'text' ? b['text'] : '').join();
    if (t.trim().isEmpty) throw AppError('رد فارغ من Claude. أعد المحاولة.');
    return t;
  }
  final r = await _send(() => http.post(
        Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/${s.effectiveModel}:generateContent'),
        headers: {'x-goog-api-key': s.aiKey, 'content-type': 'application/json'},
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
                {'text': user}
              ]
            }
          ],
          'generationConfig': {'maxOutputTokens': 60000, 'temperature': 0.4},
        }),
      ));
  if (r.statusCode != 200) _fail('Gemini', r);
  final d = jsonDecode(utf8.decode(r.bodyBytes));
  final parts = d['candidates']?[0]?['content']?['parts'] as List?;
  final t = parts == null ? '' : parts.map((p) => p['text'] ?? '').join();
  if (t.trim().isEmpty) throw AppError('رد فارغ من Gemini (ربما حُجب المحتوى). أعد المحاولة.');
  return t;
}

Map<String, String> parseFiles(String text) {
  final head = RegExp(r'^=== FILE: (.+?) ===\s*$', multiLine: true);
  final ms = head.allMatches(text).toList();
  final out = <String, String>{};
  for (var i = 0; i < ms.length; i++) {
    final end = i + 1 < ms.length ? ms[i + 1].start : text.length;
    var body = text.substring(ms[i].end, end);
    final e = body.lastIndexOf('=== END ===');
    if (e < 0) throw AppError('انقطع رد الذكاء الاصطناعي قبل اكتمال الملفات. أعد المحاولة.');
    body = body.substring(0, e).replaceAll('\r', '');
    final lines = body.split('\n');
    while (lines.isNotEmpty && lines.first.trim().isEmpty) {
      lines.removeAt(0);
    }
    if (lines.isNotEmpty && lines.first.trim().startsWith('```')) lines.removeAt(0);
    while (lines.isNotEmpty && lines.last.trim().isEmpty) {
      lines.removeLast();
    }
    if (lines.isNotEmpty && lines.last.trim() == '```') lines.removeLast();
    final path = ms[i].group(1)!.trim().replaceAll('\\', '/');
    if (path.contains('..') ||
        path.startsWith('/') ||
        path.startsWith('.github/') ||
        path.startsWith('android/') ||
        path.startsWith('ios/') ||
        path.startsWith('test/')) {
      continue;
    }
    out[path] = '${lines.join('\n')}\n';
  }
  return out;
}

// ───────────── GitHub ─────────────
const kBuildYml = r'''name: Build APK
on:
  push:
  workflow_dispatch:
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-java@v4
        with:
          distribution: temurin
          java-version: '17'
      - uses: subosito/flutter-action@v2
        with:
          channel: stable
          flutter-version: '3.27.4'
          cache: true
      - name: Generate Android platform
        run: |
          flutter create --platforms=android --org com.appforge.app .
          rm -rf test
      - name: Apply permissions
        run: |
          M=android/app/src/main/AndroidManifest.xml
          { echo android.permission.INTERNET; cat android_permissions.txt 2>/dev/null || true; } | tr -d '\r' | sort -u | while read -r p; do
            if [ -n "$p" ]; then
              sed -i "s|<application|<uses-permission android:name=\"$p\"/>\n    <application|" "$M"
            fi
          done
      - run: flutter pub get
      - run: flutter build apk --release
      - uses: actions/upload-artifact@v4
        with:
          name: app-release-apk
          path: build/app/outputs/flutter-apk/app-release.apk
''';

class GH {
  final String token;
  GH(this.token);

  Map<String, String> get _h => {
        'Authorization': 'Bearer $token',
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
        'Content-Type': 'application/json',
      };

  Future<dynamic> _req(String method, String path, [Object? body]) async {
    final uri = Uri.parse('https://api.github.com$path');
    final r = await _send(() {
      if (method == 'POST') return http.post(uri, headers: _h, body: jsonEncode(body));
      if (method == 'PATCH') return http.patch(uri, headers: _h, body: jsonEncode(body));
      return http.get(uri, headers: _h);
    });
    final txt = utf8.decode(r.bodyBytes);
    dynamic data;
    try {
      data = txt.isEmpty ? null : jsonDecode(txt);
    } catch (_) {
      data = null;
    }
    if (r.statusCode >= 400) {
      final msg = data is Map ? '${data['message']}' : txt;
      var hint = '';
      if (r.statusCode == 401) hint = ' — التوكن غير صالح أو منتهي';
      if (r.statusCode == 403 || r.statusCode == 404) hint = ' — تأكد أن التوكن يملك صلاحيتي repo و workflow';
      if (msg.contains('workflow')) hint = ' — فعّل صلاحية workflow للتوكن';
      throw AppError('GitHub ${r.statusCode}: $msg$hint', r.statusCode);
    }
    return data;
  }

  Future<String> login() async => (await _req('GET', '/user'))['login'] as String;

  Future<void> createRepo(String name, bool private) => _req('POST', '/user/repos', {
        'name': name,
        'private': private,
        'auto_init': true,
        'description': 'Generated by AppForge',
      });

  /// يرفع الملفات في commit واحد على main ويرجع sha الجديد.
  Future<String> push(String owner, String repo, Map<String, String> files, String msg) async {
    String? head;
    for (var i = 0; i < 6; i++) {
      try {
        final ref = await _req('GET', '/repos/$owner/$repo/git/ref/heads/main');
        head = ref['object']['sha'] as String;
        break;
      } on AppError {
        if (i == 5) rethrow;
        await Future.delayed(const Duration(seconds: 1));
      }
    }
    if (head == null) throw AppError('تعذّر قراءة الفرع main.');
    final commit = await _req('GET', '/repos/$owner/$repo/git/commits/$head');
    final tree = await _req('POST', '/repos/$owner/$repo/git/trees', {
      'base_tree': commit['tree']['sha'],
      'tree': [
        for (final e in files.entries) {'path': e.key, 'mode': '100644', 'type': 'blob', 'content': e.value}
      ],
    });
    final nc = await _req('POST', '/repos/$owner/$repo/git/commits', {
      'message': msg,
      'tree': tree['sha'],
      'parents': [head],
    });
    await _req('PATCH', '/repos/$owner/$repo/git/refs/heads/main', {'sha': nc['sha']});
    return nc['sha'] as String;
  }

  Future<Map<String, dynamic>?> latestRun(String owner, String repo, String sha, {int afterId = 0}) async {
    final d = await _req('GET', '/repos/$owner/$repo/actions/runs?per_page=10');
    for (final r in (d['workflow_runs'] as List)) {
      if (r['head_sha'] == sha && (r['id'] as int) > afterId) return Map<String, dynamic>.from(r as Map);
    }
    return null;
  }

  Future<void> dispatch(String owner, String repo) =>
      _req('POST', '/repos/$owner/$repo/actions/workflows/build.yml/dispatches', {'ref': 'main'});

  Future<String> failedLog(String owner, String repo, int runId) async {
    final d = await _req('GET', '/repos/$owner/$repo/actions/runs/$runId/jobs');
    final jobs = (d['jobs'] as List).where((j) => j['conclusion'] == 'failure').toList();
    if (jobs.isEmpty) throw AppError('لم أجد مهمة فاشلة في هذا التشغيل.');
    final req = http.Request(
        'GET', Uri.parse('https://api.github.com/repos/$owner/$repo/actions/jobs/${jobs.first['id']}/logs'))
      ..headers.addAll(_h)
      ..followRedirects = false;
    final s = await _send(() async => http.Response.fromStream(await req.send()));
    final loc = s.headers['location'];
    if (loc == null) throw AppError('تعذّر جلب سجل البناء (${s.statusCode}).');
    final r = await _send(() => http.get(Uri.parse(loc)));
    var t = utf8.decode(r.bodyBytes, allowMalformed: true);
    t = t.replaceAll(RegExp(r'^\d{4}-\d\d-\d\dT[\d:.]+Z ', multiLine: true), '');
    return t.length > 8000 ? t.substring(t.length - 8000) : t;
  }
}

// ───────────── العمليات الرئيسية ─────────────
Future<Project> createProject(Settings s, String idea, String kind, bool priv, void Function(String) stage) async {
  stage('جارٍ توليد الكود بالذكاء الاصطناعي… (قد يستغرق دقيقة)');
  final files = parseFiles(await askAI(s, kSystem, 'Project type: ${kind == 'game' ? 'GAME' : 'APP'}\nRequest:\n$idea'));
  final pub = files['pubspec.yaml'];
  if (pub == null || !files.containsKey('lib/main.dart')) {
    throw AppError('لم يُنتج الذكاء الاصطناعي مشروعًا مكتملًا. أعد المحاولة.');
  }
  final m = RegExp(r'^name:\s*([a-z][a-z0-9_]*)\s*$', multiLine: true).firstMatch(pub);
  if (m == null) throw AppError('اسم الحزمة في pubspec.yaml غير صالح. أعد المحاولة.');

  final gh = GH(s.ghToken);
  final owner = s.ghUser.isNotEmpty ? s.ghUser : await gh.login();
  stage('إنشاء مستودع GitHub…');
  final base = m.group(1)!.replaceAll('_', '-');
  var repo = base;
  for (var i = 0;; i++) {
    try {
      await gh.createRepo(repo, priv);
      break;
    } on AppError catch (e) {
      if (e.code == 422 && i < 4) {
        repo = '$base-${(DateTime.now().millisecondsSinceEpoch % 100000).toRadixString(36)}';
      } else {
        rethrow;
      }
    }
  }

  stage('رفع الملفات وتشغيل البناء…');
  files['.github/workflows/build.yml'] = kBuildYml;
  final sha = await gh.push(owner, repo, files, 'Initial commit by AppForge');
  final line = idea.trim().split('\n').first;
  final p = Project(
    id: DateTime.now().microsecondsSinceEpoch.toString(),
    title: line.length > 40 ? line.substring(0, 40) : line,
    kind: kind,
    owner: owner,
    repo: repo,
    sha: sha,
    date: DateTime.now().toString().substring(0, 10),
    isPrivate: priv,
    files: files,
  );
  await Repo.upsert(p);
  return p;
}

Future<void> applyChange(Settings s, Project p, String request) async {
  final cur = p.files.entries
      .where((e) => !e.key.startsWith('.github/'))
      .map((e) => '=== FILE: ${e.key} ===\n${e.value}=== END ===')
      .join('\n');
  final out = parseFiles(await askAI(
    s,
    kSystem,
    'Current project files:\n$cur\n\nRequest:\n$request\n\nReturn ONLY the files that changed or are new, each COMPLETE, in the required format.',
  ));
  if (out.isEmpty) throw AppError('لم يُرجع الذكاء الاصطناعي أي تعديل. أعد المحاولة.');
  final short = request.split('\n').first;
  p.sha = await GH(s.ghToken).push(p.owner, p.repo, out, 'AppForge: ${short.length > 60 ? short.substring(0, 60) : short}');
  p.files = {...p.files, ...out};
  await Repo.upsert(p);
}
