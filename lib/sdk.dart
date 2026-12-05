// طبقة الحسابات والدفع المضمّنة في كل تطبيق مولّد (window.AF). تعمل محليًا بدون أي مفتاح.
import 'dart:convert';

import 'core.dart';

/// رابط العودة لتسجيل الدخول داخل التطبيق المولّد (يضاف إلى Redirect URLs في Supabase).
String authScheme(Project p) => 'afapp${p.id}';

String sdkFor(Project p) {
  final c = Session.i.appCfg;
  final cfg = {
    'id': p.id,
    'name': p.name,
    'color': p.color,
    'login': p.login,
    'pay': p.pay,
    'redirect': '${authScheme(p)}://auth',
    'sbUrl': c['sbUrl'] ?? '',
    'sbKey': c['sbKey'] ?? '',
    'fbKey': c['fbKey'] ?? '',
    'stripe': c['stripe'] ?? '',
    'codes': (c['codes'] ?? '').split(',').where((e) => e.isNotEmpty).toList(),
  };
  return kSdkJs.replaceFirst('__SDKCFG__', jsonEncode(cfg));
}

/// يضمن تحميل sdk.js قبل كود التطبيق (يشمل المشاريع القديمة عند إعادة بنائها).
String withSdkTag(String html) {
  if (html.contains('sdk.js')) return html;
  final i = html.toLowerCase().indexOf('</head>');
  const tag = '<script src="sdk.js"></script>\n';
  return i < 0 ? '$tag$html' : '${html.substring(0, i)}$tag${html.substring(i)}';
}

