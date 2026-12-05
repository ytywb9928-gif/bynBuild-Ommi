// قوالب الشبكة الاجتماعية (فيديو/صور) والمتجر.

const String kSocialHtml = r'''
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
<header id="top"></header>
<main id="view"></main>
<nav id="tabs"></nav>
<script src="backend.js"></script>
<script src="app.js"></script>
</body>
</html>
''';

const String kSocialCss = r'''
:root{--accent:__COLOR__;--bg:#0b0d1c;--card:#151934;--text:#f1f2fb;--muted:#9aa0c6;--line:#2a2f59;color-scheme:dark}
[data-theme="light"]{--bg:#f4f5fb;--card:#fff;--text:#15183a;--muted:#666c92;--line:#dfe2f1;color-scheme:light}
*{box-sizing:border-box;-webkit-tap-highlight-color:transparent}
html,body{margin:0;height:100%;background:var(--bg);color:var(--text);font-family:system-ui,"Noto Sans Arabic",sans-serif}
body{display:flex;flex-direction:column;max-width:640px;margin:0 auto}
#top{padding:calc(env(safe-area-inset-top) + 12px) 16px 10px;background:var(--accent);color:#fff;font-weight:800;font-size:19px}
#view{flex:1;overflow-y:auto;padding:12px}
#view.snap{padding:0;scroll-snap-type:y mandatory;background:#000}
#tabs{display:flex;background:var(--card);border-top:1px solid var(--line);padding-bottom:env(safe-area-inset-bottom)}
#tabs:empty,.hidden{display:none}
#tabs button{flex:1;background:none;border:0;color:var(--muted);font:inherit;font-size:11px;padding:8px 2px}
#tabs button i{display:block;font-style:normal;font-size:20px}
#tabs button.on{color:var(--accent);font-weight:700}
.card{background:var(--card);border:1px solid var(--line);border-radius:16px;padding:12px;margin-bottom:12px;display:flex;flex-direction:column;gap:8px}
.card p{margin:0;white-space:pre-wrap;word-break:break-word}
.media{width:100%;max-height:70vh;object-fit:contain;border-radius:12px;background:#000}
.reel{height:100%;scroll-snap-align:start;position:relative;display:flex;align-items:center;justify-content:center;color:#fff}
.reel .media{height:100%;max-height:100%;border-radius:0}
.reel .info{position:absolute;bottom:0;left:0;right:0;padding:16px;background:linear-gradient(transparent,rgba(0,0,0,.85));display:flex;flex-direction:column;gap:8px}
.reel p{margin:0;white-space:pre-wrap;word-break:break-word}
.reel .big{font-size:24px;padding:24px;text-align:center}
.row{display:flex;gap:8px;align-items:center;flex-wrap:wrap}.grow{flex:1;min-width:0}
.btn{background:var(--accent);color:#fff;border:0;border-radius:12px;padding:10px 14px;font:inherit;font-weight:700}
.btn.alt{background:rgba(125,130,180,.25);color:inherit}
.btn:disabled{opacity:.5}
.link{background:none;border:0;color:inherit;font:inherit;font-weight:800;padding:0}
input,textarea,select{width:100%;padding:12px;border-radius:12px;border:1px solid var(--line);background:var(--card);color:var(--text);font:inherit}
.muted{color:var(--muted);font-size:13px}
.empty{text-align:center;color:var(--muted);padding:48px 16px;width:100%;align-self:center}
.grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(140px,1fr));gap:10px}
.grid .media{aspect-ratio:1;object-fit:cover}
.stats{display:flex;justify-content:space-around;text-align:center}
.stats b{display:block;font-size:20px}
''';

