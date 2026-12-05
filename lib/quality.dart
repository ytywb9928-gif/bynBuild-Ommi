// طبقة الجودة: فحص ثابت للكود المولّد، مراجعة ذاتية، وإصلاح حتمي صامت. لا تعتمد على أي مكتبة خارجية.

class WebIssue {
  final String file;
  final String msg;
  const WebIssue(this.file, this.msg);
  String get key => '$file|$msg';
  @override
  String toString() => '[$file] $msg';
}

const String kArchRules = '''
ARCHITECTURE (mandatory, keeps the code clean and bug-free):
- app.js is organized in this order with short section comments: CONFIG/STATE -> STORAGE (load/save helpers, every access inside try/catch, JSON.parse guarded, defaults for every field) -> HELPERS (esc() for user text, \$ and \$\$ shortcuts that never return null silently) -> RENDER (one function per screen that rebuilds its DOM from state) -> ACTIONS (one function per user action: update state, save, re-render) -> EVENTS (wire everything once, prefer event delegation) -> INIT.
- Use ONLY ids and classes that exist in index.html (see the ELEMENT CONTRACT). Never call a function that is not defined. Every button in index.html has a handler and a visible effect.
- Handle empty, loading and error states with visible, friendly messages inside the screen. Escape user text before innerHTML.
- Each project gets its own visual identity from the plan (layout, shapes, typography, motion). Never print the user's request, the plan or any description text as a paragraph inside the app.
- Persistent data: keys prefixed "app:", versioned shapes, never wiped on startup.
''';

const String kReviewSystem = '''
You are a meticulous senior reviewer fixing a generated Android WebView app (index.html, style.css, app.js).
You receive a list of DEFECTS found by static analysis and the relevant files. Fix EVERY defect with the smallest safe edits.
- Missing id: add the element to the right screen in index.html, or change the JS to use an id that exists.
- Undefined function: define it completely in app.js (real behavior, no stub).
- Syntax or bracket problem: repair that exact spot.
- Blocking alert/confirm/prompt: replace with an in-page toast or modal element.
- Never rename or remove existing localStorage keys or stored data shapes. Never call localStorage.clear.
Reply ONLY with edit blocks (same format as below), then @@DONE.
''';

