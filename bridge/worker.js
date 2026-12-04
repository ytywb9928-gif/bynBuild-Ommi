// AppForge Bridge — Cloudflare Worker
// يربط التطبيق بـ GitHub (OAuth + PKCE) وبمزوّد الذكاء الاصطناعي، دون أن يدخل المستخدم أي مفتاح.
// المتغيرات (Settings → Variables and Secrets):
//   GITHUB_CLIENT_ID, GITHUB_CLIENT_SECRET   من GitHub OAuth App
//   AI_PROVIDER = gemini | openai | anthropic        (الافتراضي gemini)
//   AI_API_KEY                                       مفتاح المزوّد (سرّي)
//   AI_MODEL (اختياري)   AI_BASE_URL (اختياري لمزوّد متوافق مع OpenAI)
//   ALLOWED_USERS (اختياري) أسماء GitHub المسموحة مفصولة بفاصلة

const CORS = {
  'access-control-allow-origin': '*',
  'access-control-allow-headers': 'authorization,content-type',
  'access-control-allow-methods': 'GET,POST,OPTIONS',
};

const json = (obj, status = 200) =>
  new Response(JSON.stringify(obj), { status, headers: { ...CORS, 'content-type': 'application/json; charset=utf-8' } });

const providerName = (env) =>
  env.AI_API_KEY ? { gemini: 'Gemini', openai: 'OpenAI', anthropic: 'Claude' }[(env.AI_PROVIDER || 'gemini').toLowerCase()] || '' : '';

async function ghUser(token) {
  const r = await fetch('https://api.github.com/user', {
    headers: { authorization: `Bearer ${token}`, 'user-agent': 'appforge-bridge', accept: 'application/vnd.github+json' },
  });
  if (!r.ok) return null;
  return (await r.json()).login || null;
}

function allowed(env, login) {
  if (!env.ALLOWED_USERS) return true;
  return env.ALLOWED_USERS.split(',').map((s) => s.trim().toLowerCase()).filter(Boolean).includes(String(login).toLowerCase());
}