const String kSocialJs = r'''
"use strict";
/* Social (short video / photo feed) and Store, built on the Cloud layer */
(function () {
  var CFG = __CFG__, C = window.Cloud, L = C.L, h = C.h, store = CFG.mode === "store";
  var view = document.getElementById("view"), tabs = document.getElementById("tabs"), top = document.getElementById("top");
  var tab = "home", arg = null, q = "", onlyFollow = false, limit = 10, obs = null, muted = true, cart = {}, draft = false;
  try { cart = JSON.parse(localStorage.getItem("app:" + CFG.id + ":cart") || "{}"); } catch (e) {}
  function saveCart() { try { localStorage.setItem("app:" + CFG.id + ":cart", JSON.stringify(cart)); } catch (e) {} }
  var theme = "dark"; try { theme = localStorage.getItem("app:" + CFG.id + ":theme") || "dark"; } catch (e) {}
  document.documentElement.setAttribute("data-theme", theme);

  function btn(text, fn, cls) { return h("button", { class: cls || "btn", text: text, onclick: fn }); }
  function empty(t, action) { return h("div", { class: "empty" }, [h("p", { text: t }), action]); }
  function when(ts) { return new Date(ts).toLocaleDateString(CFG.lang === "ar" ? "ar" : "en"); }
  function who(u) { return h("button", { class: "link", text: "@" + u, onclick: function () { go("user", u); } }); }
  function media(d, auto) {
    if (!d.media) return null;
    var video = (d.mt || "").indexOf("video") === 0;
    var el = h(video ? "video" : "img", { class: "media", playsinline: video, loop: video, controls: video && !auto, preload: video ? "metadata" : false, alt: d.text || d.title || "" });
    if (video) el.muted = muted;
    C.mediaURL(d.media).then(function (u) { if (u) el.src = u; });
    el.addEventListener("error", function () { if (el.src) el.replaceWith(h("p", { class: "muted", text: L("تعذّر تحميل الوسائط", "Media unavailable") })); });
    if (video && auto) {
      el.addEventListener("click", function () { muted = !muted; el.muted = muted; el.play().catch(function () {}); });
      if (obs) obs.observe(el);
    }
    return el;
  }
  function actions(p, box) {
    var mine = C.me(), n = C.likes(p.id), liked = n.some(function (o) { return o.u === mine; });
    var like = btn((liked ? "❤️ " : "🤍 ") + n.length, function () {
      if (!C.write("like", { pid: p.id, on: !liked })) return;
      liked = !liked; like.textContent = (liked ? "❤️ " : "🤍 ") + C.likes(p.id).length;
    }, "btn alt");
    return h("div", { class: "row" }, [like, btn("💬 " + C.comments(p.id).length, function () { go("post", p.id); }, "btn alt"),
      p.u === mine ? btn("🗑", function (e) { var b = e.currentTarget; if (b.dataset.sure) { C.write("del", { ref: p.id }); render(); } else { b.dataset.sure = 1; b.textContent = L("تأكيد الحذف", "Confirm delete"); } }, "btn alt") : null]);
  }
  function postCard(p) { return h("article", { class: "card" }, [h("div", { class: "row" }, [who(p.u), h("span", { class: "muted", text: when(p.ts) })]), media(p.d), p.d.text ? h("p", { text: p.d.text }) : null, actions(p)]); }
  function reel(p) {
    return h("article", { class: "reel" }, [p.d.media ? media(p.d, true) : h("p", { class: "big", text: p.d.text }),
      h("div", { class: "info" }, [who(p.u), p.d.media && p.d.text ? h("p", { text: p.d.text }) : null, actions(p)])]);
  }
  function more(list, draw, into) {
    list.slice(0, limit).forEach(function (x) { into.appendChild(draw(x)); });
    if (list.length > limit) into.appendChild(btn(L("المزيد", "More"), function () { limit += 10; render(); }));
  }
  function productCard(p) {
    var mine = p.u === C.me();
    return h("article", { class: "card" }, [media(p.d), h("b", { text: p.d.title }), h("span", { text: p.d.price + " " + (p.d.cur || "") }), h("span", { class: "muted", text: p.d.cat || "" }), p.d.text ? h("p", { class: "muted", text: p.d.text }) : null, who(p.u),
      mine ? btn(L("حذف", "Delete"), function () { C.write("del", { ref: p.id }); delete cart[p.id]; saveCart(); render(); }, "btn alt")
        : btn(L("أضف للسلة", "Add to cart"), function () { cart[p.id] = (cart[p.id] || 0) + 1; saveCart(); C.toast(L("أضيف للسلة", "Added")); })]);
  }

  var V = {};
  V.home = function () {
    var list = C.items(store ? "product" : "post");
    if (!list.length) return view.appendChild(empty(store ? L("لا توجد منتجات بعد", "No products yet") : L("لا توجد منشورات بعد", "No posts yet"), btn(L("انشر الأول", "Publish the first"), function () { go("publish"); })));
    if (store) { var g = h("div", { class: "grid" }); view.appendChild(g); return more(list, productCard, g); }
    if (CFG.video) {
      view.className = "snap";
      obs = new IntersectionObserver(function (es) { es.forEach(function (e) { if (e.isIntersecting) { e.target.muted = muted; e.target.play().catch(function () {}); } else e.target.pause(); }); }, { threshold: 0.6 });
      return more(list, reel, view);
    }
    view.appendChild(h("div", { class: "row card" }, [btn(L("الكل", "All"), function () { onlyFollow = false; render(); }, onlyFollow ? "btn alt" : "btn"), btn(L("أتابعهم", "Following"), function () { onlyFollow = true; render(); }, onlyFollow ? "btn" : "btn alt")]));
    if (onlyFollow) list = list.filter(function (p) { return C.isFollowing(C.me(), p.u); });
    if (!list.length) return view.appendChild(empty(L("تابع حسابات لتظهر منشوراتها", "Follow people to see their posts")));
    more(list, postCard, view);
  };
  V.explore = function () {
    var out = h("div"), inp = h("input", { type: "search", placeholder: L("ابحث…", "Search…") }); inp.value = q;
    function draw() {
      out.textContent = "";
      var s = q.trim().toLowerCase();
      var list = C.items(store ? "product" : "post").filter(function (p) { return !s || ((p.d.title || "") + " " + (p.d.text || "") + " " + (p.d.cat || "") + " @" + p.u).toLowerCase().indexOf(s) >= 0; });
      var tags = {};
      C.items(store ? "product" : "post").forEach(function (p) { if (store) { if (p.d.cat) tags[p.d.cat] = 1; } else ((p.d.text || "").match(/#[^\s#]+/g) || []).forEach(function (t) { tags[t] = 1; }); });
      out.appendChild(h("div", { class: "row card" }, Object.keys(tags).slice(0, 20).map(function (t) { return btn(t, function () { q = inp.value = t; draw(); }, "btn alt"); }).concat(Object.keys(tags).length ? [] : [h("span", { class: "muted", text: L("لا توجد وسوم بعد", "No tags yet") })])));
      C.people().filter(function (u) { return u !== C.me() && (!s || u.indexOf(s.replace("@", "")) >= 0); }).slice(0, 10).forEach(function (u) { out.appendChild(h("div", { class: "card row" }, [h("div", { class: "grow" }, [who(u)]), followBtn(u)])); });
      if (!list.length) out.appendChild(empty(L("لا توجد نتائج", "No results")));
      list.slice(0, 30).forEach(function (p) { out.appendChild(store ? productCard(p) : postCard(p)); });
    }
    inp.addEventListener("input", function () { q = inp.value; draw(); });
    view.appendChild(inp); view.appendChild(h("p")); view.appendChild(out); draw();
  };
  function followBtn(u) {
    var on = C.isFollowing(C.me(), u);
    return btn(on ? L("إلغاء المتابعة", "Unfollow") : L("متابعة", "Follow"), function () { if (C.write("follow", { to: u, on: !on })) render(); }, on ? "btn alt" : "btn");
  }
  function shrink(file, filter) {
    return new Promise(function (res, rej) {
      var img = new Image(), u = URL.createObjectURL(file);
      img.onload = function () {
        var k = Math.min(1, 1280 / Math.max(img.width, img.height)), c = document.createElement("canvas");
        c.width = Math.round(img.width * k); c.height = Math.round(img.height * k);
        var x = c.getContext("2d"); x.filter = filter || "none"; x.drawImage(img, 0, 0, c.width, c.height);
        URL.revokeObjectURL(u); c.toBlob(function (b) { b ? res(b) : rej(new Error("image")); }, "image/jpeg", 0.85);
      };
      img.onerror = function () { URL.revokeObjectURL(u); rej(new Error(L("صورة غير مدعومة", "Unsupported image"))); };
      img.src = u;
    });
  }
  V.publish = function () {
    var file = null, filter = "none", prevURL = "";
    var title = h("input", { placeholder: L("اسم المنتج", "Product name"), maxlength: "80" }), price = h("input", { type: "number", min: "0", step: "any", placeholder: L("السعر", "Price") }), cat = h("input", { placeholder: L("التصنيف", "Category"), maxlength: "30" });
    var text = h("textarea", { rows: "4", maxlength: "1000", placeholder: store ? L("الوصف", "Description") : L("اكتب وصفًا… #وسم", "Write a caption… #tag") });
    var pick = h("input", { type: "file", accept: store ? "image/*" : "image/*,video/*" }), prev = h("div"), filters = h("div", { class: "row" });
    pick.addEventListener("change", function () {
      file = pick.files[0] || null; filter = "none"; prev.textContent = ""; filters.textContent = ""; if (prevURL) URL.revokeObjectURL(prevURL); if (!file) return;
      var video = file.type.indexOf("video") === 0; prevURL = URL.createObjectURL(file);
      var el = h(video ? "video" : "img", { class: "media", controls: video }); el.src = prevURL; prev.appendChild(el);
      if (!video) [["none", L("أصلي", "Original")], ["grayscale(1)", L("رمادي", "Mono")], ["sepia(.7)", L("دافئ", "Warm")], ["saturate(1.6) contrast(1.1)", L("زاهي", "Vivid")]].forEach(function (f) { filters.appendChild(btn(f[1], function () { filter = f[0]; el.style.filter = f[0]; }, "btn alt")); });
    });
    var send = btn(L("نشر", "Publish"), function () {
      var t = text.value.trim(), video = file && file.type.indexOf("video") === 0;
      if (store && (!title.value.trim() || !(+price.value > 0))) return C.toast(L("أدخل الاسم وسعرًا صحيحًا", "Enter a name and a valid price"));
      if (!store && !t && !file) return C.toast(L("أضف نصًا أو وسائط", "Add text or media"));
      send.disabled = true;
      var job = !file ? Promise.resolve(null) : (video ? Promise.resolve(file) : shrink(file, filter)).then(function (b) { return C.putMedia(b).then(function (id) { return { media: id, mt: b.type }; }); });
      job.then(function (m) {
        var d = Object.assign({ text: t }, m || {});
        if (store) Object.assign(d, { title: title.value.trim(), price: +price.value, cat: cat.value.trim() });
        if (C.write(store ? "product" : "post", d)) go("home"); else send.disabled = false;
      }).catch(function (e) { send.disabled = false; C.toast(e.message); });
    });
    view.appendChild(h("div", { class: "card" }, (store ? [title, price, cat] : []).concat([pick, prev, filters, text, send])));
  };
  V.cart = function () {
    var by = {};
    Object.keys(cart).forEach(function (id) { var p = C.items("product").filter(function (x) { return x.id === id; })[0]; if (!p) { delete cart[id]; return; } (by[p.u] = by[p.u] || []).push(p); });
    if (!Object.keys(by).length) view.appendChild(empty(L("السلة فارغة", "Cart is empty")));
    Object.keys(by).forEach(function (seller) {
      var total = 0, rows = by[seller].map(function (p) {
        total += p.d.price * cart[p.id];
        return h("div", { class: "row" }, [h("span", { class: "grow", text: p.d.title + " × " + cart[p.id] }), btn("−", function () { if (--cart[p.id] <= 0) delete cart[p.id]; saveCart(); render(); }, "btn alt"), btn("+", function () { cart[p.id]++; saveCart(); render(); }, "btn alt")]);
      });
      var note = h("input", { placeholder: L("ملاحظة / طريقة التواصل", "Note / contact info"), maxlength: "300" });
      view.appendChild(h("div", { class: "card" }, [who(seller)].concat(rows, [h("b", { text: L("المجموع: ", "Total: ") + total.toFixed(2) }), note,
        btn(L("إرسال الطلب (الدفع عند الاستلام)", "Place order (cash on delivery)"), function () {
          if (!C.write("order", { to: seller, total: total, note: note.value.trim(), items: by[seller].map(function (p) { return { title: p.d.title, qty: cart[p.id], price: p.d.price }; }) })) return;
          by[seller].forEach(function (p) { delete cart[p.id]; }); saveCart(); C.toast(L("حُفظ الطلب", "Order saved")); render();
        })])));
    });
    C.items("order").filter(function (o) { return o.u === C.me() || o.d.to === C.me(); }).forEach(function (o) {
      var st = C.ops("ostat").filter(function (s) { return s.d.oid === o.id && s.u === o.d.to; }).pop();
      view.appendChild(h("div", { class: "card" }, [h("b", { text: (o.u === C.me() ? L("طلبي من @", "My order from @") + o.d.to : L("طلب من @", "Order from @") + o.u) }),
        h("p", { text: (o.d.items || []).map(function (i) { return i.title + " × " + i.qty; }).join("\n") }), h("span", { text: String(o.d.total) + (o.d.note ? " · " + o.d.note : "") }),
        h("span", { class: "muted", text: st ? L("تم التسليم ✓", "Delivered ✓") : L("قيد الانتظار", "Pending") }),
        o.d.to === C.me() && !st ? btn(L("تم التسليم", "Mark delivered"), function () { C.write("ostat", { oid: o.id, to: o.u }); render(); }) : null]));
    });
  };
  V.alerts = function () {
    var list = C.alerts(); try { localStorage.setItem("app:" + CFG.id + ":seen:" + C.me(), Date.now()); } catch (e) {}
    if (!list.length) return view.appendChild(empty(L("لا توجد إشعارات", "No notifications")));
    var names = { like: L("أعجبه منشورك", "liked your post"), comment: L("علّق على منشورك", "commented on your post"), follow: L("بدأ بمتابعتك", "followed you"), order: L("أرسل طلبًا", "sent an order"), ostat: L("حدّث حالة طلبك", "updated your order") };
    more(list, function (o) { return h("div", { class: "card" }, [h("div", { class: "row" }, [who(o.u), h("span", { text: names[o.t] })]), h("span", { class: "muted", text: when(o.ts) })]); }, view);
  };
  V.post = function () {
    var p = C.get(arg); if (!p) return go("home");
    view.appendChild(postCard(p));
    C.comments(p.id).forEach(function (c) { view.appendChild(h("div", { class: "card" }, [who(c.u), h("p", { text: c.d.text })])); });
    var inp = h("input", { placeholder: L("اكتب تعليقًا", "Write a comment"), maxlength: "500" });
    function add() { var t = inp.value.trim(); if (t && C.write("comment", { pid: p.id, text: t })) render(); }
    inp.addEventListener("keydown", function (e) { if (e.key === "Enter") add(); });
    view.appendChild(h("div", { class: "card" }, [inp, btn(L("إرسال", "Send"), add)]));
  };
  V.user = V.me = function () {
    var u = tab === "me" ? C.me() : arg, me = u === C.me(), pr = C.profile(u), mine = C.items(store ? "product" : "post").filter(function (p) { return p.u === u; });
    function stat(n, t) { return h("div", null, [h("b", { text: String(n) }), h("span", { class: "muted", text: t })]); }
    var card = h("div", { class: "card" }, [h("b", { text: pr.name + "  @" + u }), pr.bio ? h("p", { text: pr.bio }) : null,
      h("div", { class: "stats" }, [stat(mine.length, store ? L("منتجات", "Products") : L("منشورات", "Posts")), stat(C.follows().filter(function (f) { return f.d.to === u; }).length, L("متابعون", "Followers")), stat(C.follows().filter(function (f) { return f.u === u; }).length, L("يتابع", "Following"))])]);
    view.appendChild(card);
    if (!me) card.appendChild(followBtn(u));
    else {
      var nm = h("input", { maxlength: "40", placeholder: L("الاسم", "Name") }), bio = h("input", { maxlength: "200", placeholder: L("نبذة", "Bio") }); nm.value = pr.name; bio.value = pr.bio;
      view.appendChild(h("div", { class: "card" }, [nm, bio, btn(L("حفظ الملف", "Save profile"), function () { C.write("profile", { name: nm.value.trim() || u, bio: bio.value.trim() }); render(); }),
        btn(L("الحساب والخادم", "Account & server"), function () { C.panel({ scores: false }); }, "btn alt"),
        btn(L("تبديل المظهر", "Toggle theme"), function () { theme = theme === "dark" ? "light" : "dark"; document.documentElement.setAttribute("data-theme", theme); try { localStorage.setItem("app:" + CFG.id + ":theme", theme); } catch (e) {} }, "btn alt")]));
    }
    mine.forEach(function (p) { view.appendChild(store ? productCard(p) : postCard(p)); });
  };

  var NAV = [["home", "🏠", L("الرئيسية", "Home")], ["explore", "🔎", L("استكشف", "Explore")], ["publish", "➕", L("نشر", "Publish")]]
    .concat(store ? [["cart", "🛒", L("السلة", "Cart")]] : []).concat([["alerts", "🔔", L("إشعارات", "Alerts")], ["me", "👤", L("حسابي", "Profile")]]);
  function nav() {
    tabs.textContent = ""; if (!C.me()) return;
    var seen = 0; try { seen = +localStorage.getItem("app:" + CFG.id + ":seen:" + C.me()) || 0; } catch (e) {}
    var n = C.alerts().filter(function (o) { return o.ts > seen; }).length;
    NAV.forEach(function (x) { tabs.appendChild(h("button", { class: tab === x[0] ? "on" : "", onclick: function () { go(x[0]); } }, [h("i", { text: x[1] }), x[2] + (x[0] === "alerts" && n ? " (" + n + ")" : "")])); });
  }
  function render() {
    var y = view.scrollTop;
    if (obs) { obs.disconnect(); obs = null; }
    view.textContent = ""; view.className = ""; top.textContent = CFG.name;
    if (!C.me()) { var box = h("div", { class: "card" }, [h("p", { text: CFG.idea })]); C.account(box, function () { tab = "home"; render(); }); view.appendChild(box); }
    else { try { V[tab](); } catch (e) { console.error(e); view.appendChild(empty(L("حدث خطأ", "Something went wrong"), btn(L("الرئيسية", "Home"), function () { go("home"); }))); } }
    nav(); view.scrollTop = y;
  }
  function go(t, a) { tab = t; arg = a; limit = 10; draft = t === "publish"; view.scrollTop = 0; render(); view.scrollTop = 0; }
  var was = C.me();
  C.on(function () {
    if (C.me() !== was) { was = C.me(); tab = "home"; render(); return; }
    var typing = /INPUT|TEXTAREA/.test((document.activeElement || {}).tagName);
    if (typing || draft || tab === "post" || (CFG.video && tab === "home" && view.querySelector(".reel"))) nav(); else render();
  });
  render();
})();
''';