// ───────────────────────── فاحص الأقواس (JS) ─────────────────────────
/// يرجع وصف الخطأ أو null إذا كانت الأقواس والنصوص متوازنة.
String? jsBalanceError(String s) {
  final st = <String>[];
  final n = s.length;
  var i = 0;
  var prev = '';
  var line = 1;
  String? err;

  // يمسح قالب نصي من الموضع الحالي حتى ` أو ${
  void tpl() {
    while (i < n) {
      final d = s[i];
      if (d == '\\') {
        i += 2;
        continue;
      }
      if (d == '\n') line++;
      if (d == '`') {
        i++;
        prev = 'a';
        return;
      }
      if (d == r'$' && i + 1 < n && s[i + 1] == '{') {
        i += 2;
        st.add('T');
        prev = '{';
        return;
      }
      i++;
    }
    err = 'unterminated template string';
  }

  const regexPrev = '(,=:[!&|?{;+-*%<>~^';
  while (i < n && err == null) {
    final c = s[i];
    if (c == '\n') {
      line++;
      i++;
      continue;
    }
    if (c == ' ' || c == '\t' || c == '\r') {
      i++;
      continue;
    }
    if (c == '/' && i + 1 < n && s[i + 1] == '/') {
      while (i < n && s[i] != '\n') {
        i++;
      }
      continue;
    }
    if (c == '/' && i + 1 < n && s[i + 1] == '*') {
      final e = s.indexOf('*/', i + 2);
      if (e < 0) return 'unterminated comment';
      line += '\n'.allMatches(s.substring(i, e)).length;
      i = e + 2;
      continue;
    }
    if (c == "'" || c == '"') {
      i++;
      while (i < n && s[i] != c) {
        if (s[i] == '\\') i++;
        if (i < n && s[i] == '\n') return 'unterminated string near line $line';
        i++;
      }
      if (i >= n) return 'unterminated string near line $line';
      i++;
      prev = 'a';
      continue;
    }
    if (c == '`') {
      i++;
      tpl();
      continue;
    }
    if (c == '/' && (prev.isEmpty || regexPrev.contains(prev))) {
      var j = i + 1;
      var inClass = false;
      var ok = false;
      while (j < n && s[j] != '\n') {
        final ch = s[j];
        if (ch == '\\') {
          j += 2;
          continue;
        }
        if (ch == '[') inClass = true;
        if (ch == ']') inClass = false;
        if (ch == '/' && !inClass) {
          ok = true;
          break;
        }
        j++;
      }
      if (ok) {
        j++;
        while (j < n && RegExp(r'[a-z]').hasMatch(s[j])) {
          j++;
        }
        i = j;
        prev = 'a';
        continue;
      }
    }
    if (c == '(') {
      st.add(')');
    } else if (c == '[') {
      st.add(']');
    } else if (c == '{') {
      st.add('}');
    } else if (c == ')' || c == ']' || c == '}') {
      if (c == '}' && st.isNotEmpty && st.last == 'T') {
        st.removeLast();
        i++;
        tpl();
        continue;
      }
      if (st.isEmpty || st.last != c) return 'unexpected "$c" near line $line';
      st.removeLast();
    }
    prev = c;
    i++;
  }
  if (err != null) return err;
  if (st.isNotEmpty) return 'unclosed "${st.last == 'T' ? '\${' : st.last}" at end of file';
  return null;
}

String? cssBalanceError(String s) {
  final t = s.replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '').replaceAll(RegExp(r'"[^"\n]*"|' "'[^'\\n]*'"), '');
  var d = 0;
  for (final c in t.runes) {
    if (c == 0x7B) d++;
    if (c == 0x7D) {
      d--;
      if (d < 0) return 'unexpected "}"';
    }
  }
  return d == 0 ? null : 'unclosed "{"';
}

// ───────────────────────── استخراج المعلومات ─────────────────────────
Set<String> htmlIds(String html) => RegExp(r'''\bid\s*=\s*["']([^"']+)["']''').allMatches(html).map((m) => m.group(1)!).toSet();

/// عقد العناصر: tag#id لكل عنصر له معرّف، يُمرَّر لمراحل المنطق والتصميم.
String idContract(String html) {
  final out = <String>[];
  for (final m in RegExp(r'''<([a-zA-Z0-9]+)\b[^>]*?\bid\s*=\s*["']([^"']+)["']''').allMatches(html)) {
    out.add('${m.group(1)}#${m.group(2)}');
  }
  return out.take(400).join(', ');
}

Set<String> storageKeys(String js) => RegExp(r'''(?:getItem|setItem|removeItem)\(\s*['"]([^'"]+)['"]''').allMatches(js).map((m) => m.group(1)!).toSet();

/// مفاتيح التخزين التي كانت موجودة قبل التعديل واختفت بعده.
Set<String> lostStorageKeys(Map<String, String> before, Map<String, String> after) => storageKeys(before['app.js'] ?? '').difference(storageKeys(after['app.js'] ?? ''));

bool _definedFn(String js, String name) {
  final q = RegExp.escape(name);
  return RegExp('(?:function\\s+$q\\b|(?:const|let|var)\\s+$q\\b|window\\.$q\\s*=|[,{\\s]$q\\s*[:=]\\s*(?:async\\b|function|\\(|[\\w\$]+\\s*=>))').hasMatch(js);
}

bool _dynamicId(String js, String id) {
  final q = RegExp.escape(id);
  return RegExp('''id\\s*=\\s*\\\\?["']$q\\b|\\.id\\s*=\\s*["'`]$q\\b|setAttribute\\(\\s*["']id["']\\s*,\\s*["']$q\\b|id\\s*:\\s*["']$q\\b''').hasMatch(js);
}

Map<String, String> _base(Map<String, String> f) => {for (final e in f.entries) e.key.split('/').last: e.value};

