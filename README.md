# AppForge 2.0

اكتب فكرة (تطبيق أو لعبة) ← الذكاء الاصطناعي يبني مشروع WebView/Canvas يعمل بدون إنترنت على 3 خطوات (الهيكل ← المنطق ← التصميم) ← يُنشأ مستودع GitHub ← GitHub Actions يبني APK ← تنزيل وتثبيت.

الربط بضغطة «موافق»: OpenRouter OAuth PKCE (openrouter/free، max_tokens 3500) + GitHub Device Flow.

## إعداد لمرة واحدة (للمطوّر فقط، وليس للمستخدم)
1. GitHub ← Settings ← Developer settings ← OAuth Apps ← New OAuth App، وفعّل **Enable Device Flow**.
2. انسخ الـ Client ID (معرّف عام وليس سرًّا) وضعه في: Settings ← Secrets and variables ← Actions ← **Variables** باسم `GH_CLIENT_ID`.
3. ادفع هذا المجلد إلى مستودع GitHub، وسيبني الـ workflow ملف APK.

## ربط GitHub
- إن وُجد المتغيّر `GH_CLIENT_ID` يُستخدم تلقائيًا (Device Flow بضغطة واحدة).
- وإلا تعرض شاشة الربط حقلًا لحفظ Client ID، أو حقلًا للصق Personal Access Token (repo + workflow) للربط الفوري.
