// طبقة الخادم المضمّنة في كل تطبيق مولّد (مولّدة من ملفات JS مختبرة).

const String kBackendJs = r'''
"use strict";
/* AppForge Cloud Layer: Auth · API · Local DB · Media · Events · Remote Sync */
(function () {
  var NS = "__NS__", KEY = "afc:" + NS, AR = (document.documentElement.lang || "ar") === "ar";
  var S;
  try { S = JSON.parse(localStorage.getItem(KEY) || "null"); } catch (e) { S = null; }
  if (!S || typeof S !== "object") S = {};
  S.users = S.users || {}; S.ops = S.ops || []; S.tokens = S.tokens || {}; S.seq = S.seq || {};
  S.me = S.me || ""; S.server = S.server || ""; S.last = S.last || 0;
  var ids = {}; S.ops.forEach(function (o) { ids[o.id] = o; });
  var subs = [], status = "", syncing = null, timer = null;

  function L(a, e) { return AR ? a : e; }
  function save() {
    try { localStorage.setItem(KEY, JSON.stringify(S)); return true; }
    catch (e) { toast(L("مساحة التخزين ممتلئة", "Storage is full")); return false; }
  }
  function emit() { subs.forEach(function (f) { try { f(); } catch (e) { console.error(e); } }); }
  function rid() {
    var s = ""; while (s.length < 20) s += Math.random().toString(36).slice(2);
    return Date.now().toString(36) + s.slice(0, 10);
  }
  function hex(b) { return Array.prototype.map.call(new Uint8Array(b), function (x) { return ("0" + x.toString(16)).slice(-2); }).join(""); }
  function hash(str) {
    if (window.crypto && crypto.subtle) return crypto.subtle.digest("SHA-256", new TextEncoder().encode(str)).then(function (b) { return "s" + hex(b); });
    var a = 2166136261, b = 5381;
    for (var r = 0; r < 500; r++) for (var i = 0; i < str.length; i++) { a = Math.imul(a ^ str.charCodeAt(i), 16777619); b = (Math.imul(b, 33) + str.charCodeAt(i)) | 0; }
    return Promise.resolve("f" + (a >>> 0).toString(16) + (b >>> 0).toString(16));
  }
  function fail(m) { return Promise.reject(new Error(m)); }

  /* ── Auth ── */
  function checkCred(u, p) {
    if (!/^[a-z0-9_.]{3,20}$/.test(u)) return L("اسم المستخدم: 3-20 حرفًا لاتينيًا أو رقمًا أو _ .", "Username: 3-20 latin letters, digits, _ .");
    if (String(p).length < 6) return L("كلمة المرور 6 أحرف على الأقل", "Password needs 6+ characters");
    return "";
  }
  function register(u, p) {
    u = String(u).trim().toLowerCase();
    var bad = checkCred(u, p); if (bad) return fail(bad);
    if (S.users[u]) return fail(L("الاسم مستخدم على هذا الجهاز", "Name already used on this device"));
    var salt = rid();
    return hash(salt + p).then(function (h) { S.users[u] = { salt: salt, hash: h }; S.me = u; write("profile", { name: u, bio: "" }); });
  }
  function login(u, p) {
    u = String(u).trim().toLowerCase();
    var x = S.users[u]; if (!x) return fail(L("لا يوجد حساب بهذا الاسم على الجهاز", "No such account on this device"));
    return hash(x.salt + p).then(function (h) {
      if (h !== x.hash) throw new Error(L("كلمة المرور خاطئة", "Wrong password"));
      S.me = u; save(); emit(); schedule();
    });
  }
  function logout() { S.me = ""; save(); emit(); }

  /* ── Local DB (operation log) ── */
  function write(t, d) {
    if (!S.me) { toast(L("سجّل الدخول أولًا", "Sign in first")); return null; }
    var o = { id: rid(), t: t, u: S.me, ts: Date.now(), d: d };
    S.ops.push(o); ids[o.id] = o;
    if (!save()) { S.ops.pop(); delete ids[o.id]; return null; }
    emit(); schedule(); return o;
  }
  function ops(t) { return S.ops.filter(function (o) { return o.t === t; }).sort(function (a, b) { return a.ts - b.ts; }); }
  function removed() { var r = {}; ops("del").forEach(function (o) { var x = ids[o.d.ref]; if (x && x.u === o.u) r[x.id] = 1; }); return r; }
  function items(t) { var r = removed(); return ops(t).filter(function (o) { return !r[o.id]; }).reverse(); }
  function latest(t, key) { var m = {}; ops(t).forEach(function (o) { m[key(o)] = o; }); return m; }
  function profile(u) { var p = latest("profile", function (o) { return o.u; })[u]; return p ? p.d : { name: u, bio: "" }; }
  function people() { var m = {}; Object.keys(S.users).forEach(function (u) { m[u] = 1; }); S.ops.forEach(function (o) { if (o.t !== "kv") m[o.u] = 1; }); return Object.keys(m).sort(); }
  function likes(pid) { var m = latest("like", function (o) { return o.u + "|" + o.d.pid; }); return Object.keys(m).map(function (k) { return m[k]; }).filter(function (o) { return o.d.pid === pid && o.d.on; }); }
  function comments(pid) { return ops("comment").filter(function (o) { return o.d.pid === pid; }); }
  function follows() { var m = latest("follow", function (o) { return o.u + "|" + o.d.to; }); return Object.keys(m).map(function (k) { return m[k]; }).filter(function (o) { return o.d.on; }); }
  function isFollowing(a, b) { return follows().some(function (o) { return o.u === a && o.d.to === b; }); }
  function alerts() {
    var me = S.me; if (!me) return [];
    return S.ops.filter(function (o) {
      if (o.u === me) return false;
      if (o.t === "follow") return o.d.to === me && o.d.on;
      if (o.t === "like" || o.t === "comment") { var p = ids[o.d.pid]; return !!p && p.u === me && (o.t === "comment" || o.d.on); }
      return (o.t === "order" || o.t === "ostat") && o.d.to === me;
    }).sort(function (a, b) { return b.ts - a.ts; });
  }
  function score(v, level) {
    if (!S.me || !(v > 0)) return;
    if (ops("score").some(function (o) { return o.u === S.me && o.d.value >= v; })) return;
    write("score", { value: Math.floor(v), level: level || 1 });
  }
  function leaderboard() {
    var m = {}; ops("score").forEach(function (o) { if (!m[o.u] || o.d.value > m[o.u].d.value) m[o.u] = o; });
    return Object.keys(m).map(function (k) { return m[k]; }).sort(function (a, b) { return b.d.value - a.d.value; }).slice(0, 20);
  }

  /* ── Media (IndexedDB) ── */
  var mem = {}, urls = {};
  function idb() {
    return new Promise(function (res, rej) {
      try {
        var r = indexedDB.open("afm-" + NS, 1);
        r.onupgradeneeded = function () { r.result.createObjectStore("m"); };
        r.onsuccess = function () { res(r.result); }; r.onerror = function () { rej(r.error); };
      } catch (e) { rej(e); }
    });
  }
  function tx(mode, fn) {
    return idb().then(function (db) {
      return new Promise(function (res, rej) {
        var t = db.transaction("m", mode), q = fn(t.objectStore("m"));
        t.oncomplete = function () { db.close(); res(q.result); }; t.onerror = t.onabort = function () { db.close(); rej(t.error); };
      });
    });
  }
  function putMedia(blob) {
    if (blob.size > 25 * 1048576) return fail(L("الملف أكبر من 25MB", "File exceeds 25MB"));
    var id = rid();
    return tx("readwrite", function (s) { return s.put(blob, id); }).then(function () { return id; }, function () { mem[id] = blob; toast(L("حُفظ مؤقتًا فقط (التخزين غير متاح)", "Saved for this session only")); return id; });
  }
  function getBlob(id) { if (mem[id]) return Promise.resolve(mem[id]); return tx("readonly", function (s) { return s.get(id); }).catch(function () { return null; }); }
  function mediaURL(id) {
    if (urls[id]) return Promise.resolve(urls[id]);
    return getBlob(id).then(function (b) {
      if (b) { urls[id] = URL.createObjectURL(b); return urls[id]; }
      return S.server ? S.server + "/api/media/" + id : "";
    });
  }

  /* ── Remote API + Sync ── */
  function api(method, path, body, token, type) {
    var c = window.AbortController ? new AbortController() : null, to = setTimeout(function () { if (c) c.abort(); }, type ? 120000 : 20000);
    var h = {}; if (token) h.Authorization = "Bearer " + token;
    if (body != null) h["Content-Type"] = type || "application/json";
    return fetch(S.server + path, { method: method, headers: h, body: body == null ? undefined : (type ? body : JSON.stringify(body)), signal: c ? c.signal : undefined })
      .then(function (r) {
        return r.json().catch(function () { return {}; }).then(function (j) {
          if (!r.ok) { var e = new Error(j.error || ("HTTP " + r.status)); e.code = r.status; throw e; }
          return j;
        });
      }, function () { throw new Error(L("تعذّر الوصول إلى الخادم", "Server unreachable")); })
      .finally(function () { clearTimeout(to); });
  }
  function connect(url, pass) {
    url = String(url).trim().replace(/\/+$/, "");
    if (!/^https?:\/\/[^\s]+$/.test(url)) return fail(L("رابط الخادم يبدأ بـ https://", "Server URL starts with https://"));
    var u = S.me; if (!u) return fail(L("سجّل الدخول أولًا", "Sign in first"));
    var x = S.users[u], prev = S.server;
    return hash(x.salt + pass).then(function (h) {
      if (h !== x.hash) throw new Error(L("كلمة المرور خاطئة", "Wrong password"));
      S.server = url;
      return api("GET", "/api/health").then(function () {
        return api("POST", "/api/auth/login", { u: u, p: pass }).catch(function (e) {
          if (e.code !== 404) throw e;
          return api("POST", "/api/auth/register", { u: u, p: pass });
        });
      });
    }).then(function (j) {
      if (prev !== url) { S.tokens = {}; S.seq = {}; S.ops.forEach(function (o) { delete o.sent; }); }
      S.tokens[u] = j.token; save(); return sync();
    }).catch(function (e) { if (!S.tokens[u] || S.server !== url) S.server = prev; save(); throw e; });
  }
  function disconnect() { S.server = ""; S.tokens = {}; S.seq = {}; S.ops.forEach(function (o) { delete o.sent; }); status = ""; save(); emit(); }
  function pending() { return S.ops.filter(function (o) { return o.u === S.me && !o.sent; }); }
  function sync() {
    if (syncing) return syncing;
    var u = S.me, token = S.tokens[u], base = S.server;
    if (!base || !token) return Promise.resolve(false);
    if (navigator.onLine === false) { status = L("بدون إنترنت — ستتم المزامنة لاحقًا", "Offline — will sync later"); emit(); return Promise.resolve(false); }
    var changed = false;
    function stale() { return S.server !== base || S.tokens[u] !== token; }
    function push() {
      var batch = pending().slice(0, 50); if (!batch.length || stale() || S.me !== u) return Promise.resolve();
      var chain = Promise.resolve();
      batch.forEach(function (o) {
        if (o.d && o.d.media) chain = chain.then(function () { return getBlob(o.d.media).then(function (b) { if (b) return api("PUT", "/api/media/" + o.d.media, b, token, b.type || "application/octet-stream"); }); });
      });
      return chain.then(function () { return api("POST", "/api/sync", { ops: batch.map(function (o) { return { id: o.id, t: o.t, ts: o.ts, d: o.d }; }) }, token); })
        .then(function (j) {
          var done = (j.accepted || []).concat(j.rejected || []);
          done.forEach(function (id) { if (ids[id]) ids[id].sent = 1; }); changed = true; save();
          if (done.length) return push();
        });
    }
    function pull() {
      if (stale()) return Promise.resolve();
      return api("GET", "/api/sync?since=" + (S.seq[u] || 0), null, token).then(function (j) {
        if (stale()) return;
        (j.ops || []).forEach(function (o) {
          if (ids[o.id]) { ids[o.id].sent = 1; return; }
          o.sent = 1; S.ops.push(o); ids[o.id] = o; changed = true;
        });
        S.seq[u] = j.seq || 0; save(); if (j.more) return pull();
      });
    }
    syncing = push().then(pull).then(function () { S.last = Date.now(); status = L("تمت المزامنة", "Synced"); save(); return true; })
      .catch(function (e) {
        if (e.code === 401) { delete S.tokens[u]; save(); status = L("انتهت جلسة الخادم، أعد الاتصال", "Server session expired"); }
        else status = e.message;
        return false;
      })
      .then(function (ok) { syncing = null; if (changed) emit(); return ok; });
    return syncing;
  }
  function schedule() { clearTimeout(timer); timer = setTimeout(sync, 1500); }
  window.addEventListener("online", schedule);
  setInterval(function () { if (!document.hidden) sync(); }, 30000);
  setTimeout(sync, 800);

  /* ── Backup of app data (private) ── */
  function appKeys() {
    var out = [];
    for (var i = 0; i < localStorage.length; i++) { var k = localStorage.key(i); if (k.indexOf("afc:") !== 0 && (location.protocol === "file:" || k.indexOf(NS) >= 0)) out.push(k); }
    return out;
  }
  function backup() {
    try {
      var data = {}; appKeys().forEach(function (k) { data[k] = localStorage.getItem(k); });
      S.ops = S.ops.filter(function (o) { if (o.t === "kv" && o.u === S.me) { delete ids[o.id]; return false; } return true; });
      return !!write("kv", { data: data });
    } catch (e) { return false; }
  }
  function restore() {
    var l = ops("kv").filter(function (o) { return o.u === S.me; }).pop(); if (!l) return false;
    try { Object.keys(l.d.data).forEach(function (k) { if (k.indexOf("afc:") !== 0) localStorage.setItem(k, l.d.data[k]); }); } catch (e) { return false; }
    return true;
  }

  /* ── UI helpers + account panel ── */
  function h(tag, a, kids) {
    var e = document.createElement(tag);
    for (var k in (a || {})) {
      var v = a[k]; if (v === false || v == null) continue;
      if (k === "class") e.className = v; else if (k === "text") e.textContent = v;
      else if (k.slice(0, 2) === "on") e.addEventListener(k.slice(2), v); else e.setAttribute(k, v === true ? "" : v);
    }
    (kids || []).forEach(function (c) { if (c != null && c !== false) e.appendChild(typeof c === "string" ? document.createTextNode(c) : c); });
    return e;
  }
  var toastEl = null, toastT = null;
  function toast(m) {
    if (!document.body) return;
    if (!toastEl) { toastEl = h("div", { class: "afc-toast" }); document.body.appendChild(toastEl); }
    toastEl.textContent = m; toastEl.style.display = "block"; clearTimeout(toastT); toastT = setTimeout(function () { toastEl.style.display = "none"; }, 2600);
  }
  var css = ".afc-toast{position:fixed;left:16px;right:16px;bottom:84px;z-index:99;background:#1e2559;color:#fff;padding:12px;border-radius:12px;text-align:center}" +
    ".afc-ov{position:fixed;inset:0;z-index:50;background:rgba(3,5,20,.8);display:flex;align-items:center;justify-content:center;padding:16px}" +
    ".afc-box{background:#141838;color:#eee;border-radius:20px;padding:18px;width:100%;max-width:420px;max-height:90%;overflow:auto;display:flex;flex-direction:column;gap:8px}" +
    ".afc-box input{user-select:text;-webkit-user-select:text;width:100%;box-sizing:border-box;padding:12px;border-radius:10px;border:1px solid #39407a;background:#090e2b;color:#fff;font:inherit}" +
    ".afc-box button{padding:12px;border:0;border-radius:10px;background:#6d4aff;color:#fff;font:inherit;font-weight:700}.afc-box button.alt{background:#2a3063}" +
    ".afc-box h3,.afc-box h4,.afc-box p{margin:2px 0}.afc-fab{position:fixed;bottom:16px;left:16px;z-index:40;width:48px;height:48px;border-radius:50%;border:0;background:#6d4aff;color:#fff;font-size:22px}";
  document.head.appendChild(h("style", { text: css }));

  function account(box, redraw) {
    function run(p) { p.then(redraw, function (e) { toast(e.message); }); }
    if (!S.me) {
      var u = h("input", { placeholder: L("اسم المستخدم", "Username"), autocapitalize: "off", maxlength: "20" }), p = h("input", { type: "password", placeholder: L("كلمة المرور", "Password") });
      [u, p, h("button", { text: L("تسجيل الدخول", "Sign in"), onclick: function () { run(login(u.value, p.value)); } }),
        h("button", { class: "alt", text: L("إنشاء حساب", "Create account"), onclick: function () { run(register(u.value, p.value)); } })].forEach(function (x) { box.appendChild(x); });
      return;
    }
    box.appendChild(h("p", { text: "@" + S.me }));
    box.appendChild(h("button", { class: "alt", text: L("تسجيل الخروج", "Sign out"), onclick: function () { logout(); redraw(); } }));
    box.appendChild(h("h4", { text: L("الخادم السحابي (اختياري)", "Cloud server (optional)") }));
    if (S.server && S.tokens[S.me]) {
      box.appendChild(h("p", { text: S.server }));
      box.appendChild(h("p", { text: (status || "") + " · " + L("بانتظار الرفع: ", "Pending: ") + pending().length }));
      box.appendChild(h("button", { text: L("مزامنة الآن", "Sync now"), onclick: function () { sync().then(redraw); } }));
      box.appendChild(h("button", { class: "alt", text: L("قطع الاتصال", "Disconnect"), onclick: function () { disconnect(); redraw(); } }));
    } else {
      var url = h("input", { placeholder: "https://your-server.example", dir: "ltr" }); url.value = S.server;
      var pw = h("input", { type: "password", placeholder: L("كلمة مرور حسابك", "Your account password") });
      box.appendChild(url); box.appendChild(pw);
      var b = h("button", { text: L("اتصال ومزامنة", "Connect & sync"), onclick: function () { b.disabled = true; connect(url.value, pw.value).then(redraw, function (e) { b.disabled = false; toast(e.message); }); } });
      box.appendChild(b);
      box.appendChild(h("p", { text: L("البيانات محفوظة على جهازك. كود الخادم موجود في مجلد server بالمستودع.", "Data is stored on this device. Server code is in the repo's server folder.") }));
    }
  }
  var panelEl = null;
  function panel(opt) {
    opt = opt || {};
    if (panelEl) panelEl.remove();
    var box = h("div", { class: "afc-box" }), ov = panelEl = h("div", { class: "afc-ov" }, [box]);
    ov.addEventListener("pointerdown", function (e) { e.stopPropagation(); });
    function draw() {
      box.textContent = "";
      box.appendChild(h("h3", { text: opt.scores ? L("الحساب والمتصدرون", "Account & leaderboard") : L("الحساب والمزامنة", "Account & sync") }));
      account(box, draw);
      if (opt.scores) {
        var l = leaderboard();
        box.appendChild(h("h4", { text: L("لوحة الصدارة", "Leaderboard") }));
        if (!l.length) box.appendChild(h("p", { text: L("لا توجد نتائج بعد", "No scores yet") }));
        l.forEach(function (o, i) { box.appendChild(h("p", { text: (i + 1) + ". @" + o.u + " — " + o.d.value })); });
      } else if (S.me) {
        box.appendChild(h("button", { text: L("حفظ نسخة من بيانات التطبيق", "Back up app data"), onclick: function () { if (backup()) toast(L("تم الحفظ", "Saved")); draw(); } }));
        box.appendChild(h("button", { class: "alt", text: L("استعادة آخر نسخة", "Restore last backup"), onclick: function () { if (restore()) location.reload(); else toast(L("لا توجد نسخة", "No backup")); } }));
      }
      box.appendChild(h("button", { class: "alt", text: L("إغلاق", "Close"), onclick: function () { ov.remove(); panelEl = null; } }));
    }
    draw(); document.body.appendChild(ov);
  }
  var tag = document.currentScript;
  if (tag && tag.getAttribute("data-fab")) document.addEventListener("DOMContentLoaded", function () { document.body.appendChild(h("button", { class: "afc-fab", text: "☁", "aria-label": "cloud", onclick: function () { panel(); } })); });

  window.Cloud = {
    L: L, h: h, toast: toast, me: function () { return S.me; }, register: register, login: login, logout: logout,
    write: write, ops: ops, items: items, get: function (id) { return ids[id]; }, profile: profile, people: people, likes: likes, comments: comments,
    isFollowing: isFollowing, follows: follows, alerts: alerts, score: score, leaderboard: leaderboard, putMedia: putMedia, mediaURL: mediaURL,
    connect: connect, disconnect: disconnect, sync: sync, backup: backup, restore: restore, account: account, panel: panel,
    on: function (f) { subs.push(f); }
  };
})();
''';