// ───────────────────────── الفحص الثابت ─────────────────────────
List<WebIssue> lintWeb(Map<String, String> files, {String request = ''}) {
  final f = _base(files);
  final html = f['index.html'] ?? '';
  final js = f['app.js'] ?? '';
  final css = f['style.css'] ?? '';
  final out = <WebIssue>[];
  void add(String file, String m) => out.add(WebIssue(file, m));

  final lh = html.toLowerCase();
  if (!lh.contains('name="viewport"') && !lh.contains("name='viewport'")) add('index.html', 'missing viewport meta tag');
  if (!RegExp(r'''href\s*=\s*["']style\.css''').hasMatch(html)) add('index.html', 'style.css is not linked');
  if (!RegExp(r'''src\s*=\s*["']app\.js''').hasMatch(html)) add('index.html', 'app.js script tag is missing');
  if (RegExp(r'''<(?:script|link|img)\b[^>]*\b(?:src|href)\s*=\s*["']https?:''', caseSensitive: false).hasMatch(html)) add('index.html', 'external resource (CDN/font/image) that breaks offline use: inline or remove it');

  final ids = htmlIds(html);
  final seen = <String>{};
  final dup = <String>{};
  for (final m in RegExp(r'''\bid\s*=\s*["']([^"']+)["']''').allMatches(html)) {
    if (!seen.add(m.group(1)!)) dup.add(m.group(1)!);
  }
  if (dup.isNotEmpty) add('index.html', 'duplicate ids: ${dup.take(5).join(', ')}');

  final refs = <String>{
    ...RegExp(r'''getElementById\(\s*['"]([\w-]+)['"]\s*\)''').allMatches(js).map((m) => m.group(1)!),
    ...RegExp(r'''querySelector(?:All)?\(\s*['"]#([\w-]+)''').allMatches(js).map((m) => m.group(1)!),
  };
  final missing = refs.where((id) => !ids.contains(id) && !_dynamicId(js, id)).toList();
  if (missing.isNotEmpty) add('app.js', 'ids used in app.js but missing from index.html: ${missing.take(10).join(', ')}');

  const skip = {'return', 'if', 'event', 'this', 'void', 'alert', 'confirm', 'prompt', 'window', 'document', 'history', 'location'};
  final fnMissing = <String>{};
  for (final m in RegExp(r'''\bon(?:click|change|input|submit|keydown|keyup|touchstart|touchend|pointerdown|focus|blur)\s*=\s*["']\s*([A-Za-z_$][\w$]*)\s*\(''', caseSensitive: false).allMatches(html)) {
    final n = m.group(1)!;
    if (!skip.contains(n) && !_definedFn(js, n)) fnMissing.add(n);
  }
  if (fnMissing.isNotEmpty) add('app.js', 'functions called from index.html handlers but not defined: ${fnMissing.take(10).join(', ')}');

  final jb = jsBalanceError(js);
  if (jb != null) add('app.js', 'syntax: $jb');
  final cb = cssBalanceError(css);
  if (cb != null) add('style.css', 'syntax: $cb');

  if (RegExp(r'(?:^|[^.\w$])(?:alert|confirm|prompt)\s*\(').hasMatch(js)) add('app.js', 'uses blocking alert/confirm/prompt: replace with in-page toast or modal');
  if (js.contains('localStorage.clear')) add('app.js', 'calls localStorage.clear (destroys saved data)');

  final ph = RegExp(r'\bTODO\b|\bFIXME\b|lorem ipsum|rest of (?:the )?code|\.\.\.\s*(?:existing|rest)\b|باقي الكود', caseSensitive: false);
  for (final e in {'index.html': html, 'app.js': js, 'style.css': css}.entries) {
    if (ph.hasMatch(e.value)) add(e.key, 'placeholder or unfinished code');
    if (e.value.contains('```')) add(e.key, 'markdown fence left in file');
  }

  final r = request.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (r.length >= 40) {
    final snip = r.substring(0, 40);
    if (html.replaceAll(RegExp(r'\s+'), ' ').contains(snip) || js.replaceAll(RegExp(r'\s+'), ' ').contains(snip)) add('index.html', 'the raw user description is printed inside the app: remove it');
  }
  return out;
}

