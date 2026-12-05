import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart' hide Text;
import 'package:image_picker/image_picker.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:url_launcher/url_launcher.dart';

import 'core.dart';
import 'i18n.dart';
import 'offline.dart';
import 'screens.dart';
import 'store.dart';
import 'templates.dart';

void openUrl(String u) {
  launchUrl(Uri.parse(u), mode: LaunchMode.externalApplication).catchError((_) => false);
}

Future<bool> ask(BuildContext context, String title, String body) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('تأكيد')),
        ],
      ),
    ) ??
    false;

const String kPublicWarning = 'سيصبح مستودع التطبيق عامًّا: يظهر الكود والفكرة ومفتاح توقيع APK للجميع. هل تتابع؟';

void openLink(BuildContext context) => Navigator.push(context, MaterialPageRoute(builder: (_) => const LinkScreen()));

/// تسجيل خروج كامل من GitHub ثم فتح شاشة الدخول بحساب جديد.
Future<void> logoutFlow(BuildContext context) async {
  if (!await ask(context, 'تسجيل الخروج من GitHub', 'سيُمسح التوكن وبيانات الحساب ويُفصل ربط المستودعات. تبقى مشاريعك على الجهاز.')) return;
  await Session.i.logoutGithub();
  if (!context.mounted) return;
  if (await ask(context, 'الدخول بحساب آخر', 'المتصفح قد يبقى مسجّلًا بالحساب القديم. هل تفتح صفحة تسجيل الخروج من موقع GitHub؟')) {
    openUrl('https://github.com/logout');
  }
}

// ───────────────────────── الإدخال الصوتي والصوري ─────────────────────────
class InputTools extends StatefulWidget {
  const InputTools(this.ctl, {super.key});
  final TextEditingController ctl;
  @override
  State<InputTools> createState() => _InputToolsState();
}

class _InputToolsState extends State<InputTools> {
  final SpeechToText speech = SpeechToText();
  bool listening = false, reading = false;
  String base = '';

  @override
  void dispose() {
    speech.cancel();
    super.dispose();
  }

  Future<void> _voice() async {
    try {
      if (listening) {
        await speech.stop();
        if (mounted) setState(() => listening = false);
        return;
      }
      final ok = await speech.initialize(
        onStatus: (s) {
          if (mounted && (s == 'done' || s == 'notListening')) setState(() => listening = false);
        },
        onError: (_) {
          if (mounted) setState(() => listening = false);
        },
      );
      if (!mounted) return;
      if (!ok) {
        appSnack(context, 'التعرّف على الصوت غير متاح. تأكد من إذن الميكروفون وخدمة الإملاء.');
        return;
      }
      base = widget.ctl.text.trim();
      setState(() => listening = true);
      await speech.listen(
        localeId: const {'ar': 'ar_SA', 'en': 'en_US', 'fr': 'fr_FR', 'es': 'es_ES'}[L10n.i.lang],
        pauseFor: const Duration(seconds: 5),
        onResult: (r) => widget.ctl.text = '$base ${r.recognizedWords}'.trim(),
      );
    } catch (_) {
      if (mounted) {
        setState(() => listening = false);
        appSnack(context, 'التعرّف على الصوت غير متاح. تأكد من إذن الميكروفون وخدمة الإملاء.');
      }
    }
  }

  Future<void> _image() async {
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1024, maxHeight: 1024, imageQuality: 80);
      if (x == null || !mounted) return;
      setState(() => reading = true);
      final bytes = await x.readAsBytes();
      var text = '';
      if (Session.i.geminiLinked) {
        text = await Session.i.describeImage(bytes, x.mimeType ?? (x.path.toLowerCase().endsWith('.png') ? 'image/png' : 'image/jpeg'));
      } else {
        text = '${tr('لون التصميم')} ${await _mainColor(bytes)}';
        if (mounted) appSnack(context, 'بدون مفتاح Gemini يُستخرج اللون فقط. أكمل وصف التطبيق كتابةً.');
      }
      if (mounted) widget.ctl.text = '${widget.ctl.text}\n$text'.trim();
    } catch (e) {
      if (mounted) appSnack(context, errText(e));
    } finally {
      if (mounted) setState(() => reading = false);
    }
  }

  /// اللون الأبرز (الأكثر تشبّعًا وتكرارًا) في الصورة.
  Future<String> _mainColor(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: 48);
    final img = (await codec.getNextFrame()).image;
    final data = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
    final score = <int, double>{};
    for (var i = 0; i + 3 < data.length; i += 4) {
      final c = HSVColor.fromColor(Color.fromARGB(255, data[i], data[i + 1], data[i + 2]));
      final key = ((data[i] >> 5) << 6) | ((data[i + 1] >> 5) << 3) | (data[i + 2] >> 5);
      score[key] = (score[key] ?? 0) + 0.05 + c.saturation * c.value;
    }
    img.dispose();
    if (score.isEmpty) return '#7c5cff';
    final k = score.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
    String h(int v) => (v * 32 + 16).toRadixString(16).padLeft(2, '0');
    return '#${h(k >> 6)}${h((k >> 3) & 7)}${h(k & 7)}';
  }

  @override
  Widget build(BuildContext context) => Wrap(spacing: 8, children: [
        OutlinedButton.icon(onPressed: _voice, icon: Icon(listening ? Icons.stop_circle : Icons.mic, color: listening ? kRed : null), label: Text(listening ? 'إيقاف التسجيل' : 'تسجيل صوتي')),
        OutlinedButton.icon(
          onPressed: reading ? null : _image,
          icon: reading ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.image),
          label: const Text('من صورة تصميم'),
        ),
      ]);
}

