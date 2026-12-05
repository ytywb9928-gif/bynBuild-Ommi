// تحليل الوصف، تعليمات التوليد، وتطبيق تعديلات البحث/الاستبدال.

const String kPlanSystem = '''
You are a senior product architect and engineer. Think step by step before answering: (1) the core goal and who uses it, (2) every screen and what the user does there, (3) the data and state each screen needs, (4) interactions, edge cases and constraints, (5) a visual identity specific to this project. Then reply with ONE JSON object only (no markdown, no text around it):
{"name":"short app name in the user's language (max 24 chars)","kind":"app" or "game","type":"project type","goal":"one sentence: the main purpose","color":"#RRGGBB","orientation":"portrait" or "landscape" or "any",
"screens":[{"id":"latin-id","title":"title","features":["concrete working features"],"elements":["element-id: what it shows or does"]}],
"navigation":"tabs, drawer, stack or game flow","data":["stored entities with fields"],"storage":["localStorage keys prefixed app: and the shape saved"],"states":["empty, loading, error and edge cases to handle"],"interactions":["gestures and actions"],"constraints":["limits from the request"],"design":"distinct visual identity: layout, shapes, typography, motion",
"accounts":true or false,"monetization":"free" or "paid" or "subscription"}
Scale to the size of the description: a rich description gets 6-12 screens (or game modes/levels) with many features. Invent a layout and identity specific to this project, never a generic template. Use short latin ids in kebab-case for screens and elements, unique across the whole project.
accounts is true only if the project needs user accounts. monetization is "free" unless the user asks for paid, subscriptions or VIP.
''';

const String kSdkRules = '''
BUILT-IN SDK (sdk.js is already loaded, never write it and never build your own login or payment screens):
- window.AF.auth.user() -> {id,name,email,provider} or null; AF.auth.onChange(fn); AF.auth.signOut(); AF.login() opens the Google/Facebook/email screen.
- window.AF.pay.isVip(); AF.pay.require(fn) runs fn for VIP users and shows the paywall otherwise; AF.pay.show().
- The login gate and paid-app gate appear automatically. Lock premium features with AF.pay.require. Use user().id to separate per-user data.
- The SDK alone may use the network.
NEVER print the user's request or the plan as text inside the app.
''';

const String kPatchSystem = '''
You edit an existing HTML/CSS/JS app that real users already have installed. Reply ONLY with edit blocks, then @@DONE.
To change code:
@@FILE app.js
<<<<<<< SEARCH
exact existing lines, copied character for character, unique in the file
=======
replacement lines
>>>>>>> REPLACE
To add new code at the end of a file (a self-contained block):
@@APPEND style.css
new code
@@END
Files: index.html, style.css, app.js. Keep blocks small. Implement the request completely.
NEVER rename, remove or reset localStorage / IndexedDB keys or stored data shapes: old saved data and accounts must keep working (add defaults for new fields). Never call localStorage.clear on startup.
''';

final RegExp _block = RegExp(r'<<<<<<< SEARCH\r?\n([\s\S]*?)\r?\n?=======\r?\n([\s\S]*?)\r?\n?>>>>>>> REPLACE');
final RegExp _section = RegExp(r'^@@(FILE|APPEND) +(index\.html|style\.css|app\.js) *$', multiLine: true);

/// يطبّق التعديلات على نسخة من الملفات (المفاتيح أسماء الملفات). يرجع null إذا لم يمكن تطبيقها كلها.
Map<String, String>? applyPatch(Map<String, String> files, String patch) {
  final out = Map<String, String>.from(files);
  final heads = _section.allMatches(patch).toList();
  var applied = 0;
  for (var i = 0; i < heads.length; i++) {
    final name = heads[i].group(2)!;
    var src = out[name];
    if (src == null) return null;
    var body = patch.substring(heads[i].end, i + 1 < heads.length ? heads[i + 1].start : patch.length);
    if (heads[i].group(1) == 'APPEND') {
      body = body.split(RegExp(r'^@@(?:END|DONE)', multiLine: true)).first.trim();
      if (body.isEmpty) return null;
      final end = name == 'index.html' ? src.lastIndexOf('</body>') : -1;
      out[name] = end < 0 ? '${src.trimRight()}\n$body\n' : '${src.substring(0, end)}$body\n${src.substring(end)}';
      applied++;
      continue;
    }
    for (final m in _block.allMatches(body)) {
      final find = m.group(1)!;
      final at = src!.indexOf(find);
      if (find.trim().isEmpty || at < 0 || src.indexOf(find, at + 1) >= 0) return null;
      src = src.replaceRange(at, at + find.length, m.group(2)!);
      applied++;
    }
    out[name] = src!;
  }
  return applied == 0 ? null : out;
}

bool _has(String t, String re) => RegExp(re, caseSensitive: false).hasMatch(t);

/// هل يحتاج الوصف حسابات؟ null = لم يُذكر شيء.
bool? wantsLogin(String t) {
  if (_has(t, r'(احذف|أزل|ازل|بدون|إلغاء|الغاء) (شاشة )?(ال)?(تسجيل( ال?دخول)?|حسابات)|(remove|without|no) (login|sign[- ]?in|accounts)')) return false;
  if (_has(t, r'تسجيل ال?دخول|تسجيل دخول|إنشاء حساب|انشاء حساب|حسابات|حساب مستخدم|google|facebook|جوجل|غوغل|فيسبوك|log[- ]?in|sign[- ]?(in|up)|user accounts?|connexion')) return true;
  return null;
}

/// free | paid | subscription، أو null إذا لم يُذكر.
String? wantsPay(String t) {
  if (_has(t, r'اجعله مجاني|(تطبيق|لعبة) مجاني|بدون (دفع|اشتراك)|(make it|completely) free')) return 'free';
  if (_has(t, r'اشتراك|vip|بريميوم|ميزات مدفوعة|ميزات مقفلة|subscription|premium|in-app purchase')) return 'subscription';
  if (_has(t, r'تطبيق مدفوع|لعبة مدفوعة|paid (app|game)')) return 'paid';
  return null;
}
