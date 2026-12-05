import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'core.dart';
import 'features.dart';
import 'i18n.dart';
import 'screens.dart';

// ───────────────────────── التحكم عن بُعد (Remote Config) ─────────────────────────
/// رابط ملف remote_config.json (يُحقن وقت البناء). إن تعذّر الوصول إليه يبقى التطبيق مجانيًا.
const String kRcUrl = String.fromEnvironment('RC_URL');
const int kBuildNumber = int.fromEnvironment('BUILD_NUMBER', defaultValue: 0);

class RemoteCfg extends ChangeNotifier {
  RemoteCfg._();
  static final RemoteCfg i = RemoteCfg._();

  bool paidEnforcement = false, activated = false;
  int minBuild = 0;
  String message = '', updateUrl = '', activationUrl = '';
  List<String> codeHashes = [];

  Future<void> load() async {
    final p = Session.i.prefs;
    activated = p.getBool('activated') ?? false;
    _apply(p.getString('rc') ?? '');
    notifyListeners();
    unawaited(refresh());
  }

  void _apply(String s) {
    try {
      final j = jsonDecode(s);
      if (j is! Map) return;
      paidEnforcement = j['paidEnforcement'] == true;
      minBuild = (j['minBuild'] as num?)?.toInt() ?? 0;
      message = (j['message'] ?? '').toString();
      updateUrl = (j['updateUrl'] ?? '').toString();
      activationUrl = (j['activationUrl'] ?? '').toString();
      codeHashes = [for (final h in (j['activationCodeHashes'] as List? ?? const [])) h.toString().toLowerCase()];
    } catch (_) {}
  }

  Future<void> refresh() async {
    if (kRcUrl.isEmpty) return;
    try {
      final r = await http.get(Uri.parse(kRcUrl), headers: {'Cache-Control': 'no-cache'}).timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) return;
      final t = utf8.decode(r.bodyBytes);
      if (jsonDecode(t) is! Map) return;
      await Session.i.prefs.setString('rc', t);
      _apply(t);
      notifyListeners();
    } catch (_) {}
  }

  bool get needsUpdate => paidEnforcement && minBuild > 0 && kBuildNumber > 0 && kBuildNumber < minBuild;
  bool get blocked => paidEnforcement && (needsUpdate || !activated);

  Future<bool> activate(String code) async {
    final h = sha256.convert(utf8.encode(code.trim().toUpperCase())).toString();
    if (!codeHashes.contains(h)) return false;
    activated = true;
    await Session.i.prefs.setBool('activated', true);
    notifyListeners();
    return true;
  }
}

/// بوّابة الوضع المدفوع: لا تمسّ أي بيانات، فقط تمنع الواجهة عند تفعيل paidEnforcement.
class PaidGate extends StatefulWidget {
  const PaidGate({super.key, required this.child});
  final Widget child;
  @override
  State<PaidGate> createState() => _PaidGateState();
}

class _PaidGateState extends State<PaidGate> with WidgetsBindingObserver {
  final ctl = TextEditingController();
  String? err;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ctl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) unawaited(RemoteCfg.i.refresh());
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: RemoteCfg.i,
        builder: (context, _) {
          final rc = RemoteCfg.i;
          if (!rc.blocked) return widget.child;
          final upd = rc.needsUpdate;
          final url = upd ? (rc.updateUrl.isNotEmpty ? rc.updateUrl : rc.activationUrl) : rc.activationUrl;
          return Scaffold(
            body: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(upd ? Icons.system_update : Icons.lock_outline, size: 64, color: kPurple),
                    const SizedBox(height: 16),
                    Text(upd ? 'يلزم تحديث التطبيق' : 'تفعيل التطبيق', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 10),
                    Text(rc.message.isNotEmpty ? rc.message : (upd ? 'هذه النسخة قديمة. حدّث التطبيق للمتابعة؛ مشاريعك وحساباتك محفوظة.' : 'أدخل كود التفعيل للمتابعة؛ مشاريعك وحساباتك محفوظة.'), textAlign: TextAlign.center),
                    const SizedBox(height: 18),
                    if (!upd) ...[
                      TextField(controller: ctl, textDirection: TextDirection.ltr, decoration: const InputDecoration(hintText: 'XXXX-XXXX')),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: () async {
                            final ok = await rc.activate(ctl.text);
                            if (!ok && mounted) setState(() => err = 'كود غير صحيح.');
                          },
                          child: const Text('تفعيل'),
                        ),
                      ),
                      if (err != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(err!, style: const TextStyle(color: kRed))),
                    ],
                    if (url.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      SizedBox(width: double.infinity, child: OutlinedButton(onPressed: () => openUrl(url), child: Text(upd ? 'تنزيل التحديث' : 'الحصول على كود'))),
                    ],
                    TextButton(onPressed: rc.refresh, child: const Text('تحقق مرة أخرى')),
                  ]),
                ),
              ),
            ),
          );
        },
      );
}