const String kServerJs = r'''
'use strict';
// Zero-dependency backend (Node 18+): auth, sync API, media storage. Run: node server.js
const http = require('http'), fs = require('fs'), path = require('path'), crypto = require('crypto');
const DIR = process.env.DATA_DIR || path.join(__dirname, 'data');
const MEDIA = path.join(DIR, 'media'), FILE = path.join(DIR, 'db.json');
fs.mkdirSync(MEDIA, { recursive: true });
let db = { users: {}, tokens: {}, ops: [], media: {}, seq: 0 };
if (fs.existsSync(FILE)) db = JSON.parse(fs.readFileSync(FILE, 'utf8'));
const ids = new Map(db.ops.map(o => [o.id, o]));
const save = () => { fs.writeFileSync(FILE + '.tmp', JSON.stringify(db)); fs.renameSync(FILE + '.tmp', FILE); };
const sha = s => crypto.createHash('sha256').update(s).digest('hex');
const scrypt = (p, salt) => crypto.scryptSync(p, salt, 32).toString('hex');
const TYPES = ['profile', 'post', 'del', 'like', 'comment', 'follow', 'score', 'kv', 'product', 'order', 'ostat'];
const MIME = ['image/jpeg', 'image/png', 'image/webp', 'image/gif', 'video/mp4', 'video/webm', 'video/quicktime', 'video/3gpp'];
const hits = new Map();
setInterval(() => hits.clear(), 60000).unref();

function send(res, code, obj) {
  res.writeHead(code, { 'Content-Type': 'application/json; charset=utf-8' });
  res.end(JSON.stringify(obj));
}
function body(req, limit) {
  return new Promise((resolve, reject) => {
    const chunks = []; let n = 0;
    req.on('data', c => { n += c.length; if (n > limit) { reject(Object.assign(new Error('too large'), { code: 413 })); req.destroy(); } else chunks.push(c); });
    req.on('end', () => resolve(Buffer.concat(chunks)));
    req.on('error', reject);
  });
}
const json = async (req, limit = 1048576) => {
  try { return JSON.parse((await body(req, limit)).toString() || '{}') || {}; }
  catch (e) { throw Object.assign(new Error(e.code === 413 ? 'too large' : 'bad json'), { code: e.code === 413 ? 413 : 400 }); }
};
function auth(req) {
  const t = (req.headers.authorization || '').replace(/^Bearer /, '');
  return t ? db.tokens[sha(t)] : undefined;
}
function issue(u) { const t = crypto.randomBytes(24).toString('hex'); db.tokens[sha(t)] = u; save(); return t; }
function valid(o, u) {
  if (!o || typeof o.id !== 'string' || !/^[a-z0-9]{8,40}$/.test(o.id) || !TYPES.includes(o.t)) return false;
  if (!o.d || typeof o.d !== 'object' || Array.isArray(o.d) || !Number.isFinite(o.ts)) return false;
  if (JSON.stringify(o.d).length > (o.t === 'kv' ? 800000 : 20000)) return false;
  if (o.t === 'del') { const x = ids.get(o.d.ref); return !!x && x.u === u; }
  if (o.t === 'score') return Number.isFinite(o.d.value) && o.d.value >= 0;
  return true;
}
const visible = (o, u) => o.t === 'kv' ? o.u === u : (o.t === 'order' || o.t === 'ostat') ? (o.u === u || o.d.to === u) : true;

async function handle(req, res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Headers', 'Authorization, Content-Type, Range');
  res.setHeader('Access-Control-Allow-Methods', 'GET, POST, PUT, OPTIONS');
  res.setHeader('X-Content-Type-Options', 'nosniff');
  if (req.method === 'OPTIONS') { res.writeHead(204); return res.end(); }
  const url = new URL(req.url, 'http://x'), p = url.pathname;
  if (p === '/api/health') return send(res, 200, { ok: true });
  if (req.method === 'POST' && (p === '/api/auth/register' || p === '/api/auth/login')) {
    const ip = req.socket.remoteAddress;
    hits.set(ip, (hits.get(ip) || 0) + 1);
    if (hits.get(ip) > 30) return send(res, 429, { error: 'too many attempts' });
    const b = await json(req), u = String(b.u || ''), pw = String(b.p || '');
    if (!/^[a-z0-9_.]{3,20}$/.test(u) || pw.length < 6 || pw.length > 200) return send(res, 400, { error: 'invalid username or password' });
    const x = Object.prototype.hasOwnProperty.call(db.users, u) ? db.users[u] : null;
    if (p.endsWith('register')) {
      if (x) return send(res, 409, { error: 'username taken' });
      const salt = crypto.randomBytes(16).toString('hex');
      db.users[u] = { salt, hash: scrypt(pw, salt) };
      return send(res, 200, { token: issue(u) });
    }
    if (!x) return send(res, 404, { error: 'unknown user' });
    if (!crypto.timingSafeEqual(Buffer.from(x.hash), Buffer.from(scrypt(pw, x.salt)))) return send(res, 401, { error: 'wrong password or username taken' });
    return send(res, 200, { token: issue(u) });
  }
  const m = p.match(/^\/api\/media\/([a-z0-9]{8,40})$/);
  if (m && req.method === 'GET') {
    const meta = db.media[m[1]], f = path.join(MEDIA, m[1]);
    if (!meta || !fs.existsSync(f)) return send(res, 404, { error: 'not found' });
    const size = fs.statSync(f).size, r = /^bytes=(\d*)-(\d*)$/.exec(req.headers.range || '');
    let start = 0, end = size - 1, code = 200;
    if (r && (r[1] || r[2])) {
      if (r[1]) { start = +r[1]; if (r[2]) end = Math.min(+r[2], end); } else start = Math.max(0, size - +r[2]);
      if (start > end) { res.writeHead(416, { 'Content-Range': 'bytes */' + size }); return res.end(); }
      code = 206; res.setHeader('Content-Range', `bytes ${start}-${end}/${size}`);
    }
    res.writeHead(code, { 'Content-Type': meta.type, 'Content-Length': end - start + 1, 'Accept-Ranges': 'bytes' });
    return fs.createReadStream(f, { start, end }).pipe(res);
  }
  const u = auth(req);
  if (!u) return send(res, 401, { error: 'unauthorized' });
  if (m && req.method === 'PUT') {
    const type = String(req.headers['content-type'] || '').split(';')[0];
    if (!MIME.includes(type)) return send(res, 415, { error: 'unsupported media type' });
    if (db.media[m[1]] && db.media[m[1]].u !== u) return send(res, 403, { error: 'forbidden' });
    fs.writeFileSync(path.join(MEDIA, m[1]), await body(req, 26 * 1048576));
    db.media[m[1]] = { u, type }; save();
    return send(res, 200, { ok: true });
  }
  if (p === '/api/sync' && req.method === 'POST') {
    const b = await json(req, 2 * 1048576), accepted = [], rejected = [];
    for (const o of (Array.isArray(b.ops) ? b.ops.slice(0, 100) : [])) {
      const old = o && ids.get(o.id);
      if (old) { (old.u === u ? accepted : rejected).push(o.id); continue; }
      if (!valid(o, u)) { if (o && o.id) rejected.push(o.id); continue; }
      if (o.t === 'kv') db.ops = db.ops.filter(x => !(x.t === 'kv' && x.u === u && ids.delete(x.id)));
      const n = { id: o.id, t: o.t, u, ts: o.ts, d: o.d, seq: ++db.seq };
      db.ops.push(n); ids.set(n.id, n); accepted.push(n.id);
    }
    save();
    return send(res, 200, { accepted, rejected });
  }
  if (p === '/api/sync' && req.method === 'GET') {
    const since = Number(url.searchParams.get('since')) || 0;
    const list = db.ops.filter(o => o.seq > since && visible(o, u)), page = list.slice(0, 200), more = list.length > page.length;
    return send(res, 200, { ops: page.map(({ seq, ...o }) => o), seq: more ? page[page.length - 1].seq : db.seq, more });
  }
  send(res, 404, { error: 'not found' });
}
const server = http.createServer((req, res) => handle(req, res).catch(e => {
  console.error(e.message);
  if (!res.headersSent) send(res, e.code >= 400 && e.code < 500 ? e.code : 500, { error: e.code ? e.message : 'server error' });
}));
if (require.main === module) { const port = process.env.PORT || 8787; server.listen(port, () => console.log('API on :' + port)); }
module.exports = server;
''';