const String kSdkJs = r'''
"use strict";
(function () {
  var C = __SDKCFG__, K = "afsdk:" + C.id + ":";
  var AR = (document.documentElement.lang || "ar").slice(0, 2) === "ar";
  function T(a, e) { return AR ? a : e; }
  function get(k, d) { try { var v = JSON.parse(localStorage.getItem(K + k)); return v == null ? d : v; } catch (e) { return d; } }
  function set(k, v) { try { localStorage.setItem(K + k, JSON.stringify(v)); return true; } catch (e) { return false; } }
  var listeners = [];
  function emit() { var u = Auth.user(); listeners.forEach(function (f) { try { f(u); } catch (e) {} }); }
  function hex(buf) { return Array.prototype.map.call(new Uint8Array(buf), function (b) { return ("0" + b.toString(16)).slice(-2); }).join(""); }
  function sha(s) {
    if (window.crypto && crypto.subtle) return crypto.subtle.digest("SHA-256", new TextEncoder().encode(s)).then(hex);
    var h = 2166136261; for (var r = 0; r < 500; r++) for (var i = 0; i < s.length; i++) h = Math.imul(h ^ s.charCodeAt(i), 16777619);
    return Promise.resolve("f" + (h >>> 0).toString(16));
  }
  function req(url, body, headers) {
    var h = Object.assign({ "Content-Type": "application/json" }, headers || {});
    return fetch(url, { method: body ? "POST" : "GET", headers: h, body: body ? JSON.stringify(body) : undefined })
      .then(function (r) { return r.json().then(function (j) {
        if (!r.ok) throw new Error((j.error && j.error.message) || j.msg || j.error_description || ("HTTP " + r.status));
        return j;
      }); }, function () { throw new Error(T("لا يوجد اتصال بالإنترنت.", "No internet connection.")); });
  }
  var sb = !!(C.sbUrl && C.sbKey), fb = !!C.fbKey;
  function session(u) { set("user", u); close(); emit(); gate(); return u; }

  /* ── الحسابات ── */
  var Auth = {
    mode: sb ? "supabase" : (fb ? "firebase" : "local"),
    user: function () { return get("user", null); },
    onChange: function (f) { listeners.push(f); f(Auth.user()); },
    signOut: function () { set("user", null); emit(); gate(); },
    email: function (id, pass, create) {
      id = String(id || "").trim().toLowerCase();
      if (id.length < 3 || String(pass || "").length < 6) return Promise.reject(new Error(T("اكتب البريد أو اسم المستخدم وكلمة مرور من 6 أحرف على الأقل.", "Enter an email or username and a password of 6+ characters.")));
      var isMail = id.indexOf("@") > 0;
      if (isMail && sb) {
        return req(C.sbUrl + (create ? "/auth/v1/signup" : "/auth/v1/token?grant_type=password"), { email: id, password: pass }, { apikey: C.sbKey }).then(function (j) {
          if (!j.access_token) throw new Error(T("تم إنشاء الحساب. أكّد بريدك ثم سجّل الدخول.", "Account created. Confirm your email, then sign in."));
          return session({ id: j.user.id, name: id.split("@")[0], email: id, provider: "supabase", token: j.access_token });
        });
      }
      if (isMail && fb) {
        return req("https://identitytoolkit.googleapis.com/v1/accounts:" + (create ? "signUp" : "signInWithPassword") + "?key=" + encodeURIComponent(C.fbKey), { email: id, password: pass, returnSecureToken: true }).then(function (j) {
          return session({ id: j.localId, name: id.split("@")[0], email: id, provider: "firebase", token: j.idToken });
        });
      }
      var all = get("accounts", {}), a = Object.prototype.hasOwnProperty.call(all, id) ? all[id] : null;
      if (create && a) return Promise.reject(new Error(T("الحساب موجود مسبقًا.", "Account already exists.")));
      if (!create && !a) return Promise.reject(new Error(T("لا يوجد حساب بهذا الاسم. أنشئ حسابًا.", "No such account. Create one.")));
      var salt = a ? a.salt : Math.random().toString(36).slice(2);
      return sha(salt + pass).then(function (h) {
        if (a && a.hash !== h) throw new Error(T("كلمة المرور غير صحيحة.", "Wrong password."));
        if (!a) { all[id] = { salt: salt, hash: h }; if (!set("accounts", all)) throw new Error(T("تعذّر الحفظ.", "Could not save.")); }
        return session({ id: "local:" + id, name: id.split("@")[0], email: isMail ? id : "", provider: "local" });
      });
    },
    social: function (provider) {
      var web = location.protocol.indexOf("http") === 0, native = !!(window.Android && Android.open);
      if (sb && (web || native)) {
        var back = native ? C.redirect : location.href.split("#")[0];
        var url = C.sbUrl + "/auth/v1/authorize?provider=" + provider + "&redirect_to=" + encodeURIComponent(back);
        if (native) Android.open(url); else location.href = url;
        return;
      }
      localForm(provider);
    },
    _link: function (url) {
      var q = String(url).split("#")[1] || String(url).split("?")[1] || "", p = new URLSearchParams(q), tk = p.get("access_token");
      if (!tk) { say(p.get("error_description") || T("لم يكتمل تسجيل الدخول.", "Sign-in was not completed.")); return; }
      req(C.sbUrl + "/auth/v1/user", null, { apikey: C.sbKey, Authorization: "Bearer " + tk }).then(function (u) {
        var m = u.user_metadata || {};
        session({ id: u.id, name: m.full_name || m.name || u.email || "user", email: u.email || "", provider: (u.app_metadata || {}).provider || "oauth", token: tk });
      }).catch(function (e) { say(e.message); });
    }
  };

  /* ── الدفع والخطط ── */
  var Pay = {
    mode: C.pay,
    isVip: function () { return get("vip", false) === true; },
    require: function (fn) { if (Pay.isVip()) { if (fn) fn(); return true; } paywall(false); return false; },
    show: function () { paywall(false); },
    redeem: function (code) {
      return sha(String(code || "").trim().toUpperCase()).then(function (h) {
        if (C.codes.indexOf(h) < 0) throw new Error(T("كود غير صحيح.", "Invalid code."));
        set("vip", true); close(); emit(); gate(); return true;
      });
    }
  };

  /* ── الواجهة ── */
  var box = null, msg = null;
  function el(tag, text, css, on) {
    var e = document.createElement(tag); if (text) e.textContent = text; if (css) e.style.cssText = css;
    if (on) e.addEventListener("click", on); return e;
  }
  var BTN = "display:block;width:100%;box-sizing:border-box;margin:8px 0;padding:13px;border-radius:12px;border:1px solid #ccd;font:600 15px system-ui;background:#fff;color:#15183a";
  var MAIN = BTN + ";border:0;color:#fff;background:" + C.color;
  var INP = BTN + ";font-weight:400";
  function close() { if (box) box.remove(); box = null; }
  function say(m) { if (msg && box) msg.textContent = m; else { open(false); msg.textContent = m; } }
  function open(locked, title) {
    close();
    box = el("div", "", "position:fixed;inset:0;z-index:2147483000;overflow:auto;display:flex;background:rgba(10,12,35," + (locked ? "1" : ".75") + ");touch-action:auto");
    box.dir = AR ? "rtl" : "ltr";
    var card = el("div", "", "margin:auto;width:min(360px,92vw);background:#f7f8fd;color:#15183a;border-radius:22px;padding:20px;font:15px system-ui;text-align:center;user-select:text");
    card.appendChild(el("h2", title || C.name, "margin:0 0 10px;font-size:21px"));
    msg = el("div", "", "color:#b91c1c;min-height:20px;font-size:13px");
    box.appendChild(card); document.body.appendChild(box);
    ["keydown", "keyup", "pointerdown", "pointerup", "touchstart", "touchend", "click"].forEach(function (n) { box.addEventListener(n, function (e) { e.stopPropagation(); }); });
    return card;
  }
  function field(card, ph, type) { var i = el("input", "", INP); i.placeholder = ph; i.type = type || "text"; i.autocapitalize = "off"; card.appendChild(i); return i; }
  function fail(e) { msg.textContent = e.message; }
  function login(locked) {
    var c = open(locked !== false);
    c.appendChild(el("button", T("المتابعة عبر Google", "Continue with Google"), BTN, function () { Auth.social("google"); }));
    c.appendChild(el("button", T("المتابعة عبر Facebook", "Continue with Facebook"), BTN + ";background:#1877f2;color:#fff;border:0", function () { Auth.social("facebook"); }));
    var id = field(c, T("البريد أو اسم المستخدم", "Email or username")), pw = field(c, T("كلمة المرور", "Password"), "password");
    c.appendChild(el("button", T("تسجيل الدخول", "Sign in"), MAIN, function () { Auth.email(id.value, pw.value, false).catch(fail); }));
    c.appendChild(el("button", T("إنشاء حساب جديد", "Create account"), BTN, function () { Auth.email(id.value, pw.value, true).catch(fail); }));
    if (Auth.mode === "local") c.appendChild(el("small", T("الحسابات محفوظة على هذا الجهاز فقط.", "Accounts are stored on this device only."), "opacity:.7"));
    c.appendChild(msg);
    if (locked === false) c.appendChild(el("button", T("إغلاق", "Close"), BTN, close));
  }
  function localForm(provider) {
    var label = provider === "google" ? "Google" : "Facebook", locked = !Auth.user() && C.login;
    var c = open(locked, T("ملف محلي", "Local profile"));
    c.appendChild(el("p", sb ? T("دخول " + label + " يحتاج النسخة المثبتة أو رابط ويب.", label + " sign-in needs the installed app or a web link.") : T(label + " غير مربوط بعد. أنشئ ملفًا محليًا على هذا الجهاز (ليس حساب " + label + ").", label + " is not connected yet. Create a local profile on this device (not a " + label + " account)."), "font-size:13px"));
    var n = field(c, T("اسمك", "Your name"));
    c.appendChild(el("button", T("متابعة", "Continue"), MAIN, function () {
      var v = n.value.trim(); if (!v) { msg.textContent = T("اكتب اسمك.", "Enter your name."); return; }
      session({ id: "local-" + provider + ":" + v.toLowerCase(), name: v, email: "", provider: "local" });
    }));
    c.appendChild(el("button", T("رجوع", "Back"), BTN, function () { login(locked); }));
    c.appendChild(msg);
  }
  function paywall(locked) {
    var c = open(locked, T("النسخة المميزة VIP", "VIP access"));
    c.appendChild(el("p", C.pay === "paid" ? T("هذا التطبيق مدفوع.", "This is a paid app.") : T("افتح الميزات المميزة.", "Unlock premium features.")));
    if (C.stripe) c.appendChild(el("button", T("الدفع عبر Stripe", "Pay with Stripe"), MAIN, function () {
      var u = C.stripe + (C.stripe.indexOf("?") < 0 ? "?" : "&") + "client_reference_id=" + encodeURIComponent(((Auth.user() || {}).id || "guest").replace(/[^\w-]/g, "_"));
      if (window.Android && Android.open) Android.open(u); else window.open(u, "_blank");
    }));
    else c.appendChild(el("p", T("لم تُربط بوابة دفع بعد.", "No payment gateway is connected yet."), "font-size:13px"));
    var code = field(c, T("كود التفعيل", "Activation code"));
    c.appendChild(el("button", T("تفعيل", "Activate"), BTN, function () { Pay.redeem(code.value).catch(fail); }));
    c.appendChild(msg);
    if (!locked) c.appendChild(el("button", T("إغلاق", "Close"), BTN, close));
  }
  var fab = null;
  function gate() {
    if (!document.body) return;
    if (fab) { fab.remove(); fab = null; }
    if (C.login && !Auth.user()) { login(true); return; }
    if (C.pay === "paid" && !Pay.isVip()) { paywall(true); return; }
    var items = [];
    if (C.login) items.push(["👤", function () {
      var c = open(false, Auth.user().name);
      c.appendChild(el("button", T("تسجيل الخروج", "Sign out"), MAIN, function () { close(); Auth.signOut(); }));
      c.appendChild(el("button", T("إغلاق", "Close"), BTN, close));
    }]);
    if (C.pay === "subscription" && !Pay.isVip()) items.push(["⭐", function () { paywall(false); }]);
    if (!items.length) return;
    fab = el("div", "", "position:fixed;z-index:2147482000;top:calc(env(safe-area-inset-top) + 8px);inset-inline-end:8px;display:flex;gap:6px");
    items.forEach(function (it) { fab.appendChild(el("button", it[0], "width:36px;height:36px;border-radius:50%;border:0;background:rgba(255,255,255,.85);font-size:17px", it[1])); });
    document.body.appendChild(fab);
  }

  window.AF = { auth: Auth, pay: Pay, login: function () { login(false); } };
  function boot() {
    if (location.hash.indexOf("access_token=") >= 0 && sb) { var u = location.href; history.replaceState(null, "", location.pathname + location.search); gate(); Auth._link(u); return; }
    gate();
  }
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", boot); else boot();
})();
''';