// ───────────────────────── الملف الشخصي ─────────────────────────
class Profile extends ChangeNotifier {
  Profile._();
  static final Profile i = Profile._();
  String name = '', image = '';

  void load() {
    final p = Session.i.prefs;
    name = p.getString('pf_name') ?? '';
    image = p.getString('pf_img') ?? '';
    if (image.isNotEmpty && !File(image).existsSync()) image = '';
  }

  String get shown => name.isNotEmpty ? name : (Session.i.login.isNotEmpty ? Session.i.login : 'مستخدم AppForge');

  Future<void> setName(String v) async {
    name = v.trim();
    await Session.i.prefs.setString('pf_name', name);
    notifyListeners();
  }

  Future<void> pick() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 512, maxHeight: 512, imageQuality: 85);
    if (x == null) return;
    final dir = await getApplicationDocumentsDirectory();
    final dest = File('${dir.path}/profile_${DateTime.now().millisecondsSinceEpoch}.jpg');
    await File(x.path).copy(dest.path);
    await _drop();
    image = dest.path;
    await Session.i.prefs.setString('pf_img', image);
    notifyListeners();
  }

  Future<void> _drop() async {
    if (image.isNotEmpty) {
      try {
        await File(image).delete();
      } catch (_) {}
    }
  }

  Future<void> remove() async {
    await _drop();
    image = '';
    await Session.i.prefs.remove('pf_img');
    notifyListeners();
  }
}

class ProfileCard extends StatelessWidget {
  const ProfileCard({super.key});

  Future<void> _rename(BuildContext c) async {
    final t = TextEditingController(text: Profile.i.name);
    final ok = await showDialog<bool>(
      context: c,
      builder: (d) => AlertDialog(
        title: const Text('اسم الحساب'),
        content: TextField(controller: t, maxLength: 30, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('حفظ')),
        ],
      ),
    );
    if (ok == true) await Profile.i.setName(t.text);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([Profile.i, Session.i]),
        builder: (context, _) {
          final pf = Profile.i;
          return appCard(
            context,
            child: Row(children: [
              GestureDetector(
                onTap: () async {
                  try {
                    await pf.pick();
                  } catch (_) {
                    if (context.mounted) appSnack(context, 'تعذّر اختيار الصورة.');
                  }
                },
                child: CircleAvatar(
                  radius: 36,
                  backgroundColor: kPurple,
                  backgroundImage: pf.image.isEmpty ? null : FileImage(File(pf.image)),
                  child: pf.image.isEmpty ? const Icon(Icons.add_a_photo, color: Colors.white) : null,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(pf.shown, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800), maxLines: 1, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  Text(Session.i.ghLinked ? 'GitHub: @${Session.i.login}' : 'GitHub غير مربوط', style: const TextStyle(fontSize: 12)),
                  Wrap(spacing: 4, children: [
                    TextButton(onPressed: () => _rename(context), child: const Text('تعديل الاسم')),
                    if (pf.image.isNotEmpty) TextButton(onPressed: pf.remove, child: const Text('حذف الصورة')),
                  ]),
                ]),
              ),
            ]),
          );
        },
      );
}

// ───────────────────────── تواصل معنا ─────────────────────────
const String kInstagramUrl = 'https://www.instagram.com/_.bachir._.10?cnvx=MTltM3U3YjFjZXJ2cQ==';

Future<void> openInstagram() async {
  try {
    if (await launchUrl(Uri.parse('instagram://user?username=_.bachir._.10'), mode: LaunchMode.externalApplication)) return;
  } catch (_) {}
  openUrl(kInstagramUrl);
}

class ContactCard extends StatelessWidget {
  const ContactCard({super.key});