const String kServerTest = r'''
'use strict';
const assert = require('assert'), fs = require('fs'), os = require('os'), path = require('path');
process.env.DATA_DIR = fs.mkdtempSync(path.join(os.tmpdir(), 'afs-'));
const server = require('./server');
server.listen(0, async () => {
  const base = 'http://127.0.0.1:' + server.address().port;
  const call = async (p, o = {}) => { const r = await fetch(base + p, o); return [r.status, await r.json()]; };
  const post = (p, b, t) => call(p, { method: 'POST', headers: t ? { authorization: 'Bearer ' + t } : {}, body: JSON.stringify(b) });
  try {
    const [, a] = await post('/api/auth/register', { u: 'alice', p: 'secret1' });
    const [, b] = await post('/api/auth/register', { u: 'bob', p: 'secret2' });
    assert.strictEqual((await post('/api/sync', { ops: [] }))[0], 401);
    const [, s] = await post('/api/sync', { ops: [{ id: 'post000001', t: 'post', ts: 1, d: { text: 'hi' } }, { id: 'kv00000001', t: 'kv', ts: 2, d: { data: {} } }] }, a.token);
    assert.strictEqual(s.accepted.length, 2);
    const [, x] = await post('/api/sync', { ops: [{ id: 'del0000001', t: 'del', ts: 3, d: { ref: 'post000001' } }] }, b.token);
    assert.deepStrictEqual(x.rejected, ['del0000001']);
    const [, g] = await call('/api/sync?since=0', { headers: { authorization: 'Bearer ' + b.token } });
    assert.deepStrictEqual(g.ops.map(o => o.id), ['post000001']);
    assert.strictEqual((await call('/api/media/media00001', { method: 'PUT', headers: { authorization: 'Bearer ' + a.token, 'content-type': 'image/png' }, body: 'abcdef' }))[0], 200);
    const r = await fetch(base + '/api/media/media00001', { headers: { range: 'bytes=1-3' } });
    assert.strictEqual(r.status, 206); assert.strictEqual(await r.text(), 'bcd');
    console.log('server tests passed'); process.exit(0);
  } catch (e) { console.error(e); process.exit(1); }
});
''';

const String kServerPkg = r'''
{ "name": "app-backend", "private": true, "scripts": { "start": "node server.js", "test": "node test.js" }, "engines": { "node": ">=18" } }
''';

const String kServerDocker = r'''
FROM node:20-alpine
WORKDIR /app
COPY server.js package.json ./
ENV DATA_DIR=/data
VOLUME /data
EXPOSE 8787
CMD ["node", "server.js"]
''';

const String kServerReadme = r'''
# Backend

`npm test` ثم `npm start` (المنفذ 8787، البيانات في `data/`). أو `docker build -t api . && docker run -p 8787:8787 -v apidata:/data api`.
انشره خلف HTTPS على أي استضافة تدعم Node مع قرص دائم، ثم ضع الرابط في التطبيق: الحساب ← الخادم السحابي.

| Method | Path | |
|---|---|---|
| GET | /api/health | |
| POST | /api/auth/register · /api/auth/login | `{u,p}` → `{token}` |
| POST | /api/sync | `{ops:[...]}` (Bearer) |
| GET | /api/sync?since=N | (Bearer) |
| PUT / GET | /api/media/{id} | رفع (Bearer) / قراءة |
''';

