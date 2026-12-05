#!/usr/bin/env python3
import json, math, os, re
from xml.sax.saxutils import escape

cfg = {}
if os.path.exists('appforge.json'):
    with open('appforge.json', encoding='utf-8') as f:
        cfg = json.load(f)

name = str(cfg.get('name') or 'App')[:30]
color = str(cfg.get('color') or '#7c5cff')
if not re.fullmatch(r'#[0-9a-fA-F]{6}', color):
    color = '#7c5cff'

ALLOWED = {'INTERNET', 'ACCESS_NETWORK_STATE', 'VIBRATE', 'WAKE_LOCK',
           'POST_NOTIFICATIONS', 'CAMERA', 'REQUEST_INSTALL_PACKAGES', 'RECORD_AUDIO'}
perms = [p for p in cfg.get('permissions', []) if p in ALLOWED]

# ---------- Manifest ----------
mf = 'android/app/src/main/AndroidManifest.xml'
with open(mf, encoding='utf-8') as f:
    t = f.read()
t = re.sub(r'android:label="[^"]*"', 'android:label="%s"' % escape(name, {'"': '&quot;'}), t, count=1)
lines = ''.join('    <uses-permission android:name="android.permission.%s"/>\n' % p
                for p in perms if 'android.permission.%s"' % p not in t)
t = t.replace('<application', lines + '    <application', 1)
if cfg.get('queries') and '</queries>' in t:
    q = ('    <intent>\n'
         '            <action android:name="android.intent.action.VIEW"/>\n'
         '            <data android:scheme="https"/>\n'
         '        </intent>\n    ')
    t = t.replace('</queries>', q + '</queries>', 1)
if cfg.get('queries') and 'android:scheme="instagram"' not in t and '</queries>' in t:
    q = ('    <intent>\n'
         '            <action android:name="android.intent.action.VIEW"/>\n'
         '            <data android:scheme="instagram"/>\n'
         '        </intent>\n    ')
    t = t.replace('</queries>', q + '</queries>', 1)
if cfg.get('speech') and 'android.speech.RecognitionService' not in t:
    q = ('    <intent>\n'
         '            <action android:name="android.speech.RecognitionService"/>\n'
         '        </intent>\n    ')
    if '</queries>' in t:
        t = t.replace('</queries>', q + '</queries>', 1)
    else:
        t = t.replace('<application', '<queries>\n    ' + q + '</queries>\n    <application', 1)
# ---------- Deep Link: appforge://openrouter/callback ----------
if 'android:scheme="appforge"' not in t:
    filt = ('        <intent-filter>\n'
            '            <action android:name="android.intent.action.VIEW"/>\n'
            '            <category android:name="android.intent.category.DEFAULT"/>\n'
            '            <category android:name="android.intent.category.BROWSABLE"/>\n'
            '            <data android:scheme="appforge" android:host="openrouter"/>\n'
            '        </intent-filter>\n'
            '        <meta-data android:name="flutter_deeplinking_enabled" android:value="true"/>\n')
    t = t.replace('</activity>', filt + '        </activity>', 1)
with open(mf, 'w', encoding='utf-8') as f:
    f.write(t)

# ---------- applicationId فريد لكل مستودع (يسمح بالتحديث فوق نفس التطبيق) ----------
repo = os.environ.get('GITHUB_REPOSITORY', 'local/app')
owner, rname = (repo.split('/', 1) + ['app'])[:2]


def seg(s, prefix):
    return prefix + re.sub(r'[^a-z0-9_]', '', s.lower().replace('-', '_'))


appid = 'com.forge.%s.%s' % (seg(owner, 'u_'), seg(rname, 'p_'))
for g in ('android/app/build.gradle', 'android/app/build.gradle.kts'):
    if os.path.exists(g):
        with open(g, encoding='utf-8') as f:
            s = f.read()
        s2 = re.sub(r'(applicationId\s*=?\s*)"[^"]*"', lambda m: m.group(1) + '"' + appid + '"', s)
        with open(g, 'w', encoding='utf-8') as f:
            f.write(s2)
print('applicationId =', appid)

# ---------- تفعيل desugaring (مطلوب لمكتبة الإشعارات) ----------
for g in ('android/app/build.gradle', 'android/app/build.gradle.kts'):
    if not os.path.exists(g):
        continue
    with open(g, encoding='utf-8') as f:
        s = f.read()
    if 'coreLibraryDesugaring' in s or 'CoreLibraryDesugaring' in s:
        continue
    kts = g.endswith('.kts')
    flag = 'isCoreLibraryDesugaringEnabled = true' if kts else 'coreLibraryDesugaringEnabled true'
    s = re.sub(r'compileOptions\s*\{', 'compileOptions {\n        ' + flag, s, count=1)
    if kts:
        s += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.0.4")\n}\n'
    else:
        s += "\ndependencies {\n    coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.0.4'\n}\n"
    with open(g, 'w', encoding='utf-8') as f:
        f.write(s)

# ---------- الأيقونة ----------
from PIL import Image, ImageDraw


def rgb(h):
    h = h.lstrip('#')
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def mix(c, t, k):
    return tuple(int(c[i] * (1 - k) + t[i] * k) for i in range(3))


def star(cx, cy, r, k=0.24):
    q = r * k
    return [(cx, cy - r), (cx + q, cy - q), (cx + r, cy), (cx + q, cy + q),
            (cx, cy + r), (cx - q, cy + q), (cx - r, cy), (cx - q, cy - q)]


def make_icon(col):
    S = 1024
    c = rgb(col)
    g = Image.new('RGB', (2, 2))
    g.putpixel((0, 0), mix(c, (255, 255, 255), 0.25))
    g.putpixel((1, 0), c)
    g.putpixel((0, 1), c)
    g.putpixel((1, 1), mix(c, (8, 11, 36), 0.6))
    img = g.resize((S, S), Image.BILINEAR).convert('RGBA')
    ov = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(ov)
    pts = [(512 + 330 * math.cos(math.radians(-90 + 60 * k)),
            512 + 330 * math.sin(math.radians(-90 + 60 * k))) for k in range(6)]
    d.polygon(pts, fill=(8, 11, 36, 120))
    d.line(pts + [pts[0]], fill=(255, 255, 255, 240), width=34, joint='curve')
    d.polygon(star(512, 520, 215), fill=(255, 255, 255, 255))
    d.polygon(star(742, 290, 78), fill=(103, 232, 249, 255))
    img = Image.alpha_composite(img, ov)
    mask = Image.new('L', (S, S), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, S - 1, S - 1), radius=int(S * 0.225), fill=255)
    img.putalpha(mask)
    return img


src = Image.open('tools/icon.png').convert('RGBA') if os.path.exists('tools/icon.png') else make_icon(color)
for folder, size in (('mdpi', 48), ('hdpi', 72), ('xhdpi', 96), ('xxhdpi', 144), ('xxxhdpi', 192)):
    d = 'android/app/src/main/res/mipmap-%s' % folder
    os.makedirs(d, exist_ok=True)
    src.resize((size, size), Image.LANCZOS).save(d + '/ic_launcher.png')
print('patched:', name)