  @override
  Widget build(BuildContext context) => appCard(
        context,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [
            Icon(Icons.support_agent, color: kPurple),
            SizedBox(width: 10),
            Text('تواصل معنا', style: TextStyle(fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: 6),
          const Text('تابعنا أو راسلنا على إنستغرام للدعم والاقتراحات.', style: TextStyle(fontSize: 12)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(onPressed: openInstagram, icon: const Icon(Icons.camera_alt), label: const Text('فتح إنستغرام')),
            OutlinedButton.icon(onPressed: () => openUrl(kInstagramUrl), icon: const Icon(Icons.open_in_browser), label: const Text('المتصفح')),
            OutlinedButton.icon(
              onPressed: () {
                Clipboard.setData(const ClipboardData(text: kInstagramUrl));
                appSnack(context, 'تم نسخ الرابط.');
              },
              icon: const Icon(Icons.copy),
              label: const Text('نسخ الرابط'),
            ),
          ]),
        ]),
      );
}

// ───────────────────────── مفاتيح متعددة ─────────────────────────
class MultiKeysCard extends StatefulWidget {
  const MultiKeysCard({super.key});
  @override
  State<MultiKeysCard> createState() => _MultiKeysCardState();
}

class _MultiKeysCardState extends State<MultiKeysCard> {
  final key = TextEditingController(), label = TextEditingController();
  bool busy = false;
  String? msg;
  bool bad = false;

  @override
  void dispose() {
    key.dispose();
    label.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    setState(() {
      busy = true;
      msg = null;
    });
    try {
      final r = await Session.i.addAnyKey(key.text, label: label.text.trim());
      key.clear();
      label.clear();
      if (mounted) {
        setState(() {
          msg = r;
          bad = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          msg = errText(e);
          bad = true;
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String _mask(String k) => k.length <= 8 ? '••••' : '••••${k.substring(k.length - 4)}';

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Session.i,
        builder: (context, _) {
          final list = Session.i.extraKeys;
          return appCard(
            context,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Row(children: [
                Icon(Icons.vpn_key, color: kPurple),
                SizedBox(width: 10),
                Expanded(child: Text('إضافة مفاتيح / مفاتيح متعددة', style: TextStyle(fontWeight: FontWeight.w700))),
              ]),
              const SizedBox(height: 6),
              const Text('الصق أي مفتاح (Gemini، OpenRouter، OpenAI/Groq، رمز GitHub، أو غيره): يُنظَّف ويُعرَّف نوعه ويُفعَّل فورًا. عند حد الاستخدام أو عطل أحدها يُستخدم التالي تلقائيًا.', style: TextStyle(fontSize: 12)),
              const SizedBox(height: 10),
              TextField(
                controller: key,
                maxLines: 1,
                autocorrect: false,
                enableSuggestions: false,
                textDirection: TextDirection.ltr,
                onSubmitted: (_) => busy ? null : _add(),
                decoration: const InputDecoration(hintText: 'الصق المفتاح هنا'),
              ),
              const SizedBox(height: 8),
              TextField(controller: label, maxLines: 1, decoration: const InputDecoration(hintText: 'اسم اختياري (مثلاً: حسابي الثاني)')),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: busy ? null : _add,
                icon: busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.add),
                label: const Text('إضافة وتفعيل'),
              ),
              if (msg != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(msg!, style: TextStyle(color: bad ? kRed : kGreen))),
              if (list.isNotEmpty) const Divider(height: 24),
              for (final e in list)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.check_circle, color: kGreen, size: 20),
                  title: Text('${e['label']!.isEmpty ? (e['svc']!.isEmpty ? e['type']! : e['svc']!) : e['label']!} · ${e['type']}'),
                  subtitle: Text(_mask(e['key']!), textDirection: TextDirection.ltr),
                  trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => Session.i.removeExtra(e['id']!)),
                ),
            ]),
          );
        },
      );
}

// ───────────────────────── ربط التطبيقات والخدمات ─────────────────────────
class _Svc {
  final String id, name, url;
  final IconData icon;
  const _Svc(this.id, this.name, this.url, this.icon);
}