// ───────────────────────── إصلاح حتمي (بدون ذكاء اصطناعي) ─────────────────────────
/// تنظيف آمن لا يغيّر السلوك: علامات النهاية، السياج، .hidden، الوسوم الناقصة.
Map<String, String> tidyWeb(Map<String, String> files) {
  final out = Map<String, String>.from(files);
  String? key(String n) {
    for (final k in out.keys) {
      if (k.split('/').last == n) return k;
    }
    return null;
  }

  String clean(String s) => s.replaceAll('<!--END-->', '').replaceAll('/*END*/', '').replaceAll('@@DONE', '').replaceAll(RegExp(r'^```[a-zA-Z]*[ \t]*$\r?\n?', multiLine: true), '');

  for (final n in ['index.html', 'app.js', 'style.css']) {
    final k = key(n);
    if (k != null) out[k] = '${clean(out[k]!).trimRight()}\n';
  }
  final kc = key('style.css');
  if (kc != null && !RegExp(r'\.hidden\s*\{').hasMatch(out[kc]!)) out[kc] = '${out[kc]}\n.hidden{display:none!important}\n';
  final kh = key('index.html');
  if (kh != null) {
    var h = out[kh]!;
    if (!RegExp(r'''name\s*=\s*["']viewport''', caseSensitive: false).hasMatch(h)) {
      h = h.contains(RegExp(r'<head[^>]*>', caseSensitive: false))
          ? h.replaceFirstMapped(RegExp(r'<head[^>]*>', caseSensitive: false), (m) => '${m.group(0)}\n<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no,viewport-fit=cover">')
          : h;
    }
    if (!RegExp(r'''href\s*=\s*["']style\.css''').hasMatch(h)) {
      h = h.replaceFirstMapped(RegExp(r'</head>', caseSensitive: false), (m) => '<link rel="stylesheet" href="style.css">\n</head>');
    }
    if (!RegExp(r'''src\s*=\s*["']app\.js''').hasMatch(h)) {
      h = h.replaceFirstMapped(RegExp(r'</body>', caseSensitive: false), (m) => '<script src="app.js"></script>\n</body>');
    }
    out[kh] = h;
  }
  return out;
}

/// آخر حل: ينشئ العناصر المفقودة (مخفية) كي لا ينهار السكربت كله بسبب معرّف ناقص.
Map<String, String> stubMissing(Map<String, String> files) {
  final f = _base(files);
  final js = f['app.js'] ?? '';
  final html = f['index.html'] ?? '';
  final ids = htmlIds(html);
  final refs = <String>{
    ...RegExp(r'''getElementById\(\s*['"]([\w-]+)['"]\s*\)''').allMatches(js).map((m) => m.group(1)!),
    ...RegExp(r'''querySelector(?:All)?\(\s*['"]#([\w-]+)''').allMatches(js).map((m) => m.group(1)!),
  };
  final miss = refs.where((id) => !ids.contains(id) && !_dynamicId(js, id)).toList();
  if (miss.isEmpty) return files;
  final stubs = miss.map((id) => '<div id="$id" class="hidden"></div>').join('\n');
  final out = Map<String, String>.from(files);
  for (final k in out.keys.toList()) {
    if (k.split('/').last != 'index.html') continue;
    final h = out[k]!;
    final m = RegExp(r'<script[^>]*(?:backend|app)\.js', caseSensitive: false).firstMatch(h);
    if (m != null) {
      out[k] = '${h.substring(0, m.start)}$stubs\n${h.substring(m.start)}';
    } else {
      final b = h.toLowerCase().lastIndexOf('</body>');
      out[k] = b < 0 ? '$h\n$stubs\n' : '${h.substring(0, b)}$stubs\n${h.substring(b)}';
    }
  }
  return out;
}