async function callAI(env, system, prompt) {
  const provider = (env.AI_PROVIDER || 'gemini').toLowerCase();
  const key = env.AI_API_KEY;
  if (!key) throw new Error('AI_API_KEY غير مضبوط في موقع الربط');
  const maxTokens = 32000;

  if (provider === 'gemini') {
    const model = env.AI_MODEL || 'gemini-3.5-flash';
    const r = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`, {
      method: 'POST',
      headers: { 'content-type': 'application/json', 'x-goog-api-key': key },
      body: JSON.stringify({
        systemInstruction: { parts: [{ text: system }] },
        contents: [{ role: 'user', parts: [{ text: prompt }] }],
        generationConfig: { maxOutputTokens: maxTokens },
      }),
    });
    const j = await r.json();
    if (!r.ok) throw new Error(j.error?.message || `Gemini ${r.status}`);
    const parts = j.candidates?.[0]?.content?.parts || [];
    return parts.filter((p) => !p.thought).map((p) => p.text || '').join('');
  }

  if (provider === 'openai') {
    const base = (env.AI_BASE_URL || 'https://api.openai.com/v1').replace(/\/+$/, '');
    const r = await fetch(`${base}/chat/completions`, {
      method: 'POST',
      headers: { 'content-type': 'application/json', authorization: `Bearer ${key}` },
      body: JSON.stringify({
        model: env.AI_MODEL || 'gpt-4.1',
        messages: [{ role: 'system', content: system }, { role: 'user', content: prompt }],
      }),
    });
    const j = await r.json();
    if (!r.ok) throw new Error(j.error?.message || `OpenAI ${r.status}`);
    return j.choices?.[0]?.message?.content || '';
  }

  if (provider === 'anthropic') {
    const r = await fetch('https://api.anthropic.com/v1/messages', {
      method: 'POST',
      headers: { 'content-type': 'application/json', 'x-api-key': key, 'anthropic-version': '2023-06-01' },
      body: JSON.stringify({
        model: env.AI_MODEL || 'claude-sonnet-5-5',
        max_tokens: maxTokens,
        system,
        messages: [{ role: 'user', content: prompt }],
      }),
    });
    const j = await r.json();
    if (!r.ok) throw new Error(j.error?.message || `Anthropic ${r.status}`);
    return (j.content || []).map((c) => c.text || '').join('');
  }

  throw new Error(`AI_PROVIDER غير مدعوم: ${provider}`);
}

export default {
  async fetch(req, env, ctx) {
    const url = new URL(req.url);
    if (req.method === 'OPTIONS') return new Response(null, { headers: CORS });

    try {
      // فحص الجاهزية (التطبيق يستدعيها عند إدخال الرابط)
      if (url.pathname === '/health') {
        return json({
          app: 'appforge-bridge',
          github: Boolean(env.GITHUB_CLIENT_ID && env.GITHUB_CLIENT_SECRET),
          ai: providerName(env),
        });
      }

      // 1) التطبيق يفتح هذا الرابط في المتصفح → تحويل إلى GitHub
      if (url.pathname === '/auth/github') {
        const challenge = url.searchParams.get('challenge') || '';
        const state = url.searchParams.get('state') || '';
        const g = new URL('https://github.com/login/oauth/authorize');
        g.searchParams.set('client_id', env.GITHUB_CLIENT_ID);
        g.searchParams.set('redirect_uri', `${url.origin}/auth/callback`);
        g.searchParams.set('scope', 'repo workflow');
        g.searchParams.set('state', state);
        if (challenge) {
          g.searchParams.set('code_challenge', challenge);
          g.searchParams.set('code_challenge_method', 'S256');
        }
        return Response.redirect(g.toString(), 302);
      }

      // 2) GitHub يرجع هنا → نعيد المستخدم إلى التطبيق عبر appforge://
      if (url.pathname === '/auth/callback') {
        const q = new URLSearchParams();
        for (const k of ['code', 'state', 'error']) if (url.searchParams.get(k)) q.set(k, url.searchParams.get(k));
        const target = `appforge://auth?${q.toString()}`;
        const html = `<!doctype html><html lang="ar" dir="rtl"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta http-equiv="refresh" content="0;url=${target.replace(/&/g, '&amp;')}">
<body style="font-family:system-ui;background:#080b24;color:#fff;text-align:center;padding:60px 20px">
<h2>تم السماح ✅</h2><p>جارٍ الرجوع إلى التطبيق…</p>
<p><a style="color:#fff;background:#6d4aff;padding:12px 22px;border-radius:12px;text-decoration:none" href="${target.replace(/&/g, '&amp;')}">افتح AppForge</a></p>
<script>location.href=${JSON.stringify(target)}</script></body></html>`;
        return new Response(html, { headers: { 'content-type': 'text/html; charset=utf-8' } });
      }

      // 3) التطبيق يبدّل الكود بتوكن (مع PKCE verifier)
      if (url.pathname === '/auth/exchange' && req.method === 'POST') {
        const { code, verifier } = await req.json();
        const body = { client_id: env.GITHUB_CLIENT_ID, client_secret: env.GITHUB_CLIENT_SECRET, code };
        if (verifier) body.code_verifier = verifier;
        const r = await fetch('https://github.com/login/oauth/access_token', {
          method: 'POST',
          headers: { accept: 'application/json', 'content-type': 'application/json', 'user-agent': 'appforge-bridge' },
          body: JSON.stringify(body),
        });
        const j = await r.json();
        if (!j.access_token) return json({ error: j.error_description || j.error || 'فشل تبديل الكود' }, 400);
        const login = await ghUser(j.access_token);
        if (!login) return json({ error: 'تعذّر قراءة حساب GitHub' }, 400);
        if (!allowed(env, login)) return json({ error: `الحساب @${login} غير مسموح له باستخدام هذا الموقع` }, 403);
        return json({ token: j.access_token, login });
      }

      // 4) الذكاء الاصطناعي: يتطلب توكن GitHub صالحًا. نُبقي الاتصال حيًا بمسافات
      //    لأن توليد تطبيق كامل قد يستغرق أكثر من دقيقة.
      if (url.pathname === '/ai' && req.method === 'POST') {
        const token = (req.headers.get('authorization') || '').replace(/^Bearer\s+/i, '');
        const login = token ? await ghUser(token) : null;
        if (!login) return json({ error: 'غير مصرّح: أعد ربط GitHub', auth: true }, 401);
        if (!allowed(env, login)) return json({ error: 'الحساب غير مسموح له', auth: true }, 403);
        const { system = '', prompt = '' } = await req.json();

        const { readable, writable } = new TransformStream();
        const w = writable.getWriter();
        const enc = new TextEncoder();
        ctx.waitUntil(
          (async () => {
            const beat = setInterval(() => w.write(enc.encode(' ')).catch(() => {}), 10000);
            try {
              const text = await callAI(env, system, prompt);
              await w.write(enc.encode(JSON.stringify({ text })));
            } catch (e) {
              await w.write(enc.encode(JSON.stringify({ error: String((e && e.message) || e) })));
            } finally {
              clearInterval(beat);
              await w.close().catch(() => {});
            }
          })()
        );
        return new Response(readable, { headers: { ...CORS, 'content-type': 'application/json; charset=utf-8' } });
      }

      return json({ app: 'appforge-bridge', ok: true });
    } catch (e) {
      return json({ error: String((e && e.message) || e) }, 500);
    }
  },
};