const List<_Svc> _services = [
  _Svc('github', 'GitHub', 'https://github.com/settings/tokens', Icons.code),
  _Svc('gemini', 'Google Gemini', 'https://aistudio.google.com/apikey', Icons.auto_awesome),
  _Svc('openrouter', 'OpenRouter', 'https://openrouter.ai/keys', Icons.route),
  _Svc('openai', 'OpenAI', 'https://platform.openai.com/api-keys', Icons.psychology),
  _Svc('groq', 'Groq', 'https://console.groq.com/keys', Icons.bolt),
  _Svc('firebase', 'Firebase', 'https://console.firebase.google.com/', Icons.local_fire_department),
  _Svc('supabase', 'Supabase', 'https://supabase.com/dashboard/account/tokens', Icons.storage),
  _Svc('stripe', 'Stripe', 'https://dashboard.stripe.com/apikeys', Icons.payments),
  _Svc('telegram', 'Telegram Bot', 'https://t.me/BotFather', Icons.send),
  _Svc('discord', 'Discord', 'https://discord.com/developers/applications', Icons.forum),
  _Svc('notion', 'Notion', 'https://www.notion.so/my-integrations', Icons.note_alt),
  _Svc('airtable', 'Airtable', 'https://airtable.com/create/tokens', Icons.table_chart),
  _Svc('cloudflare', 'Cloudflare', 'https://dash.cloudflare.com/profile/api-tokens', Icons.cloud),
  _Svc('vercel', 'Vercel', 'https://vercel.com/account/tokens', Icons.rocket_launch),
  _Svc('netlify', 'Netlify', 'https://app.netlify.com/user/applications', Icons.language),
  _Svc('gmaps', 'Google Maps', 'https://console.cloud.google.com/google/maps-apis/credentials', Icons.map),
  _Svc('mapbox', 'Mapbox', 'https://account.mapbox.com/access-tokens/', Icons.explore),
  _Svc('youtube', 'YouTube Data API', 'https://console.cloud.google.com/apis/library/youtube.googleapis.com', Icons.smart_display),
  _Svc('spotify', 'Spotify', 'https://developer.spotify.com/dashboard', Icons.music_note),
  _Svc('twilio', 'Twilio', 'https://console.twilio.com/', Icons.sms),
  _Svc('cloudinary', 'Cloudinary', 'https://console.cloudinary.com/settings/api-keys', Icons.image),
  _Svc('dropbox', 'Dropbox', 'https://www.dropbox.com/developers/apps', Icons.folder_shared),
  _Svc('resend', 'Resend (بريد)', 'https://resend.com/api-keys', Icons.email),
];

class IntegrationsScreen extends StatefulWidget {
  const IntegrationsScreen({super.key});
  @override
  State<IntegrationsScreen> createState() => _IntegrationsScreenState();
}

class _IntegrationsScreenState extends State<IntegrationsScreen> with WidgetsBindingObserver {
  _Svc? pending;
  bool asking = false;
  final feat = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    feat.dispose();
    super.dispose();
  }

  bool _linked(_Svc s) => Session.i.extraKeys.any((e) => e['svc'] == s.id) || (s.id == 'github' && Session.i.ghLinked) || (s.id == 'gemini' && Session.i.geminiLinked) || (s.id == 'openrouter' && Session.i.aiLinked);

  Future<void> _start(_Svc s) async {
    pending = s;
    var ok = false;
    try {
      ok = await launchUrl(Uri.parse(s.url), mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!ok) {
      pending = null;
      if (mounted) appSnack(context, 'تعذّر فتح صفحة الربط.');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState st) {
    if (st == AppLifecycleState.resumed && pending != null && !asking && mounted) {
      final s = pending!;
      pending = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => _confirm(s));
    }
  }

  Future<void> _confirm(_Svc s) async {
    if (!mounted) return;
    asking = true;
    final t = TextEditingController();
    final r = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('ربط ${s.name}'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('سجّل الدخول ووافق في صفحة الخدمة، ثم الصق المفتاح/التوكن هنا ليُحفظ ويُفعَّل. يمكنك الضغط «تم» بدونه لتسجيل الخدمة كمرتبطة.', style: TextStyle(fontSize: 13)),
          const SizedBox(height: 10),
          TextField(controller: t, maxLines: 1, autocorrect: false, textDirection: TextDirection.ltr, decoration: const InputDecoration(hintText: 'المفتاح / التوكن (اختياري)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(d, t.text), child: const Text('تم')),
        ],
      ),
    );
    asking = false;
    if (r == null) return;
    try {
      final key = Session.cleanKey(r);
      if (key.isEmpty) {
        await Session.i.linkService(s.id, s.name);
        if (mounted) appSnack(context, 'تم ربط ${s.name} ✅');
      } else {
        final m = await Session.i.addAnyKey(key, label: s.name, svc: s.id);
        if (mounted) appSnack(context, m);
      }
    } catch (e) {
      if (mounted) appSnack(context, errText(e));
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('ربط التطبيقات والخدمات')),
        body: ListenableBuilder(
          listenable: Session.i,
          builder: (context, _) => ListView(padding: const EdgeInsets.all(16), children: [
            appCard(
              context,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('ميزات إضافية للتطبيقات المولّدة', style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                const Text('أضف ميزات متى شئت؛ تُضاف تلقائيًا إلى طلبات التوليد القادمة (مع مفتاح ذكاء اصطناعي مربوط).', style: TextStyle(fontSize: 12)),
                const SizedBox(height: 10),
                TextField(
                  controller: feat,
                  decoration: InputDecoration(
                    hintText: tr('مثال: تسجيل دخول، إشعارات، دفع إلكتروني'),
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.add_circle),
                      onPressed: () async {
                        await Session.i.addFeature(feat.text);
                        feat.clear();
                      },
                    ),
                  ),
                  onSubmitted: (v) async {
                    await Session.i.addFeature(v);
                    feat.clear();
                  },
                ),
                Wrap(spacing: 6, children: [
                  for (final f in Session.i.extraFeatures) InputChip(label: Text(f), onDeleted: () => Session.i.removeFeature(f)),
                ]),
              ]),
            ),
            const _AppKeysCard(),
            for (final s in _services)
              appCard(
                context,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: ListTile(
                  leading: Icon(s.icon, color: _linked(s) ? kGreen : kPurple),
                  title: Text(s.name),
                  subtitle: Text(_linked(s) ? 'تم الربط ✓' : 'غير مربوط', style: TextStyle(color: _linked(s) ? kGreen : null, fontSize: 12)),
                  trailing: _linked(s) && Session.i.extraKeys.any((e) => e['svc'] == s.id)
                      ? TextButton(onPressed: () => Session.i.extraKeys.where((e) => e['svc'] == s.id).map((e) => e['id']!).toList().forEach(Session.i.removeExtra), child: const Text('إزالة'))
                      : FilledButton.tonal(onPressed: () => _start(s), child: const Text('إضافة')),
                ),
              ),
          ]),
        ),
      );
}

