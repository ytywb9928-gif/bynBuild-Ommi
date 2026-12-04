# موقع الربط (مرة واحدة فقط)

1. Cloudflare → Workers & Pages → Create Worker → الصق محتوى `worker.js` → Deploy.
2. GitHub → Settings → Developer settings → OAuth Apps → New:
   - Authorization callback URL: `https://<موقعك>.workers.dev/auth/callback`
   - انسخ Client ID ثم أنشئ Client secret.
3. في Worker → Settings → Variables and Secrets أضف:
   - `GITHUB_CLIENT_ID`, `GITHUB_CLIENT_SECRET`
   - `AI_PROVIDER` = `gemini` (أو `openai` / `anthropic`)
   - `AI_API_KEY` = مفتاح المزوّد (من https://aistudio.google.com للحصول على مفتاح Gemini)
   - اختياري: `AI_MODEL`، `ALLOWED_USERS` (حسابات GitHub المسموحة، مفصولة بفاصلة)
4. افتح `https://<موقعك>.workers.dev/health` يجب أن ترى `"github":true` و`"ai":"Gemini"`.
5. الصق الرابط في أول شاشة بالتطبيق.