// ───────────────────────── القوالب الجاهزة ─────────────────────────
const List<(IconData, String, String, String)> kTemplates = [
  (Icons.movie, 'فيديو قصير', 'social', 'تطبيق فيديو قصير مثل تيك توك مع إعجابات وتعليقات ومتابعة'),
  (Icons.photo_camera, 'شبكة اجتماعية', 'social', 'شبكة اجتماعية للصور مثل انستغرام مع منشورات ومتابعين'),
  (Icons.storefront, 'متجر', 'store', 'متجر إلكتروني لعرض المنتجات والسلة والطلبات'),
  (Icons.directions_run, 'لعبة جري', 'game', 'لعبة قفز وجري بخمس مراحل ولوحة صدارة'),
  (Icons.sports_baseball, 'لعبة طوب', 'game', 'لعبة كرة وطوب بخمس مراحل ولوحة صدارة'),
  (Icons.rocket, 'لعبة فضاء', 'game', 'لعبة فضاء وتصويب بخمس مراحل ولوحة صدارة'),
  (Icons.build_circle, 'أدوات يومية', 'app', 'تطبيق أدوات: حاسبة ومحوّل وحدات ومؤقّت'),
  (Icons.checklist, 'مهام وعادات', 'app', 'تطبيق مهام وعادات يومية مع عدّاد'),
];

class TemplatesRow extends StatelessWidget {
  const TemplatesRow({super.key});

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('قوالب جاهزة بضغطة واحدة', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final t in kTemplates)
            ActionChip(
              avatar: Icon(t.$1, size: 18, color: kPurple),
              label: Text(t.$2),
              onPressed: () {
                // الفكرة تبقى بالعربية لأن المولّد يقرأ كلماتها المفتاحية.
                final p = Projects.i.create(t.$4, title: tr(t.$2), kind: t.$3);
                Navigator.push(context, MaterialPageRoute(builder: (_) => BuildScreen(p, idea: t.$4)));
              },
            ),
        ]),
      ]);
}

// ───────────────────────── الهوية ─────────────────────────
const List<String> kColors = ['#7c5cff', '#2563eb', '#0891b2', '#16a34a', '#ca8a04', '#ea580c', '#dc2626', '#db2777', '#111827'];

Color hexColor(String h) => Color(0xFF000000 | (int.tryParse(h.replaceFirst('#', ''), radix: 16) ?? 0x7c5cff));

/// يقص الصورة مربعًا بحجم 432 بكسل PNG.
Future<List<int>> squareIcon(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final img = (await codec.getNextFrame()).image;
  final side = (img.width < img.height ? img.width : img.height).toDouble();
  final rec = ui.PictureRecorder();
  Canvas(rec).drawImageRect(img, Rect.fromLTWH((img.width - side) / 2, (img.height - side) / 2, side, side), const Rect.fromLTWH(0, 0, 432, 432), Paint()..filterQuality = FilterQuality.high);
  final out = await rec.endRecording().toImage(432, 432);
  final data = await out.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

class IdentityDialog extends StatefulWidget {
  const IdentityDialog(this.p, {super.key});
  final Project p;
  @override
  State<IdentityDialog> createState() => _IdentityDialogState();
}

class _IdentityDialogState extends State<IdentityDialog> {
  late final name = TextEditingController(text: widget.p.name);
  late String color = widget.p.color;
  List<int>? icon;

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1024, maxHeight: 1024);
      if (x == null) return;
      final png = await squareIcon(await x.readAsBytes());
      if (mounted) setState(() => icon = png);
    } catch (e) {
      if (mounted) appSnack(context, errText(e));
    }
  }

  Future<void> _save() async {
    final n = name.text.trim();
    if (n.isEmpty) return;
    final p = widget.p;
    p.name = String.fromCharCodes(n.runes.take(30));
    p.color = color;
    p.custom = true;
    if (icon != null) await LocalStore.saveIcon(p.id, icon!);
    Projects.i.save();
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('هوية التطبيق'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, maxLength: 30, decoration: InputDecoration(labelText: tr('اسم التطبيق'))),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final c in kColors)
                InkWell(onTap: () => setState(() => color = c), child: CircleAvatar(radius: 16, backgroundColor: hexColor(c), child: color == c ? const Icon(Icons.check, size: 18, color: Colors.white) : null)),
            ]),
            const SizedBox(height: 12),
            OutlinedButton.icon(onPressed: _pick, icon: icon == null ? const Icon(Icons.image) : Image.memory(Uint8List.fromList(icon!), width: 28, height: 28), label: const Text('اختيار أيقونة')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
          TextButton(onPressed: _save, child: const Text('حفظ')),
        ],
      );
}