/// معرّفات تسجيل الدخول والدفع للتطبيقات المولّدة.
class _AppKeysCard extends StatefulWidget {
  const _AppKeysCard();
  @override
  State<_AppKeysCard> createState() => _AppKeysCardState();
}

class _AppKeysCardState extends State<_AppKeysCard> {
  static const _fields = [
    ('sbUrl', 'Supabase Project URL'),
    ('sbKey', 'Supabase anon key'),
    ('fbKey', 'Firebase Web API key'),
    ('stripe', 'Stripe Payment Link'),
  ];
  late final Map<String, TextEditingController> _c = {for (final f in _fields) f.$1: TextEditingController(text: Session.i.appCfg[f.$1] ?? '')};
  final _codes = TextEditingController();

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    _codes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    try {
      await Session.i.saveAppCfg({for (final e in _c.entries) e.key: e.value.text}, _codes.text);
      _codes.clear();
      if (mounted) appSnack(context, 'حُفظ. يُطبَّق عند البناء القادم.');
    } catch (e) {
      if (mounted) appSnack(context, errText(e));
    }
  }

  Widget _field(TextEditingController c, String hint) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: TextField(controller: c, autocorrect: false, textDirection: TextDirection.ltr, decoration: InputDecoration(labelText: hint)),
      );

  @override
  Widget build(BuildContext context) => appCard(
        context,
        child: ExpansionTile(
          tilePadding: EdgeInsets.zero,
          shape: const Border(),
          title: const Text('تسجيل الدخول والدفع للتطبيقات المولّدة'),
          children: [
            const Text('دخول Google و Facebook الحقيقي يمر عبر Supabase Auth: فعّل المزوّدين وضع معرّفاتهما هناك. Firebase للبريد فقط. بدون ربط تعمل الحسابات محليًا.', style: TextStyle(fontSize: 12)),
            const SizedBox(height: 4),
            const Text('أضف لكل تطبيق رابط العودة afapp<معرّف المشروع>://auth في Supabase، أو afapp** للجميع.', style: TextStyle(fontSize: 12)),
            for (final f in _fields) _field(_c[f.$1]!, f.$2),
            _field(_codes, tr('أكواد تفعيل VIP (مفصولة بفاصلة)')),
            const SizedBox(height: 6),
            const Text('لا يمكن التحقق من الدفع بدون خادم: أرسل كود التفعيل للمشتري بعد الدفع.', style: TextStyle(fontSize: 12)),
            const SizedBox(height: 8),
            FilledButton(onPressed: _save, child: const Text('حفظ')),
          ],
        ),
      );
}
