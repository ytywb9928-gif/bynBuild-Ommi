import 'dart:convert';

import 'core.dart';
import 'social.dart';
import 'templates.dart';

// المولّد المدمج (بدون أي مفتاح أو ربط): يحوّل الفكرة إلى مشروع ويب منظّم بمعمارية نظيفة
// (Store · I18n · UI · Modules · Router للتطبيقات، وShell · Input · Audio · Games للألعاب).
// الملفات النهائية: index.html + style.css + app.js داخل مجلد www.

bool _m(String t, String re) => RegExp(re, caseSensitive: false).hasMatch(t);

String _esc(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');

const List<String> _palette = ['#7c5cff', '#2563eb', '#0891b2', '#16a34a', '#ca8a04', '#ea580c', '#dc2626', '#db2777'];

const List<(String, String)> _named = [
  (r'أخضر|اخضر|green', '#16a34a'),
  (r'أحمر|احمر|red', '#dc2626'),
  (r'أزرق|ازرق|blue', '#2563eb'),
  (r'برتقالي|orange', '#ea580c'),
  (r'وردي|pink', '#db2777'),
  (r'أصفر|اصفر|yellow', '#ca8a04'),
  (r'بنفسجي|purple|violet', '#7c5cff'),
  (r'تركوازي|سماوي|cyan|teal', '#0891b2'),
];

/// يصنّف الفكرة: game | store | social | app
String detectKind(String text) {
  final t = text.toLowerCase();
  if (_m(t, r'لعبة|لعبه|ألعاب|العاب|\bgame\b|arcade|juego|\bjeu\b')) return 'game';
  if (_m(t, r'متجر|للبيع|منتجات|e-?commerce|online store|marketplace|boutique|tienda')) return 'store';
  if (_m(t, r'تيك ?توك|tik ?tok|انستا|إنستا|instagram|اجتماعي|ريلز|reels|منشورات|مقاطع قصيرة|فيديو قصير|مشاركة (ال)?(صور|فيديو)|social (network|media|app)|short video|photo sharing|réseau social|red social')) return 'social';
  return 'app';
}

Map<String, String> offlineFiles(Project p, String text) {
  final t = text.toLowerCase();
  if (p.kind == 'app') p.kind = detectKind(text);
  final game = p.kind == 'game';
  final lang = RegExp(r'[\u0600-\u06FF]').hasMatch(text) ? 'ar' : 'en';

  var color = p.color;
  var named = false;
  final hex = RegExp(r'#[0-9a-f]{6}').firstMatch(t)?.group(0);
  if (!p.custom && hex != null) {
    color = hex;
    named = true;
  }
  // الأحدث يغلب: آخر تعديل يذكر لونًا هو المعتمد.
  for (final h in [...p.history.reversed, t]) {
    if (p.custom || named) break;
    for (final n in _named) {
      if (_m(h.toLowerCase(), n.$1)) {
        color = n.$2;
        named = true;
        break;
      }
    }
  }
  var theme = 'auto';
  for (final h in p.history.reversed) {
    if (_m(h, r'ليلي|داكن|مظلم|dark')) {
      theme = 'dark';
      break;
    }
    if (_m(h, r'نهاري|فاتح|light')) {
      theme = 'light';
      break;
    }
  }
  if (!p.custom && !named && color.toLowerCase() == '#7c5cff') color = _palette[p.id.codeUnits.fold<int>(0, (a, b) => a + b) % _palette.length];
  p.color = color;

  // لا يُعرض وصف المستخدم الخام داخل التطبيق.
  final name = p.name.trim().isEmpty ? 'AppForge' : p.name.trim();

  Map<String, dynamic> cfg;
  final social = p.kind == 'social' || p.kind == 'store';
  if (social) {
    var video = false;
    for (final h in [text, ...p.history].reversed) {
      final x = h.toLowerCase();
      if (_m(x, r'تيك ?توك|tik ?tok|ريلز|reels|فيديو|مقاطع|video')) {
        video = true;
        break;
      }
      if (_m(x, r'انستا|إنستا|instagram|صور|photo')) break;
    }
    p.orientation = 'portrait';
    cfg = {'id': p.id, 'name': name, 'idea': '', 'lang': lang, 'color': color, 'mode': p.kind == 'store' ? 'store' : (video ? 'video' : 'photo'), 'video': p.kind == 'social' && video};
  } else if (game) {
    final land = _m(t, r'أفقي|افقي|landscape');
    final type = _m(t, r'كرة|طوب|بريك|breakout|brick|ball|paddle|مضرب')
        ? 'breakout'
        : (_m(t, r'فضاء|نجوم|تصوي|رصاص|طائر|shoot|space|invader|ship|مقاتل') ? 'shooter' : 'runner');
    p.orientation = land ? 'landscape' : 'portrait';
    cfg = {'id': p.id, 'name': name, 'idea': '', 'lang': lang, 'color': color, 'game': type, 'land': land};
  } else {
    final tools = <String>[];
    if (_m(t, r'عداد|عدّاد|تسبيح|أذكار|اذكار|سبحة|counter|tasbih|dhikr|tally')) tools.add('counter');
    if (_m(t, r'حاسبة|calculator')) tools.add('calc');
    if (_m(t, r'مؤقت|مؤقّت|ساعة إيقاف|ساعة ايقاف|بومودورو|timer|stopwatch|pomodoro|countdown')) tools.add('timer');
    if (_m(t, r'محول|محوّل|تحويل|وحدات|converter|convert|units')) tools.add('conv');
    final task = _m(t, r'مهام|مهمة|todo|to-do|task|عادات|habit|checklist|قائمة');
    final money = _m(t, r'مصروف|مصاريف|ميزانية|دخل|نفقات|expense|budget|finance|مالي|ديون|فاتورة|تسوق|shopping|price|سعر');
    final itemWords = task || money || _m(t, r'ملاحظات|ملاحظة|مذكرات|يوميات|أشعار|اشعار|شعر|اقتباس|وصفات|وصفة|قصص|مفضل|notes|list|diary|journal|poem|quote|recipe|collection|library|مكتبة');
    final mods = <String>[if (tools.isEmpty || itemWords) 'items', ...tools].take(3).toList();
    cfg = {
      'id': p.id,
      'name': name,
      'idea': '',
      'lang': lang,
      'color': color,
      'modules': ['home', ...mods, 'settings'],
      'task': task,
      'money': money,
      'theme': theme,
    };
  }

  String sub(String s) => s
      .replaceAll('__CFG__', jsonEncode(cfg))
      .replaceAll('__COLOR__', color)
      .replaceAll('__LANG__', lang)
      .replaceAll('__DIR__', lang == 'ar' ? 'rtl' : 'ltr')
      .replaceAll('__NAME__', _esc(name));
  return {
    '$kWww/index.html': sub(social ? kSocialHtml : (game ? _gameHtml : _appHtml)),
    '$kWww/style.css': sub(social ? kSocialCss : (game ? _gameCss : _appCss)),
    '$kWww/app.js': sub(social ? kSocialJs : (game ? _gameJs : _appJs)),
  };
}

const String _appHtml = r'''
<!DOCTYPE html>
<html lang="__LANG__" dir="__DIR__">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no,viewport-fit=cover">
<meta name="theme-color" content="__COLOR__">
<title>__NAME__</title>
<link rel="stylesheet" href="style.css">
</head>
<body>
<div id="app">
<header id="top"><h1 id="title"></h1></header>
<main id="view"></main>
<nav id="tabs"></nav>
</div>
<div id="toast" class="hidden"></div>
<div id="sheet" class="hidden"></div>
<script src="backend.js"></script>
<script src="app.js"></script>
</body>
</html>
''';

const String _appCss = r'''
:root{--bg:#f4f5fb;--card:#fff;--text:#15183a;--muted:#6b7194;--line:#dfe2f1;--accent:__COLOR__;--danger:#dc2626;--ok:#16a34a;color-scheme:light}
[data-theme="dark"]{--bg:#0b0e26;--card:#141838;--text:#eceefb;--muted:#9aa1c9;--line:#2a3063;color-scheme:dark}
*{box-sizing:border-box;-webkit-tap-highlight-color:transparent}
html,body{margin:0;height:100%;background:var(--bg);color:var(--text);font-family:system-ui,-apple-system,"Segoe UI",Roboto,"Noto Sans Arabic",sans-serif;font-size:16px}
#app{display:flex;flex-direction:column;height:100%;max-width:640px;margin:0 auto}
#top{padding:calc(env(safe-area-inset-top) + 14px) 18px 12px;background:var(--accent);color:#fff}
#top h1{margin:0;font-size:20px;font-weight:800;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
#view{flex:1;overflow-y:auto;padding:14px 14px 96px;position:relative}
#tabs{display:flex;background:var(--card);border-top:1px solid var(--line);padding:6px 4px calc(env(safe-area-inset-bottom) + 6px)}
#tabs button{flex:1;display:flex;flex-direction:column;align-items:center;gap:2px;background:none;border:0;color:var(--muted);font:inherit;font-size:11px;padding:6px 2px;border-radius:12px;min-width:0}
#tabs button i{font-style:normal;font-size:20px}
#tabs button span{white-space:nowrap;overflow:hidden;text-overflow:ellipsis;max-width:100%}
#tabs button.on{color:var(--accent);font-weight:700;background:color-mix(in srgb,var(--accent) 12%,transparent)}
.card{background:var(--card);border:1px solid var(--line);border-radius:18px;padding:14px;margin-bottom:12px}
.card h2,.card h3{margin:0 0 8px}.card h3{font-size:15px}
.hero h2{font-size:22px}
.muted{color:var(--muted)}.center{text-align:center}.hidden{display:none!important}
.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(96px,1fr));gap:10px;margin-bottom:12px}
.stat{background:var(--card);border:1px solid var(--line);border-radius:16px;padding:12px;text-align:center}
.stat b{display:block;font-size:22px;color:var(--accent)}.stat span{font-size:12px;color:var(--muted)}
input,textarea,select{width:100%;background:var(--bg);color:var(--text);border:1px solid var(--line);border-radius:12px;padding:12px;font:inherit;margin:4px 0}
input:focus,textarea:focus,select:focus{outline:2px solid var(--accent);outline-offset:-1px}
input[type=checkbox]{width:22px;height:22px;margin:0;accent-color:var(--accent)}
label{font-size:12px;color:var(--muted)}
.row{display:flex;gap:8px;align-items:center}.row.end{justify-content:flex-end;flex-wrap:wrap;margin-top:8px}.grow{flex:1;min-width:0}
.form{display:flex;flex-direction:column;gap:6px}
.btn{background:var(--accent);color:#fff;border:0;border-radius:12px;padding:12px 18px;font:inherit;font-weight:700}
.btn.ghost{background:transparent;color:var(--accent);border:1px solid var(--accent)}
.btn.danger{background:var(--danger)}
.btn:active,.chip:active,.key:active{transform:scale(.97)}
.chips{display:flex;flex-wrap:wrap;gap:8px;margin:8px 0}.chips.center{justify-content:center}
.chip{background:var(--card);color:var(--text);border:1px solid var(--line);border-radius:999px;padding:8px 14px;font:inherit;font-size:14px}
.chip.on{background:var(--accent);color:#fff;border-color:var(--accent)}
.seg{display:flex;gap:8px;flex-wrap:wrap;margin-bottom:12px}
.item{display:flex;gap:10px;align-items:flex-start}
.ttl{font-size:16px;word-break:break-word}.strike{text-decoration:line-through;opacity:.6}
.note{margin:4px 0;font-size:14px;white-space:pre-wrap;word-break:break-word}
.meta{display:flex;gap:6px;flex-wrap:wrap;margin-top:4px}
.tag{font-size:12px;background:color-mix(in srgb,var(--accent) 14%,transparent);color:var(--accent);border-radius:8px;padding:2px 8px}
.tag.pos{color:var(--ok);background:color-mix(in srgb,var(--ok) 14%,transparent)}.tag.neg{color:var(--danger);background:color-mix(in srgb,var(--danger) 14%,transparent)}
.acts{display:flex;flex-direction:column;gap:2px}
.ico{background:none;border:0;font-size:18px;color:var(--text);padding:4px 6px}
.empty{text-align:center;color:var(--muted);padding:40px 10px}
.fab{position:fixed;inset-inline-end:20px;bottom:calc(env(safe-area-inset-bottom) + 84px);width:58px;height:58px;border-radius:50%;border:0;background:var(--accent);color:#fff;font-size:30px;box-shadow:0 6px 18px rgba(0,0,0,.3)}
#sheet{position:fixed;inset:0;z-index:20;display:flex;align-items:flex-end;justify-content:center}
#sheet .bg{position:absolute;inset:0;background:rgba(0,0,0,.5)}
#sheet .box{position:relative;width:100%;max-width:640px;max-height:90%;overflow:auto;background:var(--card);border-radius:22px 22px 0 0;padding:18px 16px calc(env(safe-area-inset-bottom) + 16px)}
#toast{position:fixed;inset-inline:0;bottom:calc(env(safe-area-inset-bottom) + 90px);margin:auto;width:max-content;max-width:86%;background:#222;color:#fff;border-radius:999px;padding:10px 18px;z-index:30;font-size:14px}
.ring{display:flex;align-items:center;justify-content:center;width:210px;height:210px;border-radius:50%;border:0;margin:10px auto;font:inherit;position:relative;color:var(--text)}
.ring::before{content:"";position:absolute;inset:14px;border-radius:50%;background:var(--card)}
.ring span{position:relative;font-size:56px;font-weight:800}
.big{font-size:44px;font-weight:800;font-variant-numeric:tabular-nums;margin:8px 0}
.laps{padding-inline-start:28px;text-align:start;max-height:140px;overflow:auto;color:var(--muted)}
.cexp{font-size:28px;min-height:40px;text-align:end;direction:ltr;word-break:break-all}.cres{font-size:18px;color:var(--muted);text-align:end;min-height:26px;direction:ltr}
.keys{display:grid;grid-template-columns:repeat(4,1fr);gap:10px;direction:ltr}
.key{background:var(--card);color:var(--text);border:1px solid var(--line);border-radius:16px;padding:18px 0;font:inherit;font-size:22px}
.key.op{color:var(--accent);font-weight:800}.key.eq{background:var(--accent);color:#fff}
.swatches{display:flex;gap:10px;flex-wrap:wrap;margin-bottom:12px}
.sw{width:36px;height:36px;border-radius:50%;border:3px solid transparent}.sw.on{border-color:var(--text)}
.off{position:fixed;inset-inline-start:-9999px;top:0}
''';

const String _appJs = r'''
"use strict";
/* ═════════ AppForge Pro — معمارية نظيفة: Store · I18n · UI · Modules · Router ═════════ */
(function () {
  var CFG = __CFG__;

  /* ───────── I18n ───────── */
  var T = {
    ar: {
      home: "الرئيسية", items: "العناصر", counter: "العدّاد", calc: "الحاسبة", timer: "المؤقّت", conv: "المحوّل", settings: "الإعدادات",
      add: "إضافة", edit: "تعديل", del: "حذف", save: "حفظ", cancel: "إلغاء", search: "بحث…", all: "الكل", fav: "المفضلة",
      done: "المنجز", pending: "المتبقي", ttl: "العنوان", note: "ملاحظات", cat: "التصنيف", amount: "المبلغ", income: "دخل", expense: "مصروف",
      empty: "لا توجد عناصر بعد. اضغط + للإضافة.", noRes: "لا توجد نتائج.", count: "العدد", balance: "الرصيد",
      about: "عن التطبيق", sections: "أقسام التطبيق", quick: "إضافة سريعة", theme: "المظهر", auto: "تلقائي", light: "نهاري", dark: "ليلي",
      lang: "اللغة", color: "اللون الأساسي", data: "إدارة البيانات", exp: "نسخ البيانات", imp: "استيراد", clear: "مسح كل البيانات",
      sure: "اضغط مرة أخرى للتأكيد", copied: "تم النسخ", imported: "تم الاستيراد", bad: "بيانات غير صالحة", cleared: "تم المسح",
      paste: "الصق البيانات هنا", deleted: "تم الحذف", saved: "تم الحفظ", needTtl: "اكتب العنوان أولًا", needAmt: "اكتب مبلغًا صحيحًا",
      target: "الهدف", reset: "تصفير", today: "اليوم", total: "المجموع", start: "ابدأ", stop: "إيقاف", lap: "لفّة", min: "دقائق",
      sw: "ساعة إيقاف", cd: "مؤقّت تنازلي", timeUp: "انتهى الوقت!", from: "من", to: "إلى", val: "القيمة", goal: "اكتمل الهدف 🎉",
      length: "الطول", weight: "الوزن", temp: "الحرارة", dataU: "البيانات", volume: "الحجم", speed: "السرعة", err: "خطأ", ver: "الإصدار",
      yourIdea: "فكرة التطبيق", favs: "المفضلة", ok: "حسنًا", offline: "يعمل بدون إنترنت"
    },
    en: {
      home: "Home", items: "Items", counter: "Counter", calc: "Calculator", timer: "Timer", conv: "Converter", settings: "Settings",
      add: "Add", edit: "Edit", del: "Delete", save: "Save", cancel: "Cancel", search: "Search…", all: "All", fav: "Favorites",
      done: "Done", pending: "Pending", ttl: "Title", note: "Notes", cat: "Category", amount: "Amount", income: "Income", expense: "Expense",
      empty: "Nothing here yet. Tap + to add.", noRes: "No results.", count: "Count", balance: "Balance",
      about: "About", sections: "App sections", quick: "Quick add", theme: "Theme", auto: "Auto", light: "Light", dark: "Dark",
      lang: "Language", color: "Accent color", data: "Data management", exp: "Copy data", imp: "Import", clear: "Erase all data",
      sure: "Tap again to confirm", copied: "Copied", imported: "Imported", bad: "Invalid data", cleared: "Erased",
      paste: "Paste data here", deleted: "Deleted", saved: "Saved", needTtl: "Enter a title first", needAmt: "Enter a valid amount",
      target: "Target", reset: "Reset", today: "Today", total: "Total", start: "Start", stop: "Stop", lap: "Lap", min: "minutes",
      sw: "Stopwatch", cd: "Countdown", timeUp: "Time is up!", from: "From", to: "To", val: "Value", goal: "Goal reached 🎉",
      length: "Length", weight: "Weight", temp: "Temperature", dataU: "Data", volume: "Volume", speed: "Speed", err: "Error", ver: "Version",
      yourIdea: "App idea", favs: "Favorites", ok: "OK", offline: "Works offline"
    }
  };

  /* ───────── Store ───────── */
  var Store = {
    key: "af:" + CFG.id,
    d: null,
    load: function () {
      var raw = null;
      try { raw = JSON.parse(localStorage.getItem(this.key) || "null"); } catch (e) { raw = null; }
      this.d = (raw && typeof raw === "object") ? raw : {};
      this.normalize();
    },
    normalize: function () {
      var d = this.d;
      d.items = Array.isArray(d.items) ? d.items : [];
      d.counter = Object.assign({ value: 0, target: 33, total: 0, days: {} }, d.counter || {});
      d.prefs = Object.assign({ theme: "auto", lang: CFG.lang, color: CFG.color }, d.prefs || {});
      // تطبيق لون/مظهر التحديث الجديد دون لمس بيانات المستخدم.
      if (d.cfgColor !== CFG.color) { d.prefs.color = CFG.color; d.cfgColor = CFG.color; }
      if ((d.cfgTheme || "auto") !== CFG.theme) { d.prefs.theme = CFG.theme; d.cfgTheme = CFG.theme; }
      if (!T[d.prefs.lang]) d.prefs.lang = "ar";
    },
    save: function () { try { localStorage.setItem(this.key, JSON.stringify(this.d)); } catch (e) {} }
  };
  Store.load();
  function t(k) { return (T[Store.d.prefs.lang] || T.ar)[k] || k; }

  /* ───────── UI helpers ───────── */
  function h(tag, a, kids) {
    var e = document.createElement(tag);
    if (a) for (var k in a) {
      var v = a[k];
      if (v === false || v == null) continue;
      if (k === "class") e.className = v;
      else if (k === "text") e.textContent = v;
      else if (k.slice(0, 2) === "on") e.addEventListener(k.slice(2), v);
      else e.setAttribute(k, v);
    }
    (kids || []).forEach(function (c) {
      if (c == null || c === false) return;
      e.appendChild(typeof c === "string" ? document.createTextNode(c) : c);
    });
    return e;
  }
  function $(s) { return document.querySelector(s); }
  function buzz(ms) { try { if (window.Android && Android.vibrate) Android.vibrate(ms); } catch (e) {} }
  var ac = null;
  function beep(f, d) {
    try {
      ac = ac || new (window.AudioContext || window.webkitAudioContext)();
      if (ac.state === "suspended") ac.resume();
      var o = ac.createOscillator(), g = ac.createGain();
      o.frequency.value = f; o.type = "sine"; g.gain.value = 0.08;
      o.connect(g); g.connect(ac.destination); o.start();
      g.gain.exponentialRampToValueAtTime(0.0001, ac.currentTime + d); o.stop(ac.currentTime + d);
    } catch (e) {}
  }
  var toastTimer = null;
  function toast(m) {
    var el = $("#toast"); el.textContent = m; el.classList.remove("hidden");
    clearTimeout(toastTimer); toastTimer = setTimeout(function () { el.classList.add("hidden"); }, 1900);
  }
  function closeSheet() { var s = $("#sheet"); s.classList.add("hidden"); s.textContent = ""; }
  function openSheet(title, body) {
    var s = $("#sheet"); s.textContent = "";
    var box = h("div", { class: "box" }, [h("h3", { text: title }), body]);
    s.appendChild(h("div", { class: "bg", onclick: closeSheet }));
    s.appendChild(box); s.classList.remove("hidden");
  }
  function today() { var d = new Date(); return d.getFullYear() + "-" + ("0" + (d.getMonth() + 1)).slice(-2) + "-" + ("0" + d.getDate()).slice(-2); }
  function fmt(n, d) { return n.toLocaleString(Store.d.prefs.lang === "ar" ? "ar-EG" : "en-US", { maximumFractionDigits: d == null ? 2 : d }); }
  function uid() { return Date.now().toString(36) + Math.random().toString(36).slice(2, 6); }

  function applyPrefs() {
    var p = Store.d.prefs, dark = p.theme === "dark" || (p.theme === "auto" && window.matchMedia && matchMedia("(prefers-color-scheme: dark)").matches);
    var r = document.documentElement;
    r.setAttribute("data-theme", dark ? "dark" : "light");
    r.style.setProperty("--accent", p.color);
    r.lang = p.lang; r.dir = p.lang === "ar" ? "rtl" : "ltr";
    var m = document.querySelector('meta[name="theme-color"]'); if (m) m.setAttribute("content", p.color);
  }

  /* ───────── Modules ───────── */
  var M = {};

  function stats() {
    var it = Store.d.items, s = { n: it.length, fav: 0, done: 0, inc: 0, out: 0 };
    it.forEach(function (x) { if (x.fav) s.fav++; if (x.done) s.done++; if (x.amt) { if (x.kind === "in") s.inc += x.amt; else s.out += x.amt; } });
    return s;
  }
  function card(label, value) { return h("div", { class: "stat" }, [h("b", { text: String(value) }), h("span", { text: label })]); }

  M.home = function (root) {
    var s = stats();
    root.appendChild(h("section", { class: "card hero" }, [
      h("h2", { text: CFG.name }),
      CFG.idea ? h("p", { class: "muted", text: CFG.idea }) : null,
      h("small", { class: "muted", text: "✓ " + t("offline") })
    ]));
    if (CFG.modules.indexOf("items") >= 0) {
      var grid = h("div", { class: "grid" }, [card(t("count"), s.n), card(t("favs"), s.fav)]);
      if (CFG.task) grid.appendChild(card(t("done"), s.done));
      if (CFG.money) grid.appendChild(card(t("balance"), fmt(s.inc - s.out)));
      root.appendChild(grid);
      var inp = h("input", { placeholder: t("ttl"), maxlength: "120" });
      var add = function () {
        var v = inp.value.trim(); if (!v) { toast(t("needTtl")); return; }
        Store.d.items.unshift({ id: uid(), title: v, note: "", cat: "", fav: false, done: false, amt: 0, kind: "out", ts: Date.now() });
        Store.save(); toast(t("saved")); go("home");
      };
      inp.addEventListener("keydown", function (e) { if (e.key === "Enter") add(); });
      root.appendChild(h("section", { class: "card" }, [h("h3", { text: t("quick") }), h("div", { class: "row" }, [inp, h("button", { class: "btn", text: "+", onclick: add })])]));
    }
    var nav = h("div", { class: "chips" });
    CFG.modules.forEach(function (id) { if (id !== "home") nav.appendChild(h("button", { class: "chip", text: ICON[id] + " " + t(NAME[id]), onclick: function () { go(id); } })); });
    root.appendChild(h("section", { class: "card" }, [h("h3", { text: t("sections") }), nav]));
  };

  var itemsUi = { q: "", f: "all" };
  function itemForm(it) {
    var isNew = !it, x = it || { title: "", note: "", cat: "", amt: 0, kind: "out" };
    var ti = h("input", { placeholder: t("ttl"), maxlength: "120", value: x.title });
    var no = h("textarea", { placeholder: t("note"), rows: "3" }); no.value = x.note || "";
    var ca = h("input", { placeholder: t("cat"), maxlength: "40", value: x.cat || "" });
    var kids = [ti, no, ca], am = null, kd = null;
    if (CFG.money) {
      am = h("input", { type: "number", inputmode: "decimal", step: "any", min: "0", placeholder: t("amount"), value: x.amt ? String(x.amt) : "" });
      kd = h("select", null, [h("option", { value: "out", text: t("expense") }), h("option", { value: "in", text: t("income") })]);
      kd.value = x.kind || "out"; kids.push(h("div", { class: "row" }, [am, kd]));
    }
    kids.push(h("div", { class: "row end" }, [
      h("button", { class: "btn ghost", text: t("cancel"), onclick: closeSheet }),
      h("button", { class: "btn", text: t("save"), onclick: function () {
        var title = ti.value.trim(); if (!title) { toast(t("needTtl")); return; }
        var amt = 0;
        if (am) { amt = parseFloat(am.value || "0"); if (!isFinite(amt) || amt < 0) { toast(t("needAmt")); return; } }
        var o = { title: title, note: no.value.trim(), cat: ca.value.trim(), amt: amt, kind: kd ? kd.value : "out" };
        if (isNew) Store.d.items.unshift(Object.assign({ id: uid(), fav: false, done: false, ts: Date.now() }, o));
        else Object.assign(it, o);
        Store.save(); closeSheet(); toast(t("saved")); go("items");
      } })
    ]));
    openSheet(isNew ? t("add") : t("edit"), h("div", { class: "form" }, kids));
  }
  function confirmDel(it) {
    openSheet(t("del") + "؟", h("div", { class: "form" }, [h("p", { text: it.title }), h("div", { class: "row end" }, [
      h("button", { class: "btn ghost", text: t("cancel"), onclick: closeSheet }),
      h("button", { class: "btn danger", text: t("del"), onclick: function () {
        Store.d.items = Store.d.items.filter(function (z) { return z !== it; }); Store.save(); closeSheet(); toast(t("deleted")); go("items");
      } })
    ])]));
  }
  M.items = function (root) {
    var q = h("input", { type: "search", placeholder: t("search"), value: itemsUi.q });
    var chips = h("div", { class: "chips" });
    var box = h("div", { class: "list" });
    var cats = [];
    Store.d.items.forEach(function (x) { if (x.cat && cats.indexOf(x.cat) < 0) cats.push(x.cat); });
    var filters = [["all", t("all")], ["fav", "★ " + t("fav")]];
    if (CFG.task) { filters.push(["pending", t("pending")]); filters.push(["done", t("done")]); }
    cats.slice(0, 12).forEach(function (c) { filters.push(["c:" + c, "#" + c]); });
    function draw() {
      var list = Store.d.items.filter(function (x) {
        var f = itemsUi.f;
        if (f === "fav" && !x.fav) return false;
        if (f === "done" && !x.done) return false;
        if (f === "pending" && x.done) return false;
        if (f.indexOf("c:") === 0 && x.cat !== f.slice(2)) return false;
        var s = itemsUi.q.toLowerCase();
        return !s || (x.title + " " + x.note + " " + x.cat).toLowerCase().indexOf(s) >= 0;
      });
      box.textContent = "";
      if (!list.length) { box.appendChild(h("p", { class: "empty", text: Store.d.items.length ? t("noRes") : t("empty") })); return; }
      list.forEach(function (x) {
        var head = [];
        if (CFG.task) head.push(h("input", { type: "checkbox", class: "ck", checked: x.done ? "checked" : false, onchange: function (e) { x.done = e.target.checked; Store.save(); draw(); } }));
        var body = [h("b", { class: x.done ? "ttl strike" : "ttl", text: x.title })];
        if (x.note) body.push(h("p", { class: "muted note", text: x.note }));
        var meta = [];
        if (x.cat) meta.push(h("span", { class: "tag", text: "#" + x.cat }));
        if (CFG.money && x.amt) meta.push(h("span", { class: "tag " + (x.kind === "in" ? "pos" : "neg"), text: (x.kind === "in" ? "+" : "−") + fmt(x.amt) }));
        if (meta.length) body.push(h("div", { class: "meta" }, meta));
        head.push(h("div", { class: "grow" }, body));
        head.push(h("div", { class: "acts" }, [
          h("button", { class: "ico", "aria-label": t("fav"), text: x.fav ? "★" : "☆", onclick: function () { x.fav = !x.fav; Store.save(); draw(); } }),
          h("button", { class: "ico", "aria-label": t("edit"), text: "✎", onclick: function () { itemForm(x); } }),
          h("button", { class: "ico", "aria-label": t("del"), text: "🗑", onclick: function () { confirmDel(x); } })
        ]));
        box.appendChild(h("article", { class: "card item" }, head));
      });
    }
    function drawChips() {
      chips.textContent = "";
      filters.forEach(function (f) { chips.appendChild(h("button", { class: "chip" + (itemsUi.f === f[0] ? " on" : ""), text: f[1], onclick: function () { itemsUi.f = f[0]; drawChips(); draw(); } })); });
    }
    q.addEventListener("input", function () { itemsUi.q = q.value; draw(); });
    root.appendChild(q); root.appendChild(chips); root.appendChild(box);
    root.appendChild(h("button", { class: "fab", text: "+", "aria-label": t("add"), onclick: function () { itemForm(null); } }));
    if (CFG.money) {
      var s = stats();
      root.insertBefore(h("div", { class: "grid" }, [card(t("income"), fmt(s.inc)), card(t("expense"), fmt(s.out)), card(t("balance"), fmt(s.inc - s.out))]), q);
    }
    drawChips(); draw();
  };

  M.counter = function (root) {
    var c = Store.d.counter;
    var ring = h("button", { class: "ring", "aria-label": "+1" });
    var info = h("p", { class: "muted center" });
    function paint() {
      var pct = Math.min(100, (c.value % c.target || (c.value ? c.target : 0)) / c.target * 100);
      ring.style.background = "conic-gradient(var(--accent) " + pct + "%, var(--line) 0)";
      ring.textContent = ""; ring.appendChild(h("span", { text: String(c.value) }));
      var td = (c.days || {})[today()] || 0;
      info.textContent = t("target") + ": " + c.target + " · " + t("today") + ": " + td + " · " + t("total") + ": " + c.total;
    }
    ring.addEventListener("click", function () {
      c.value++; c.total++; c.days = c.days || {}; c.days[today()] = (c.days[today()] || 0) + 1;
      buzz(18);
      if (c.value % c.target === 0) { buzz(120); beep(880, 0.25); toast(t("goal")); }
      Store.save(); paint();
    });
    var chips = h("div", { class: "chips center" });
    [10, 33, 99, 100, 1000].forEach(function (n) {
      chips.appendChild(h("button", { class: "chip" + (c.target === n ? " on" : ""), text: String(n), onclick: function () { c.target = n; Store.save(); go("counter"); } }));
    });
    var custom = h("input", { type: "number", inputmode: "numeric", min: "1", max: "100000", placeholder: t("target") });
    custom.addEventListener("change", function () { var n = parseInt(custom.value, 10); if (n > 0) { c.target = n; Store.save(); go("counter"); } });
    root.appendChild(h("section", { class: "card center" }, [ring, info, h("div", { class: "row end" }, [h("button", { class: "btn ghost", text: t("reset"), onclick: function () { c.value = 0; Store.save(); paint(); } })])]));
    root.appendChild(h("section", { class: "card" }, [h("h3", { text: t("target") }), chips, custom]));
    paint();
  };

  function evalExpr(s) {
    var tk = s.replace(/×/g, "*").replace(/÷/g, "/").replace(/−/g, "-").match(/\d*\.?\d+|[-+*\/()%]/g) || [], i = 0;
    function peek() { return tk[i]; }
    function nxt() { return tk[i++]; }
    function post(v) { while (peek() === "%") { nxt(); v = v / 100; } return v; }
    function prim() {
      var x = nxt();
      if (x === "(") { var v = expr(); if (nxt() !== ")") throw 0; return post(v); }
      if (x === "-") return -prim();
      if (x === "+") return prim();
      if (x == null || isNaN(+x)) throw 0;
      return post(+x);
    }
    function term() { var v = prim(); while (peek() === "*" || peek() === "/") { var o = nxt(), r = prim(); v = o === "*" ? v * r : v / r; } return v; }
    function expr() { var v = term(); while (peek() === "+" || peek() === "-") { var o = nxt(), r = term(); v = o === "+" ? v + r : v - r; } return v; }
    var r = expr();
    if (i < tk.length || !isFinite(r)) throw 0;
    return r;
  }
  var calcExpr = "";
  M.calc = function (root) {
    var disp = h("div", { class: "cexp" }), res = h("div", { class: "cres" });
    function paint() {
      disp.textContent = calcExpr || "0"; var r = "";
      try { if (calcExpr && /[\d)%]$/.test(calcExpr)) r = "= " + fmt(+evalExpr(calcExpr).toPrecision(12)); } catch (e) {}
      res.textContent = r;
    }
    function press(k) {
      if (k === "C") calcExpr = "";
      else if (k === "⌫") calcExpr = calcExpr.slice(0, -1);
      else if (k === "()") { var o = (calcExpr.match(/\(/g) || []).length, c = (calcExpr.match(/\)/g) || []).length; calcExpr += (o > c && /[\d)%]$/.test(calcExpr)) ? ")" : "("; }
      else if (k === "=") { try { calcExpr = String(+evalExpr(calcExpr).toPrecision(12)); } catch (e) { toast(t("err")); } }
      else calcExpr += k;
      paint();
    }
    var keys = ["C", "()", "%", "÷", "7", "8", "9", "×", "4", "5", "6", "−", "1", "2", "3", "+", "0", ".", "⌫", "="];
    var grid = h("div", { class: "keys" });
    keys.forEach(function (k) { grid.appendChild(h("button", { class: "key" + (/[÷×−+]/.test(k) ? " op" : "") + (k === "=" ? " eq" : ""), text: k, onclick: function () { buzz(10); press(k); } })); });
    root.appendChild(h("section", { class: "card" }, [disp, res])); root.appendChild(grid); paint();
  };

  var TM = { sw: { run: false, t0: 0, acc: 0, laps: [] }, cd: { run: false, end: 0, left: 300000, total: 300000 } };
  function clock(ms, cs) {
    var s = Math.max(0, ms) / 1000, m = Math.floor(s / 60), r = s - m * 60;
    return ("0" + m).slice(-2) + ":" + (r < 10 ? "0" : "") + (cs ? r.toFixed(2) : Math.floor(r));
  }
  function tick() {
    var sw = TM.sw, cd = TM.cd, a = $("#swv"), b = $("#cdv");
    if (a) a.textContent = clock(sw.acc + (sw.run ? Date.now() - sw.t0 : 0), true);
    if (cd.run) {
      cd.left = cd.end - Date.now();
      if (cd.left <= 0) { cd.run = false; cd.left = 0; buzz(400); beep(660, 0.5); toast(t("timeUp")); var bt = $("#cdb"); if (bt) bt.textContent = t("start"); }
    }
    if (b) b.textContent = clock(cd.left + (cd.run ? 999 : 0), false);
  }
  M.timer = function (root) {
    var sw = TM.sw, cd = TM.cd;
    var laps = h("ol", { class: "laps" });
    function drawLaps() { laps.textContent = ""; sw.laps.slice().reverse().forEach(function (l) { laps.appendChild(h("li", { text: clock(l, true) })); }); }
    var swb = h("button", { class: "btn", text: sw.run ? t("stop") : t("start"), onclick: function () {
      if (sw.run) { sw.acc += Date.now() - sw.t0; sw.run = false; } else { sw.t0 = Date.now(); sw.run = true; }
      swb.textContent = sw.run ? t("stop") : t("start"); tick();
    } });
    root.appendChild(h("section", { class: "card center" }, [h("h3", { text: t("sw") }), h("div", { id: "swv", class: "big" }), h("div", { class: "row end" }, [
      swb,
      h("button", { class: "btn ghost", text: t("lap"), onclick: function () { if (sw.run || sw.acc) { sw.laps.push(sw.acc + (sw.run ? Date.now() - sw.t0 : 0)); drawLaps(); } } }),
      h("button", { class: "btn ghost", text: t("reset"), onclick: function () { sw.run = false; sw.acc = 0; sw.laps = []; swb.textContent = t("start"); drawLaps(); tick(); } })
    ]), laps]));
    var mins = h("input", { type: "number", inputmode: "numeric", min: "1", max: "999", value: String(Math.round(cd.total / 60000)), "aria-label": t("min") });
    var cdb = h("button", { id: "cdb", class: "btn", text: cd.run ? t("stop") : t("start"), onclick: function () {
      if (cd.run) { cd.left = cd.end - Date.now(); cd.run = false; }
      else {
        if (cd.left <= 0 || cd.left === cd.total || !cd.left) { var n = Math.max(1, Math.min(999, parseInt(mins.value, 10) || 1)); cd.total = n * 60000; cd.left = cd.total; }
        cd.end = Date.now() + cd.left; cd.run = true;
      }
      cdb.textContent = cd.run ? t("stop") : t("start"); tick();
    } });
    root.appendChild(h("section", { class: "card center" }, [h("h3", { text: t("cd") }), h("div", { id: "cdv", class: "big" }), h("div", { class: "row" }, [mins, h("span", { class: "muted", text: t("min") })]), h("div", { class: "row end" }, [
      cdb, h("button", { class: "btn ghost", text: t("reset"), onclick: function () { cd.run = false; var n = Math.max(1, Math.min(999, parseInt(mins.value, 10) || 1)); cd.total = n * 60000; cd.left = cd.total; cdb.textContent = t("start"); tick(); } })
    ])]));
    drawLaps(); tick();
  };

  var UN = {
    length: { m: 1, km: 1000, cm: 0.01, mm: 0.001, mi: 1609.344, yd: 0.9144, ft: 0.3048, "in": 0.0254 },
    weight: { kg: 1, g: 0.001, mg: 0.000001, t: 1000, lb: 0.45359237, oz: 0.028349523125 },
    volume: { L: 1, mL: 0.001, "m³": 1000, gal: 3.785411784, cup: 0.2365882365 },
    speed: { "m/s": 1, "km/h": 0.2777777778, mph: 0.44704, kn: 0.5144444444 },
    dataU: { B: 1, KB: 1024, MB: 1048576, GB: 1073741824, TB: 1099511627776 },
    temp: { "°C": 1, "°F": 1, K: 1 }
  };
  function convert(cat, v, a, b) {
    if (cat === "temp") {
      var c = a === "°C" ? v : (a === "°F" ? (v - 32) * 5 / 9 : v - 273.15);
      return b === "°C" ? c : (b === "°F" ? c * 9 / 5 + 32 : c + 273.15);
    }
    return v * UN[cat][a] / UN[cat][b];
  }
  var convUi = { cat: "length", a: "m", b: "km", v: "1" };
  M.conv = function (root) {
    var cats = h("div", { class: "chips" });
    Object.keys(UN).forEach(function (c) {
      cats.appendChild(h("button", { class: "chip" + (convUi.cat === c ? " on" : ""), text: t(c), onclick: function () { var k = Object.keys(UN[c]); convUi.cat = c; convUi.a = k[0]; convUi.b = k[1]; go("conv"); } }));
    });
    var v = h("input", { type: "number", inputmode: "decimal", step: "any", value: convUi.v });
    var out = h("div", { class: "big center" });
    function opts(sel, cur) { Object.keys(UN[convUi.cat]).forEach(function (u) { sel.appendChild(h("option", { value: u, text: u })); }); sel.value = cur; }
    var a = h("select"), b = h("select"); opts(a, convUi.a); opts(b, convUi.b);
    function paint() {
      convUi.v = v.value; convUi.a = a.value; convUi.b = b.value;
      var x = parseFloat(v.value);
      out.textContent = isFinite(x) ? fmt(+convert(convUi.cat, x, a.value, b.value).toPrecision(10), 8) + " " + b.value : "—";
    }
    [v, a, b].forEach(function (e) { e.addEventListener("input", paint); e.addEventListener("change", paint); });
    root.appendChild(h("section", { class: "card" }, [cats]));
    root.appendChild(h("section", { class: "card form" }, [h("label", { text: t("val") }), v, h("div", { class: "row" }, [h("div", { class: "grow" }, [h("label", { text: t("from") }), a]), h("div", { class: "grow" }, [h("label", { text: t("to") }), b])]), out]));
    paint();
  };

  var COLORS = ["#7c5cff", "#2563eb", "#0891b2", "#16a34a", "#ca8a04", "#ea580c", "#dc2626", "#db2777"];
  var clearArmed = false;
  function copyText(s) {
    var ta = h("textarea", { class: "off" }); ta.value = s; document.body.appendChild(ta); ta.select();
    var ok = false; try { ok = document.execCommand("copy"); } catch (e) {}
    document.body.removeChild(ta); return ok;
  }
  M.settings = function (root) {
    var p = Store.d.prefs;
    function seg(list, cur, on) { return h("div", { class: "seg" }, list.map(function (x) { return h("button", { class: "chip" + (cur === x[0] ? " on" : ""), text: x[1], onclick: function () { on(x[0]); } }); })); }
    root.appendChild(h("section", { class: "card" }, [
      h("h3", { text: t("theme") }), seg([["auto", t("auto")], ["light", t("light")], ["dark", t("dark")]], p.theme, function (v) { p.theme = v; Store.save(); applyPrefs(); go("settings"); }),
      h("h3", { text: t("lang") }), seg([["ar", "العربية"], ["en", "English"]], p.lang, function (v) { p.lang = v; Store.save(); applyPrefs(); buildTabs(); go("settings"); }),
      h("h3", { text: t("color") }), h("div", { class: "swatches" }, COLORS.map(function (c) { return h("button", { class: "sw" + (p.color === c ? " on" : ""), style: "background:" + c, "aria-label": c, onclick: function () { p.color = c; Store.save(); applyPrefs(); go("settings"); } }); }))
    ]));
    var ta = h("textarea", { rows: "3", placeholder: t("paste") });
    var clr = h("button", { class: "btn danger", text: t("clear"), onclick: function () {
      if (!clearArmed) { clearArmed = true; clr.textContent = t("sure"); setTimeout(function () { clearArmed = false; clr.textContent = t("clear"); }, 3000); return; }
      clearArmed = false; Store.d = { prefs: Store.d.prefs }; Store.normalize(); Store.save(); toast(t("cleared")); go("settings");
    } });
    root.appendChild(h("section", { class: "card form" }, [
      h("h3", { text: t("data") }),
      h("button", { class: "btn ghost", text: t("exp"), onclick: function () { var j = JSON.stringify(Store.d); if (copyText(j)) toast(t("copied")); else { ta.value = j; ta.select(); } } }),
      ta,
      h("button", { class: "btn ghost", text: t("imp"), onclick: function () {
        try { var o = JSON.parse(ta.value); if (!o || typeof o !== "object" || Array.isArray(o)) throw 0; Store.d = o; Store.normalize(); Store.save(); applyPrefs(); buildTabs(); toast(t("imported")); go("settings"); } catch (e) { toast(t("bad")); }
      } }),
      clr
    ]));
    if (window.Cloud) root.appendChild(h("section", { class: "card form" }, [h("button", { class: "btn", text: p.lang === "ar" ? "☁ الحساب والمزامنة" : "☁ Account & sync", onclick: function () { Cloud.panel(); } })]));
    root.appendChild(h("section", { class: "card" }, [h("h3", { text: t("about") }), h("p", { text: CFG.name }), h("small", { class: "muted", text: t("ver") + " 1.0 · " + t("offline") })]));
  };

  /* ───────── Router ───────── */
  var ICON = { home: "🏠", items: "📋", counter: "🔢", calc: "🧮", timer: "⏱️", conv: "🔁", settings: "⚙️" };
  var NAME = { home: "home", items: "items", counter: "counter", calc: "calc", timer: "timer", conv: "conv", settings: "settings" };
  var cur = "home";
  function go(id) {
    cur = id;
    var v = $("#view"); v.textContent = "";
    try { M[id](v); } catch (e) { v.appendChild(h("p", { class: "empty", text: t("err") })); }
    $("#title").textContent = id === "home" ? CFG.name : t(NAME[id]);
    var bs = document.querySelectorAll("#tabs button");
    for (var i = 0; i < bs.length; i++) bs[i].classList.toggle("on", bs[i].getAttribute("data-id") === id);
    v.scrollTop = 0; window.scrollTo(0, 0);
  }
  function buildTabs() {
    var nav = $("#tabs"); nav.textContent = "";
    CFG.modules.forEach(function (id) {
      nav.appendChild(h("button", { "data-id": id, onclick: function () { go(id); } }, [h("i", { text: ICON[id] }), h("span", { text: t(NAME[id]) })]));
    });
  }

  applyPrefs(); buildTabs(); go("home");
  setInterval(tick, 200);
  document.addEventListener("keydown", function (e) { if (e.key === "Escape") closeSheet(); });
})();
''';

const String _gameHtml = r'''
<!DOCTYPE html>
<html lang="__LANG__" dir="__DIR__">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no,viewport-fit=cover">
<meta name="theme-color" content="#0b0f2e">
<title>__NAME__</title>
<link rel="stylesheet" href="style.css">
</head>
<body>
<div id="stage"><canvas id="game"></canvas></div>
<div id="bar"><span id="hud"></span><button id="pz" aria-label="pause">❚❚</button></div>
<div id="ov" class="hidden"></div>
<script src="backend.js"></script>
<script src="app.js"></script>
</body>
</html>
''';

const String _gameCss = r'''
:root{--accent:__COLOR__}
*{box-sizing:border-box;-webkit-tap-highlight-color:transparent;user-select:none;-webkit-user-select:none}
html,body{margin:0;height:100%;background:#05071a;color:#fff;overflow:hidden;font-family:system-ui,-apple-system,"Segoe UI",Roboto,"Noto Sans Arabic",sans-serif}
#stage{position:fixed;inset:0;display:flex;align-items:center;justify-content:center}
canvas{display:block;background:#0b0f2e;touch-action:none}
#bar{position:fixed;top:0;inset-inline:0;display:flex;justify-content:space-between;align-items:center;padding:calc(env(safe-area-inset-top) + 8px) 12px 8px;font-weight:700;font-size:14px;pointer-events:none;text-shadow:0 1px 3px #000}
#pz{pointer-events:auto;background:rgba(255,255,255,.15);color:#fff;border:0;border-radius:10px;padding:8px 12px;font:inherit}
#ov{position:fixed;inset:0;display:flex;align-items:center;justify-content:center;background:rgba(3,5,20,.78);z-index:5;padding:20px}
#ov .box{width:100%;max-width:340px;background:#141838;border:1px solid #2a3063;border-radius:22px;padding:22px;text-align:center;display:flex;flex-direction:column;gap:12px}
#ov h2{margin:0;font-size:24px}#ov p{margin:0;color:#aab0d8}#ov small{color:#8a91bd}
#ov button{border:0;border-radius:14px;padding:14px;font:inherit;font-weight:700;background:#262d63;color:#fff}
#ov button.primary{background:var(--accent)}
.hidden{display:none!important}
''';

const String _gameJs = r'''
"use strict";
/* ═════════ AppForge Pro — محرّك ألعاب: Shell · Input · Audio · Games(runner/breakout/shooter) ═════════ */
(function () {
  var CFG = __CFG__;
  var W = CFG.land ? 640 : 360, H = CFG.land ? 360 : 640, LEVELS = 5, DT = 1 / 60;
  var AR = CFG.lang === "ar";
  var TX = AR ? {
    start: "ابدأ اللعب", resume: "متابعة", again: "العب مجددًا", next: "المرحلة التالية", pause: "إيقاف مؤقت", over: "انتهت اللعبة", win: "فزت بكل المراحل! 🏆",
    level: "المرحلة", score: "النقاط", best: "الأفضل", lives: "الأرواح", cleared: "أنهيت المرحلة!", sound: "الصوت", tapJump: "المس الشاشة للقفز",
    tapLaunch: "المس لإطلاق الكرة، واسحب لتحريك المضرب", tapMove: "اسحب لتحريك المركبة، والإطلاق تلقائي"
  } : {
    start: "Start", resume: "Resume", again: "Play again", next: "Next level", pause: "Paused", over: "Game over", win: "You beat every level! 🏆",
    level: "Level", score: "Score", best: "Best", lives: "Lives", cleared: "Level cleared!", sound: "Sound", tapJump: "Tap the screen to jump",
    tapLaunch: "Tap to launch the ball, drag to move the paddle", tapMove: "Drag to move the ship, it fires automatically"
  };
  var HELP = { runner: TX.tapJump, breakout: TX.tapLaunch, shooter: TX.tapMove };
  var cv = document.getElementById("game"), ctx = cv.getContext("2d"), hud = document.getElementById("hud"), ov = document.getElementById("ov");
  var sc = 1, dpr = 1;
  function fit() {
    dpr = window.devicePixelRatio || 1; sc = Math.min(window.innerWidth / W, window.innerHeight / H) || 1;
    cv.style.width = W * sc + "px"; cv.style.height = H * sc + "px";
    cv.width = Math.round(W * sc * dpr); cv.height = Math.round(H * sc * dpr);
  }
  window.addEventListener("resize", fit); window.addEventListener("orientationchange", fit); fit();

  /* ───────── Audio / Haptics / Storage ───────── */
  var ac = null, muted = false, KEY = "af:best:" + CFG.id;
  try { muted = localStorage.getItem(KEY + ":mute") === "1"; } catch (e) {}
  function snd(f, d, type, v) {
    if (muted) return;
    try {
      ac = ac || new (window.AudioContext || window.webkitAudioContext)();
      if (ac.state === "suspended") ac.resume();
      var o = ac.createOscillator(), g = ac.createGain();
      o.type = type || "square"; o.frequency.value = f; g.gain.value = v || 0.05;
      o.connect(g); g.connect(ac.destination); o.start();
      g.gain.exponentialRampToValueAtTime(0.0001, ac.currentTime + d); o.stop(ac.currentTime + d);
    } catch (e) {}
  }
  function buzz(ms) { try { if (window.Android && Android.vibrate) Android.vibrate(ms); } catch (e) {} }
  var best = 0;
  try { best = parseInt(localStorage.getItem(KEY) || "0", 10) || 0; } catch (e) {}
  function saveBest() { if (window.Cloud) Cloud.score(G.score, G.level); if (G.score > best) { best = G.score; try { localStorage.setItem(KEY, String(best)); } catch (e) {} } }

  /* ───────── State ───────── */
  var G = { state: "menu", level: 1, score: 0, lives: 3 }, game = null, ptr = { x: W / 2, y: H / 2, down: false };
  function rnd(a, b) { return a + Math.random() * (b - a); }
  function hit(a, b) { return a.x < b.x + b.w && a.x + a.w > b.x && a.y < b.y + b.h && a.y + a.h > b.y; }
  function clamp(v, a, b) { return v < a ? a : (v > b ? b : v); }

  function paintHud() {
    hud.textContent = TX.level + " " + G.level + "/" + LEVELS + "   " + TX.score + " " + G.score + "   ♥ " + G.lives;
  }
  function overlay(title, text, btn, fn, extra) {
    ov.textContent = "";
    var box = document.createElement("div"); box.className = "box";
    var h = document.createElement("h2"); h.textContent = title; box.appendChild(h);
    if (text) { var p = document.createElement("p"); p.textContent = text; box.appendChild(p); }
    var b = document.createElement("button"); b.textContent = btn; b.className = "primary";
    b.addEventListener("click", function (e) { e.stopPropagation(); snd(520, 0.08); fn(); }); box.appendChild(b);
    var s = document.createElement("button"); s.textContent = TX.sound + ": " + (muted ? "✖" : "✔");
    s.addEventListener("click", function (e) {
      e.stopPropagation(); muted = !muted; s.textContent = TX.sound + ": " + (muted ? "✖" : "✔");
      try { localStorage.setItem(KEY + ":mute", muted ? "1" : "0"); } catch (x) {}
    });
    box.appendChild(s);
    if (window.Cloud) {
      var lb = document.createElement("button"); lb.textContent = AR ? "الحساب والمتصدرون" : "Account & leaderboard";
      lb.addEventListener("click", function (e) { e.stopPropagation(); Cloud.panel({ scores: true }); }); box.appendChild(lb);
    }
    if (extra) { var q = document.createElement("small"); q.textContent = extra; box.appendChild(q); }
    ov.appendChild(box); ov.classList.remove("hidden");
  }
  function hideOv() { ov.classList.add("hidden"); }

  function begin(level) {
    G.level = level; game = MAKE[CFG.game](level); G.state = "play"; hideOv(); paintHud();
  }
  function newGame() { G.score = 0; G.lives = 3; begin(1); }
  function levelDone() {
    snd(880, 0.3, "sine"); buzz(80); saveBest();
    if (G.level >= LEVELS) { G.state = "end"; overlay(TX.win, TX.score + ": " + G.score + " · " + TX.best + ": " + best, TX.again, newGame); return; }
    G.state = "end"; overlay(TX.cleared, TX.score + ": " + G.score, TX.next, function () { begin(G.level + 1); });
  }
  function loseLife() {
    G.lives--; snd(150, 0.3, "sawtooth"); buzz(120); paintHud();
    if (G.lives <= 0) { saveBest(); G.state = "end"; overlay(TX.over, TX.score + ": " + G.score + " · " + TX.best + ": " + best, TX.again, newGame); return true; }
    return false;
  }
  function pause() {
    if (G.state !== "play") return;
    G.state = "pause"; overlay(TX.pause, "", TX.resume, function () { G.state = "play"; hideOv(); last = performance.now(); });
  }
  document.addEventListener("visibilitychange", function () { if (document.hidden) pause(); });
  document.getElementById("pz").addEventListener("click", pause);

  /* ───────── Input ───────── */
  function pos(e) { var r = cv.getBoundingClientRect(); return { x: (e.clientX - r.left) / sc, y: (e.clientY - r.top) / sc }; }
  cv.style.touchAction = "none";
  cv.addEventListener("pointerdown", function (e) { e.preventDefault(); var p = pos(e); ptr.x = p.x; ptr.y = p.y; ptr.down = true; if (game && G.state === "play" && game.down) game.down(p); });
  cv.addEventListener("pointermove", function (e) { var p = pos(e); ptr.x = p.x; ptr.y = p.y; if (game && G.state === "play" && game.move) game.move(p); });
  window.addEventListener("pointerup", function () { ptr.down = false; });
  window.addEventListener("keydown", function (e) {
    if (!game || G.state !== "play") return;
    if (e.key === " " || e.key === "ArrowUp") { if (game.down) game.down({ x: ptr.x, y: ptr.y }); }
  });

  /* ───────── Game: runner (جاذبية + قفز + عوائق + عملات) ───────── */
  function makeRunner(level) {
    var gy = H * 0.78, speed = 230 + level * 45, goal = 1600 + level * 900, dist = 0, spawn = 0.8, coinT = 1.4;
    var pl = { x: W * 0.2, y: gy - 30, w: 30, h: 30, vy: 0, on: true }, obs = [], coins = [], t = 0, inv = 0;
    return {
      help: HELP.runner,
      down: function () { if (pl.on) { pl.vy = -780; pl.on = false; snd(520, 0.12, "square"); buzz(10); } },
      update: function () {
        t += DT; dist += speed * DT; inv = Math.max(0, inv - DT);
        pl.vy += 2300 * DT; pl.y += pl.vy * DT;
        if (pl.y + pl.h >= gy) { pl.y = gy - pl.h; pl.vy = 0; pl.on = true; }
        spawn -= DT;
        if (spawn <= 0) { var ow = rnd(22, 36), oh = rnd(28, 58); obs.push({ x: W + 10, y: gy - oh, w: ow, h: oh }); spawn = rnd(0.9, 1.6) * (320 / speed) + 0.45; }
        coinT -= DT;
        if (coinT <= 0) { coins.push({ x: W + 10, y: gy - rnd(50, 150), w: 16, h: 16 }); coinT = rnd(0.8, 1.8); }
        obs.forEach(function (o) { o.x -= speed * DT; }); coins.forEach(function (c) { c.x -= speed * DT; });
        obs = obs.filter(function (o) { return o.x + o.w > -10; });
        for (var i = coins.length - 1; i >= 0; i--) {
          if (hit(pl, coins[i])) { coins.splice(i, 1); G.score += 10; snd(990, 0.08, "sine"); paintHud(); }
          else if (coins[i].x < -20) coins.splice(i, 1);
        }
        if (inv <= 0) for (var j = 0; j < obs.length; j++) {
          var o = obs[j], b = { x: o.x + 4, y: o.y + 4, w: o.w - 8, h: o.h - 4 };
          if (hit({ x: pl.x + 3, y: pl.y + 3, w: pl.w - 6, h: pl.h - 6 }, b)) { if (loseLife()) return; inv = 1.4; obs = []; break; }
        }
        if (Math.floor(t * 2) !== Math.floor((t - DT) * 2)) { G.score += 1; paintHud(); }
        if (dist >= goal) levelDone();
      },
      draw: function () {
        var g = ctx.createLinearGradient(0, 0, 0, H); g.addColorStop(0, "#1b2a6b"); g.addColorStop(1, CFG.color);
        ctx.fillStyle = g; ctx.fillRect(0, 0, W, H);
        ctx.fillStyle = "rgba(255,255,255,.12)";
        for (var i = 0; i < 6; i++) { var hx = ((i * 140 - dist * 0.3) % (W + 140) + W + 140) % (W + 140) - 70; ctx.beginPath(); ctx.arc(hx, gy, 70 + (i % 3) * 20, Math.PI, 0); ctx.fill(); }
        ctx.fillStyle = "#0d1230"; ctx.fillRect(0, gy, W, H - gy);
        ctx.fillStyle = "rgba(255,255,255,.25)"; for (var k = 0; k < 14; k++) ctx.fillRect(((k * 60 - dist) % W + W) % W, gy + 10, 30, 3);
        ctx.fillStyle = "#ff5d73"; obs.forEach(function (o) { ctx.beginPath(); ctx.moveTo(o.x, o.y + o.h); ctx.lineTo(o.x + o.w / 2, o.y); ctx.lineTo(o.x + o.w, o.y + o.h); ctx.closePath(); ctx.fill(); });
        ctx.fillStyle = "#ffd23f"; coins.forEach(function (c) { ctx.beginPath(); ctx.arc(c.x + 8, c.y + 8, 8, 0, 7); ctx.fill(); });
        if (inv <= 0 || Math.floor(t * 12) % 2) {
          ctx.fillStyle = "#fff"; ctx.fillRect(pl.x, pl.y, pl.w, pl.h); ctx.fillStyle = "#111"; ctx.fillRect(pl.x + 18, pl.y + 8, 6, 6);
        }
        ctx.fillStyle = "rgba(255,255,255,.7)"; ctx.fillRect(0, 0, W * Math.min(1, dist / goal), 4);
      }
    };
  }

  /* ───────── Game: breakout (كرة + ارتداد + طوب) ───────── */
  function makeBreakout(level) {
    var cols = Math.max(6, Math.floor((W - 20) / 46)), bw = (W - 20) / cols, bh = 20, rows = 3 + Math.min(level, 4), bricks = [], i, r, c;
    for (r = 0; r < rows; r++) for (c = 0; c < cols; c++) {
      var ok = level === 1 ? true : level === 2 ? (r + c) % 2 === 0 : level === 3 ? (c >= r && c < cols - r) || r > 3 : level === 4 ? r % 2 === 0 : true;
      if (ok) bricks.push({ x: 10 + c * bw, y: 60 + r * (bh + 4), w: bw - 4, h: bh, hp: (level >= 3 && r === 0) || level === 5 && r < 2 ? 2 : 1, row: r });
    }
    var pad = { x: W / 2 - 36, y: H - 44, w: 72 - Math.min(level, 4) * 4, h: 12 }, ball = { x: 0, y: 0, vx: 0, vy: 0, r: 6, stuck: true }, spd = 300 + level * 35;
    var cols2 = ["#ff5d73", "#ffa94d", "#ffd23f", "#51cf66", "#4dabf7", "#b197fc"];
    function reset() { ball.stuck = true; ball.vx = 0; ball.vy = 0; }
    function launch() { if (ball.stuck) { ball.stuck = false; var a = rnd(-0.5, 0.5) - Math.PI / 2; ball.vx = Math.cos(a) * spd; ball.vy = Math.sin(a) * spd; snd(440, 0.08); } }
    reset();
    return {
      help: HELP.breakout,
      down: function (p) { pad.x = clamp(p.x - pad.w / 2, 0, W - pad.w); launch(); },
      move: function (p) { pad.x = clamp(p.x - pad.w / 2, 0, W - pad.w); },
      update: function () {
        if (ptr.down) pad.x = clamp(ptr.x - pad.w / 2, 0, W - pad.w);
        if (ball.stuck) { ball.x = pad.x + pad.w / 2; ball.y = pad.y - ball.r - 1; return; }
        ball.x += ball.vx * DT; ball.y += ball.vy * DT;
        if (ball.x < ball.r) { ball.x = ball.r; ball.vx = Math.abs(ball.vx); snd(300, 0.04); }
        if (ball.x > W - ball.r) { ball.x = W - ball.r; ball.vx = -Math.abs(ball.vx); snd(300, 0.04); }
        if (ball.y < ball.r) { ball.y = ball.r; ball.vy = Math.abs(ball.vy); snd(300, 0.04); }
        if (ball.vy > 0 && ball.y + ball.r >= pad.y && ball.y + ball.r <= pad.y + pad.h + 10 && ball.x >= pad.x - 4 && ball.x <= pad.x + pad.w + 4) {
          var off = clamp((ball.x - (pad.x + pad.w / 2)) / (pad.w / 2), -1, 1), a = off * 1.05 - Math.PI / 2, s = Math.min(spd * 1.5, Math.hypot(ball.vx, ball.vy) + 4);
          ball.vx = Math.cos(a) * s; ball.vy = Math.sin(a) * s; ball.y = pad.y - ball.r; snd(380, 0.06); buzz(8);
        }
        for (i = 0; i < bricks.length; i++) {
          var b = bricks[i], nx = clamp(ball.x, b.x, b.x + b.w), ny = clamp(ball.y, b.y, b.y + b.h), dx = ball.x - nx, dy = ball.y - ny;
          if (dx * dx + dy * dy <= ball.r * ball.r) {
            if (Math.abs(dx) > Math.abs(dy)) ball.vx = dx > 0 ? Math.abs(ball.vx) : -Math.abs(ball.vx); else ball.vy = dy > 0 ? Math.abs(ball.vy) : -Math.abs(ball.vy);
            b.hp--; G.score += 10; snd(600 + b.row * 40, 0.06);
            if (b.hp <= 0) bricks.splice(i, 1);
            paintHud(); break;
          }
        }
        if (!bricks.length) { levelDone(); return; }
        if (ball.y - ball.r > H) { if (!loseLife()) reset(); }
      },
      draw: function () {
        ctx.fillStyle = "#0b0f2e"; ctx.fillRect(0, 0, W, H);
        bricks.forEach(function (b) { ctx.fillStyle = cols2[b.row % cols2.length]; ctx.globalAlpha = b.hp > 1 ? 1 : 0.85; ctx.fillRect(b.x, b.y, b.w, b.h); if (b.hp > 1) { ctx.strokeStyle = "#fff"; ctx.lineWidth = 2; ctx.strokeRect(b.x + 1, b.y + 1, b.w - 2, b.h - 2); } });
        ctx.globalAlpha = 1; ctx.fillStyle = CFG.color; ctx.fillRect(pad.x, pad.y, pad.w, pad.h);
        ctx.fillStyle = "#fff"; ctx.beginPath(); ctx.arc(ball.x, ball.y, ball.r, 0, 7); ctx.fill();
      }
    };
  }

  /* ───────── Game: shooter (مركبة + أعداء + رصاص) ───────── */
  function makeShooter(level) {
    var ship = { x: W / 2 - 16, y: H - 70, w: 32, h: 32 }, bullets = [], foes = [], parts = [], fire = 0, sp = 0.9, kills = 0, goal = 8 + level * 6, inv = 0;
    function addParts(x, y, col) { for (var i = 0; i < 8; i++) parts.push({ x: x, y: y, vx: rnd(-120, 120), vy: rnd(-120, 120), life: 0.4, col: col }); }
    return {
      help: HELP.shooter,
      down: function (p) { ship.x = clamp(p.x - ship.w / 2, 0, W - ship.w); },
      move: function (p) { ship.x = clamp(p.x - ship.w / 2, 0, W - ship.w); },
      update: function () {
        if (ptr.down) ship.x = clamp(ptr.x - ship.w / 2, 0, W - ship.w);
        inv = Math.max(0, inv - DT); fire -= DT; sp -= DT;
        if (fire <= 0) { bullets.push({ x: ship.x + ship.w / 2 - 2, y: ship.y, w: 4, h: 12 }); fire = 0.24; snd(900, 0.04, "square", 0.02); }
        if (sp <= 0) { var tank = level >= 3 && Math.random() < 0.3; foes.push({ x: rnd(0, W - 30), y: -30, w: 30, h: 30, hp: tank ? 2 : 1, ph: rnd(0, 6), vy: 60 + level * 14 + rnd(0, 30) }); sp = Math.max(0.35, 1.1 - level * 0.12); }
        bullets.forEach(function (b) { b.y -= 520 * DT; }); bullets = bullets.filter(function (b) { return b.y > -20; });
        for (var i = foes.length - 1; i >= 0; i--) {
          var f = foes[i]; f.y += f.vy * DT; f.ph += DT * 2; f.x = clamp(f.x + Math.sin(f.ph) * 40 * DT, 0, W - f.w);
          var dead = false;
          for (var j = bullets.length - 1; j >= 0; j--) {
            if (hit(bullets[j], f)) { bullets.splice(j, 1); f.hp--; if (f.hp <= 0) { dead = true; break; } snd(300, 0.04); }
          }
          if (dead) { foes.splice(i, 1); kills++; G.score += 10; addParts(f.x + 15, f.y + 15, "#ffd23f"); snd(200, 0.12, "sawtooth"); paintHud(); continue; }
          if (inv <= 0 && hit(f, { x: ship.x + 4, y: ship.y + 4, w: ship.w - 8, h: ship.h - 8 })) { foes.splice(i, 1); addParts(ship.x + 16, ship.y + 16, "#ff5d73"); if (loseLife()) return; inv = 1.4; continue; }
          if (f.y > H) { foes.splice(i, 1); if (loseLife()) return; }
        }
        parts.forEach(function (p) { p.x += p.vx * DT; p.y += p.vy * DT; p.life -= DT; }); parts = parts.filter(function (p) { return p.life > 0; });
        if (kills >= goal) levelDone();
      },
      draw: function () {
        ctx.fillStyle = "#070a22"; ctx.fillRect(0, 0, W, H);
        ctx.fillStyle = "rgba(255,255,255,.6)"; for (var s = 0; s < 40; s++) ctx.fillRect((s * 97) % W, ((s * 53 + Date.now() / 12 * (1 + s % 3)) % H), 2, 2);
        if (inv <= 0 || Math.floor(Date.now() / 90) % 2) { ctx.fillStyle = CFG.color; ctx.beginPath(); ctx.moveTo(ship.x + 16, ship.y); ctx.lineTo(ship.x + 32, ship.y + 32); ctx.lineTo(ship.x, ship.y + 32); ctx.closePath(); ctx.fill(); }
        ctx.fillStyle = "#fff"; bullets.forEach(function (b) { ctx.fillRect(b.x, b.y, b.w, b.h); });
        foes.forEach(function (f) { ctx.fillStyle = f.hp > 1 ? "#b197fc" : "#ff5d73"; ctx.fillRect(f.x, f.y, f.w, f.h); ctx.fillStyle = "#111"; ctx.fillRect(f.x + 6, f.y + 9, 6, 6); ctx.fillRect(f.x + 18, f.y + 9, 6, 6); });
        parts.forEach(function (p) { ctx.globalAlpha = Math.max(0, p.life * 2.5); ctx.fillStyle = p.col; ctx.fillRect(p.x, p.y, 4, 4); }); ctx.globalAlpha = 1;
        ctx.fillStyle = "rgba(255,255,255,.7)"; ctx.fillRect(0, 0, W * Math.min(1, kills / goal), 4);
      }
    };
  }
  var MAKE = { runner: makeRunner, breakout: makeBreakout, shooter: makeShooter };
  if (!MAKE[CFG.game]) CFG.game = "runner";

  /* ───────── Loop (fixed timestep) ───────── */
  var last = performance.now(), acc = 0;
  function frame(now) {
    var dt = Math.min(0.1, (now - last) / 1000); last = now;
    if (G.state === "play" && game) { acc += dt; while (acc >= DT && G.state === "play") { game.update(); acc -= DT; } } else acc = 0;
    ctx.setTransform(sc * dpr, 0, 0, sc * dpr, 0, 0);
    if (game) game.draw(); else { ctx.fillStyle = "#0b0f2e"; ctx.fillRect(0, 0, W, H); }
    requestAnimationFrame(frame);
  }
  game = MAKE[CFG.game](1);
  overlay(CFG.name, HELP[CFG.game], TX.start, newGame, TX.best + ": " + best);
  paintHud(); requestAnimationFrame(frame);
})();
''';