// ───────────────────────── استكشف / المجتمع ─────────────────────────
class ExploreScreen extends StatefulWidget {
  const ExploreScreen({super.key});
  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<ExploreScreen> {
  List<Map<String, dynamic>> repos = [];
  bool loading = false;
  String? error;
  String remixing = '';

  @override
  void initState() {
    super.initState();
    if (Session.i.ghLinked) _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final j = await GH.api('GET', '/search/repositories?q=topic:appforge-app&sort=updated&per_page=30');
      repos = [for (final e in (j['items'] as List)) Map<String, dynamic>.from(e as Map)];
    } catch (e) {
      error = errText(e);
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _remix(Map<String, dynamic> r) async {
    final repo = r['full_name'] as String;
    final branch = (r['default_branch'] ?? 'main').toString();
    setState(() => remixing = repo);
    try {
      final raw = await GH.api('GET', '/repos/$repo/contents/appforge-spec.json', headers: {'Accept': 'application/vnd.github.raw+json'}, raw: true) as String;
      final spec = jsonDecode(raw) as Map;
      final engine = spec['engine'] == 'builtin' ? 'builtin' : 'remix';
      var files = <String, String>{};
      if (engine == 'remix') {
        files = await GH.readFiles(repo, branch, kWww);
        files.removeWhere((k, _) => !const ['index.html', 'app.js', 'style.css'].contains(k.split('/').last));
        if (files.length < 3) throw AppError('ملفات هذا التطبيق غير مكتملة.');
      }
      final idea = (spec['idea'] ?? '').toString();
      final kind = const ['app', 'game', 'social', 'store'].contains(spec['kind']) ? spec['kind'] as String : 'app';
      final p = Projects.i.create(idea.isEmpty ? repo : idea, title: '${spec['name'] ?? 'Remix'} Remix', kind: kind);
      final color = (spec['color'] ?? '').toString();
      if (RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(color)) p.color = color;
      final o = spec['orientation'];
      p.orientation = o == 'portrait' || o == 'landscape' ? o as String : 'any';
      p.engine = engine;
      p.custom = true;
      p.history.add(idea);
      p.status = 'local';
      if (engine == 'builtin') files = offlineFiles(p, idea.isEmpty ? p.name : idea);
      await LocalStore.write(p.id, files);
      Projects.i.save();
      if (mounted) Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => BuildScreen(p)));
    } catch (e) {
      if (mounted) appSnack(context, errText(e));
    } finally {
      if (mounted) setState(() => remixing = '');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('استكشف / المجتمع'), actions: [if (Session.i.ghLinked) IconButton(onPressed: loading ? null : _load, icon: const Icon(Icons.refresh))]),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          const TemplatesRow(),
          const SizedBox(height: 18),
          if (!Session.i.ghLinked)
            appCard(context,
                child: Column(children: [
                  const Text('اربط GitHub لاستعراض تطبيقات المجتمع.'),
                  const SizedBox(height: 8),
                  FilledButton(
                      onPressed: () async {
                        await Navigator.push(context, MaterialPageRoute(builder: (_) => const LinkScreen()));
                        if (mounted && Session.i.ghLinked) _load();
                      },
                      child: const Text('تسجيل الدخول إلى GitHub')),
                ])),
          if (loading) const Center(child: CircularProgressIndicator()),
          if (error != null) appCard(context, child: Column(children: [Text(error!), TextButton(onPressed: _load, child: const Text('إعادة المحاولة'))])),
          if (!loading && error == null && Session.i.ghLinked && repos.isEmpty) const Text('لا توجد تطبيقات منشورة بعد.'),
          for (final r in repos)
            appCard(context,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text((r['description'] ?? r['name']).toString(), style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text('@${r['owner']['login']}'),
                  Wrap(spacing: 8, children: [
                    TextButton(
                        onPressed: () {
                          final web = (r['homepage'] ?? '').toString();
                          openUrl(web.startsWith('https://') ? web : '${r['html_url']}/releases');
                        },
                        child: const Text('تجربة')),
                    FilledButton.tonal(onPressed: remixing.isNotEmpty ? null : () => _remix(r), child: Text(remixing == r['full_name'] ? 'جارٍ النسخ…' : 'نسخ وتعديل (Remix)')),
                  ]),
                ])),
        ]),
      );
}
