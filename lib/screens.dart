import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'core.dart';
import 'extras.dart';
import 'features.dart';
import 'i18n.dart';
import 'notify.dart';

const kBg = Color(0xFF080B24);
const kPanel = Color(0xFF111638);
const kPurple = Color(0xFF8B5CF6);
const kGreen = Color(0xFF22C55E);
const kRed = Color(0xFFEF4444);

bool _dark(BuildContext c) => Theme.of(c).brightness == Brightness.dark;

Widget appCard(BuildContext c, {required Widget child, EdgeInsets padding = const EdgeInsets.all(16)}) => Container(
      width: double.infinity,
      padding: padding,
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: _dark(c) ? kPanel : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _dark(c) ? const Color(0xFF262E63) : const Color(0xFFDCE0F2)),
      ),
      child: child,
    );

void appSnack(BuildContext c, String msg) {
  ScaffoldMessenger.of(c).showSnackBar(SnackBar(behavior: SnackBarBehavior.floating, content: Text(msg)));
}

// ───────────────────────── الجذر: الربط أو الشاشة الرئيسية ─────────────────────────
class Root extends StatelessWidget {
  const Root({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Session.i,
        builder: (_, __) => const HomeScreen(),
      );
}

// ───────────────────────── شاشة الربط السريع ─────────────────────────
class LinkScreen extends StatefulWidget {
  const LinkScreen({super.key});
  @override
  State<LinkScreen> createState() => _LinkScreenState();
}

class _LinkScreenState extends State<LinkScreen> {
  bool ghBusy = false, finishing = false;
  String? err;
  DeviceCode? code;
  bool checking = false, manual = false, manualBusy = false;
  final pasteCtl = TextEditingController();
  final cidCtl = TextEditingController();
  final patCtl = TextEditingController();

  @override
  void initState() {
    super.initState();
    wasLinked = Session.i.ghLinked;
    Session.i.addListener(_onSession);
  }

  late bool wasLinked;

  /// يغلق الشاشة تلقائيًا بعد نجاح تسجيل الدخول.
  void _onSession() {
    final now = Session.i.ghLinked;
    if (now && !wasLinked && mounted && (ModalRoute.of(context)?.isCurrent ?? false)) Navigator.maybePop(context);
    wasLinked = now;
  }

  @override
  void dispose() {
    Session.i.removeListener(_onSession);
    Session.i.cancelDevice();
    pasteCtl.dispose();
    cidCtl.dispose();
    patCtl.dispose();
    super.dispose();
  }

  Future<void> _ai() async {
    setState(() => err = null);
    try {
      await Session.i.quickOpenRouter();
    } catch (e) {
      if (mounted) setState(() => err = errText(e));
    }
  }

  Future<void> _finish() async {
    setState(() {
      finishing = true;
      err = null;
    });
    try {
      await Session.i.completeOpenRouter(pasteCtl.text);
    } catch (e) {
      if (mounted) setState(() => err = errText(e));
    } finally {
      if (mounted) setState(() => finishing = false);
    }
  }

  Future<void> _check() async {
    final d = code;
    if (d == null) return;
    setState(() {
      checking = true;
      err = null;
    });
    try {
      final ok = await Session.i.checkDeviceNow(d);
      if (!ok && mounted) appSnack(context, tr('لم تتم الموافقة بعد. أكمل الخطوات في GitHub ثم اضغط إتمام التحقق.'));
    } catch (e) {
      if (mounted) setState(() => err = errText(e));
    } finally {
      if (mounted) setState(() => checking = false);
    }
  }

  Future<void> _saveCid() async {
    setState(() {
      manualBusy = true;
      err = null;
    });
    try {
      await Session.i.saveClientId(cidCtl.text);
      cidCtl.clear();
      if (mounted) {
        setState(() => manualBusy = false);
        await _gh();
      }
    } catch (e) {
      if (mounted) setState(() => err = errText(e));
    } finally {
      if (mounted) setState(() => manualBusy = false);
    }
  }

  Future<void> _savePat() async {
    setState(() {
      manualBusy = true;
      err = null;
    });
    try {
      await Session.i.linkGithubToken(patCtl.text);
      patCtl.clear();
    } catch (e) {
      if (mounted) setState(() => err = errText(e));
    } finally {
      if (mounted) setState(() => manualBusy = false);
    }
  }

  Future<void> _gh() async {
    if (Session.i.clientId.isEmpty) {
      setState(() {
        manual = true;
        err = null;
      });
      return;
    }
    setState(() {
      ghBusy = true;
      err = null;
    });
    DeviceCode? mine;
    try {
      final d = await Session.i.startDevice();
      mine = d;
      await Clipboard.setData(ClipboardData(text: d.userCode));
      if (!mounted) return;
      setState(() => code = d);
      try {
        await launchUrl(Uri.parse(d.uri), mode: LaunchMode.externalApplication);
      } catch (_) {}
      await Session.i.pollDevice(d);
    } catch (e) {
      if (mounted && (mine == null || identical(code, mine))) setState(() => err = errText(e));
    } finally {
      if (mounted && (mine == null || identical(code, mine))) {
        setState(() {
          ghBusy = false;
          code = null;
        });
      }
    }
  }

  Widget _linkCard({required IconData icon, required String title, required String hint, required bool done, required bool busy, required VoidCallback onTap, Widget? extra}) {
    return appCard(
      context,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: (done ? kGreen : kPurple).withValues(alpha: 0.18), borderRadius: BorderRadius.circular(14)),
            child: Icon(done ? Icons.check_circle : icon, color: done ? kGreen : kPurple),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
        ]),
        const SizedBox(height: 8),
        Text(hint, style: TextStyle(fontSize: 13, color: Theme.of(context).hintColor)),
        const SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16), backgroundColor: done ? kGreen : kPurple, foregroundColor: Colors.white),
            onPressed: (done || busy) ? null : onTap,
            icon: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Icon(done ? Icons.check : Icons.bolt),
            label: Text(done ? 'تم الربط ✓' : (busy ? 'بانتظار موافقتك...' : 'موافق'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          ),
        ),
        if (extra != null) extra,
      ]),
    );
  }

  Widget? _ghExtra(Session s) {
    final showManual = manual || (s.clientId.isEmpty && code == null);
    if (code == null && !showManual) {
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: TextButton(onPressed: () => setState(() => manual = true), child: const Text('أو اربط بتوكن / Client ID يدويًا')),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (code != null) ...[
          Center(child: Column(children: [
            const Text('اكتب هذا الكود في صفحة GitHub'),
            const SizedBox(height: 8),
            SelectableText(code!.userCode, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: 4)),
            const SizedBox(height: 4),
            const Text('تم نسخه تلقائيًا. بعد الموافقة ستعود هنا تلقائيًا.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12)),
          ])),
          const SizedBox(height: 8),
          Wrap(spacing: 8, alignment: WrapAlignment.center, children: [
            FilledButton.tonalIcon(onPressed: () => launchUrl(Uri.parse(code!.uri), mode: LaunchMode.externalApplication), icon: const Icon(Icons.open_in_new, size: 16), label: const Text('فتح صفحة التفويض')),
            FilledButton.tonalIcon(
              onPressed: checking ? null : _check,
              icon: checking ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.verified, size: 16),
              label: const Text('إتمام التحقق'),
            ),
            TextButton.icon(onPressed: () => Clipboard.setData(ClipboardData(text: code!.userCode)), icon: const Icon(Icons.copy, size: 16), label: const Text('نسخ الكود')),
            TextButton(
                onPressed: () {
                  Session.i.cancelDevice();
                  setState(() {
                    code = null;
                    ghBusy = false;
                  });
                },
                child: const Text('إلغاء')),
          ]),
        ] else ...[
          if (s.clientId.isEmpty) ...[
            const Text('لم يُضبط Client ID في هذه النسخة. الصق Client ID الخاص بتطبيق GitHub OAuth (مع تفعيل Device Flow) لتفعيل الربط بضغطة واحدة:', style: TextStyle(fontSize: 12)),
            const SizedBox(height: 8),
            TextField(
              controller: cidCtl,
              maxLines: 1,
              autocorrect: false,
              enableSuggestions: false,
              inputFormatters: [FilteringTextInputFormatter.deny(RegExp(r'\s'))],
              decoration: const InputDecoration(hintText: 'Client ID'),
            ),
            const SizedBox(height: 8),
            FilledButton.tonal(onPressed: manualBusy ? null : _saveCid, child: const Text('حفظ Client ID والمتابعة')),
            const SizedBox(height: 16),
          ],
          const Text('أو الصق Personal Access Token (بصلاحيتي repo و workflow) للربط الفوري:', style: TextStyle(fontSize: 12)),
          const SizedBox(height: 8),
          TextField(
            controller: patCtl,
            maxLines: 1,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            inputFormatters: [FilteringTextInputFormatter.deny(RegExp(r'\s'))],
            onSubmitted: (_) => manualBusy ? null : _savePat(),
            decoration: const InputDecoration(hintText: 'ghp_… / github_pat_…'),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            FilledButton.tonal(onPressed: manualBusy ? null : _savePat, child: const Text('ربط بالتوكن')),
            TextButton(
              onPressed: () => launchUrl(Uri.parse('https://github.com/settings/tokens/new?scopes=repo,workflow&description=AppForge'), mode: LaunchMode.externalApplication),
              child: const Text('إنشاء توكن'),
            ),
          ]),
        ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: ListenableBuilder(
                listenable: Listenable.merge([Session.i, L10n.i]),
                builder: (context, _) {
                  final s = Session.i;
                  return Column(mainAxisSize: MainAxisSize.min, children: [
                    Wrap(spacing: 8, children: [
                      for (final l in const [('ar', 'العربية'), ('en', 'English'), ('fr', 'Français'), ('es', 'Español')])
                        ChoiceChip(label: Text(l.$2), selected: L10n.i.lang == l.$1, onSelected: (_) => L10n.i.setLang(l.$1)),
                    ]),
                    const SizedBox(height: 18),
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [kPurple, Color(0xFF22D3EE)])),
                      child: const Icon(Icons.auto_awesome, color: Colors.white, size: 38),
                    ),
                    const SizedBox(height: 14),
                    const Text('AppForge', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    const Text('اربط GitHub بضغطة «موافق» واحدة لتبدأ البناء. الذكاء الاصطناعي اختياري، والبناء الاحترافي يعمل بدونه.', textAlign: TextAlign.center),
                    if (s.ghLinked) ...[
                      const SizedBox(height: 10),
                      Text('@${s.login}'),
                      OutlinedButton.icon(style: OutlinedButton.styleFrom(foregroundColor: kRed), onPressed: () => logoutFlow(context), icon: const Icon(Icons.logout), label: const Text('تسجيل الخروج من GitHub')),
                    ],
                    const SizedBox(height: 22),
                    _linkCard(
                      icon: Icons.psychology,
                      title: 'ربط الذكاء الاصطناعي بضغطة واحدة (اختياري)',
                      hint: 'يفتح المتصفح، تضغط «Authorize» ثم يعود التطبيق تلقائيًا مربوطًا بالموديل المجاني.',
                      done: s.aiLinked,
                      busy: s.orPending,
                      onTap: _ai,
                      extra: (!s.orPending || s.aiLinked)
                          ? null
                          : Padding(
                              padding: const EdgeInsets.only(top: 14),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                const Text('لم يعد التطبيق تلقائيًا؟ الصق الرابط الذي ظهر في المتصفح (أو الكود) هنا ثم اضغط إتمام الربط.', style: TextStyle(fontSize: 12)),
                                const SizedBox(height: 4),
                                const Text('يمكنك لصق المفتاح (sk-or-v1-...) مباشرة أو لصق رابط/كود التفويض ثم الضغط على إتمام الربط', style: TextStyle(fontSize: 12)),
                                const SizedBox(height: 8),
                                TextField(
                                  controller: pasteCtl,
                                  maxLines: 1,
                                  keyboardType: TextInputType.url,
                                  autocorrect: false,
                                  enableSuggestions: false,
                                  textInputAction: TextInputAction.done,
                                  inputFormatters: [FilteringTextInputFormatter.deny(RegExp(r'\s'))],
                                  onSubmitted: (_) => finishing ? null : _finish(),
                                  decoration: const InputDecoration(hintText: 'sk-or-v1-…  /  appforge://openrouter/callback?code=…'),
                                ),
                                const SizedBox(height: 8),
                                Wrap(spacing: 8, children: [
                                  FilledButton.tonal(onPressed: finishing ? null : _finish, child: const Text('إتمام الربط')),
                                  TextButton.icon(
                                    onPressed: () async {
                                      final d = await Clipboard.getData('text/plain');
                                      if (d?.text != null) pasteCtl.text = d!.text!.replaceAll(RegExp(r'\s+'), '');
                                    },
                                    icon: const Icon(Icons.paste, size: 16),
                                    label: const Text('لصق من الحافظة'),
                                  ),
                                  TextButton(onPressed: _ai, child: const Text('إعادة فتح المتصفح')),
                                  TextButton(onPressed: Session.i.cancelQuick, child: const Text('إلغاء')),
                                ]),
                              ]),
                            ),
                    ),
                    _linkCard(
                      icon: Icons.hub,
                      title: 'ربط GitHub بضغطة واحدة',
                      hint: 'يُنسخ الكود تلقائيًا ويفتح github.com/login/device، تضغط موافق فقط.',
                      done: s.ghLinked,
                      busy: ghBusy,
                      onTap: _gh,
                      extra: s.ghLinked ? null : _ghExtra(s),
                    ),
                    if (err != null || s.linkError != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(err ?? s.linkError!, textAlign: TextAlign.center, style: const TextStyle(color: kRed)),
                      ),
                  ]);
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ───────────────────────── الشاشة الرئيسية: كتابة الفكرة ─────────────────────────
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final ctl = TextEditingController();
  static const examples = [
    'لعبة قفز ثنائية الأبعاد بفيزياء وأصوات و5 مراحل',
    'تطبيق أذكار الصباح والمساء مع عدّاد',
    'تطبيق أشعار مع المفضلة والبحث',
    'تطبيق أدوات: حاسبة ومحوّل وحدات ومؤقّت',
  ];

  @override
  void dispose() {
    ctl.dispose();
    super.dispose();
  }

  void _make() {
    final idea = ctl.text.trim();
    if (idea.length < 8) {
      appSnack(context, 'اكتب فكرتك بتفصيل أكثر قليلًا.');
      return;
    }
    final p = Projects.i.create(idea);
    ctl.clear();
    Navigator.push(context, MaterialPageRoute(builder: (_) => BuildScreen(p, idea: idea)));
  }

  Future<void> _delete(Project p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('حذف المشروع؟'),
        content: const Text('سيُحذف المشروع من هذا التطبيق فقط، ويبقى المستودع على GitHub.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('حذف')),
        ],
      ),
    );
    if (ok == true) Projects.i.remove(p);
  }

  (String, Color) _status(Project p) {
    switch (p.status) {
      case 'ok':
        return ('جاهز ✓', kGreen);
      case 'building':
        return ('قيد البناء', kPurple);
      case 'failed':
        return ('فشل البناء', kRed);
      case 'local':
        return ('محفوظ على الجهاز', Colors.orange);
      default:
        return ('جديد', Colors.grey);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('AppForge', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          IconButton(tooltip: tr('استكشف / المجتمع'), icon: const Icon(Icons.explore), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ExploreScreen()))),
          IconButton(tooltip: tr('الإعدادات'), icon: const Icon(Icons.settings), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen()))),
        ],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('ماذا تريد أن نبني؟', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        const Text('اكتب فكرتك: تطبيق أدوات، شعر، تواصل، أو لعبة تفاعلية بفيزياء وأصوات ومراحل.'),
        const SizedBox(height: 12),
        TextField(
          controller: ctl,
          minLines: 5,
          maxLines: 9,
          textInputAction: TextInputAction.newline,
          decoration: InputDecoration(hintText: tr('اشرح الفكرة بأي تفاصيل تحب: الميزات، الألوان، اللغة…')),
        ),
        const SizedBox(height: 10),
        InputTools(ctl),
        ListenableBuilder(
          listenable: Session.i,
          builder: (context, _) => Session.i.ghLinked
              ? const SizedBox()
              : TextButton.icon(onPressed: () => openLink(context), icon: const Icon(Icons.link), label: const Text('غير مربوط بـ GitHub · سجّل الدخول لبناء APK')),
        ),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final e in examples) ActionChip(label: Text(e, style: const TextStyle(fontSize: 12)), onPressed: () => ctl.text = tr(e)),
        ]),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 18), backgroundColor: kPurple, foregroundColor: Colors.white),
            onPressed: _make,
            icon: const Icon(Icons.rocket_launch),
            label: const Text('اصنع التطبيق الآن', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          ),
        ),
        const SizedBox(height: 18),
        const TemplatesRow(),
        const SizedBox(height: 18),
        ListenableBuilder(
          listenable: Projects.i,
          builder: (context, _) {
            final items = Projects.i.items;
            final up = Projects.i.uploaded;
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              appCard(
                context,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    const Icon(Icons.cloud_done, color: kGreen),
                    const SizedBox(width: 10),
                    const Expanded(child: Text('التطبيقات المرفوعة', style: TextStyle(fontWeight: FontWeight.w700))),
                    Text('${up.length} / ${items.length}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: kGreen)),
                  ]),
                  if (up.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    for (final u in up.take(5))
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Row(children: [
                          const Icon(Icons.check_circle, size: 16, color: kGreen),
                          const SizedBox(width: 8),
                          Expanded(child: Text(u.name.isEmpty ? 'AppForge' : u.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
                          Text(u.uploadedAt.length >= 10 ? u.uploadedAt.substring(0, 10) : '', style: const TextStyle(fontSize: 11)),
                        ]),
                      ),
                  ],
                ]),
              ),
              const Text('مشاريعي', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              for (final p in items)
                appCard(
                  context,
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: ListTile(
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => BuildScreen(p))),
                    leading: Icon(p.kind == 'game' ? Icons.sports_esports : Icons.apps, color: kPurple),
                    title: Text(p.name.isEmpty ? 'AppForge' : p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(_status(p).$1 + (p.upload == 'uploaded' ? '  ·  ☁️ ' + tr('مرفوع') : (p.upload == 'failed' ? '  ·  ⚠️ ' + tr('فشل الرفع') : '')), style: TextStyle(color: _status(p).$2)),
                    trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => _delete(p)),
                  ),
                ),
            ]);
          },
        ),
      ]),
    );
  }
}

// ───────────────────────── شاشة البناء والتقدّم ─────────────────────────
class BuildScreen extends StatefulWidget {
  const BuildScreen(this.p, {super.key, this.idea});
  final Project p;
  final String? idea;
  @override
  State<BuildScreen> createState() => _BuildScreenState();
}

class _BuildScreenState extends State<BuildScreen> {
  late final Job job = Job.of(widget.p);
  final editCtl = TextEditingController();

  @override
  void initState() {
    super.initState();
    final idea = widget.idea;
    if (idea != null) WidgetsBinding.instance.addPostFrameCallback((_) => job.start(idea));
  }

  @override
  void dispose() {
    editCtl.dispose();
    super.dispose();
  }

  void _edit() {
    final t = editCtl.text.trim();
    if (t.length < 4) {
      appSnack(context, 'اكتب التعديل المطلوب.');
      return;
    }
    editCtl.clear();
    FocusScope.of(context).unfocus();
    job.edit(t);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    return Scaffold(
      appBar: AppBar(title: Text(p.name.isEmpty ? 'AppForge' : p.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: ListenableBuilder(
        listenable: job,
        builder: (context, _) {
          final busy = job.busy;
          final logs = job.logs.length > 14 ? job.logs.sublist(job.logs.length - 14) : job.logs;
          return ListView(padding: const EdgeInsets.all(16), children: [
            appCard(
              context,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(spacing: 8, runSpacing: 6, children: [
                  for (var i = 0; i < Job.stages.length; i++)
                    Chip(
                      avatar: Icon(
                        p.status == 'ok' || (busy && job.stage > i + 1) ? Icons.check_circle : (busy && job.stage == i + 1 ? Icons.autorenew : Icons.radio_button_unchecked),
                        size: 18,
                        color: p.status == 'ok' || (busy && job.stage > i + 1) ? kGreen : (busy && job.stage == i + 1 ? kPurple : Colors.grey),
                      ),
                      label: Text(Job.stages[i], style: const TextStyle(fontSize: 12)),
                    ),
                ]),
                if (busy) ...[
                  const SizedBox(height: 12),
                  LinearProgressIndicator(value: job.progress),
                  const SizedBox(height: 8),
                  const Text('قد يستغرق البناء عدة دقائق. يمكنك إبقاء التطبيق مفتوحًا.', style: TextStyle(fontSize: 12)),
                ],
              ]),
            ),
            if (logs.isNotEmpty)
              appCard(
                context,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('سجل العمل', style: TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  for (final l in logs) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(l, style: const TextStyle(fontSize: 13))),
                ]),
              ),
            if (job.error != null)
              appCard(
                context,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(job.error!, style: const TextStyle(color: kRed)),
                  if (job.failLog != null)
                    TextButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: job.failLog!));
                        appSnack(context, 'تم نسخ سجل الخطأ.');
                      },
                      icon: const Icon(Icons.copy, size: 16),
                      label: const Text('نسخ سجل الخطأ'),
                    ),
                ]),
              ),
            if (job.notice != null) appCard(context, child: Text(job.notice!)),
            if (!busy && (p.apk.isNotEmpty || (p.repo.isNotEmpty && (p.run > 0 || p.status == 'ok'))))
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(children: [
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 18), backgroundColor: kGreen, foregroundColor: Colors.white),
                      onPressed: job.getAndInstall,
                      icon: const Icon(Icons.install_mobile),
                      label: const Text('تثبيت', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                    ),
                  ),
                  if (p.repo.isNotEmpty)
                    TextButton(
                      onPressed: () => launchUrl(Uri.parse(p.releaseUrl.isEmpty ? 'https://github.com/${p.repo}/releases' : p.releaseUrl), mode: LaunchMode.externalApplication),
                      child: const Text('تنزيل APK يدويًا من الإصدارات'),
                    ),
                ]),
              ),
            if (!busy && p.status == 'ok' && p.apk.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: p.upload == 'uploaded'
                    ? appCard(
                        context,
                        child: Row(children: [
                          const Icon(Icons.cloud_done, color: kGreen),
                          const SizedBox(width: 10),
                          Expanded(child: Text(tr('تم رفع التطبيق') + (p.uploadedAt.isEmpty ? '' : ' · ${p.uploadedAt}'))),
                          TextButton(onPressed: () => launchUrl(Uri.parse(p.releaseUrl.isEmpty ? 'https://github.com/${p.repo}/releases' : p.releaseUrl), mode: LaunchMode.externalApplication), child: const Text('فتح الإصدار')),
                        ]),
                      )
                    : OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
                        onPressed: p.upload == 'uploading' ? null : job.upload,
                        icon: p.upload == 'uploading' ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.cloud_upload),
                        label: Text(p.upload == 'failed' ? 'إعادة محاولة رفع التطبيق' : 'رفع التطبيق', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                      ),
              ),
            if (!busy && p.status == 'failed')
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16), backgroundColor: kRed, foregroundColor: Colors.white),
                  onPressed: job.fix,
                  icon: const Icon(Icons.build),
                  label: const Text('إصلاح تلقائي', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                ),
              ),
            if (!busy && (p.status != 'new' || p.history.isNotEmpty)) ...[
              Wrap(spacing: 8, runSpacing: 8, children: [
                FilledButton.icon(
                  onPressed: () => Session.i.ghLinked ? job.build() : openLink(context),
                  icon: const Icon(Icons.android),
                  label: const Text('بناء APK'),
                ),
                OutlinedButton.icon(onPressed: job.exportHtml, icon: const Icon(Icons.html), label: const Text('تصدير ويب (ملف HTML)')),
                OutlinedButton.icon(
                  onPressed: () async {
                    if (!Session.i.ghLinked) return openLink(context);
                    if (await ask(context, 'نشر رابط ويب', kPublicWarning)) job.publishWeb();
                  },
                  icon: const Icon(Icons.public),
                  label: const Text('نشر رابط ويب'),
                ),
                OutlinedButton.icon(
                  onPressed: () async {
                    final ok = await showDialog<bool>(context: context, builder: (_) => IdentityDialog(p));
                    if (ok == true && mounted) {
                      setState(() {});
                      job.applyIdentity();
                    }
                  },
                  icon: const Icon(Icons.palette),
                  label: const Text('هوية التطبيق'),
                ),
                if (p.status == 'ok')
                  OutlinedButton.icon(
                    onPressed: () async {
                      if (!Session.i.ghLinked) return openLink(context);
                      if (await ask(context, 'نشر في المجتمع', kPublicWarning)) job.publishCommunity();
                    },
                    icon: const Icon(Icons.groups),
                    label: Text(p.community ? 'تحديث النشر في المجتمع' : 'نشر في المجتمع'),
                  ),
              ]),
              if (p.webUrl.isNotEmpty)
                Row(children: [
                  Expanded(child: SelectableText(p.webUrl, textDirection: TextDirection.ltr)),
                  IconButton(icon: const Icon(Icons.copy), onPressed: () => Clipboard.setData(ClipboardData(text: p.webUrl))),
                  IconButton(icon: const Icon(Icons.open_in_new), onPressed: () => openUrl(p.webUrl)),
                ]),
              const SizedBox(height: 8),
              if (p.repo.isNotEmpty) Wrap(spacing: 8, children: [
                OutlinedButton.icon(onPressed: job.resume, icon: const Icon(Icons.refresh), label: const Text('تحقق من البناء')),
                OutlinedButton.icon(onPressed: () => launchUrl(Uri.parse('https://github.com/${p.repo}'), mode: LaunchMode.externalApplication), icon: const Icon(Icons.open_in_new), label: const Text('فتح المستودع')),
              ]),
              const SizedBox(height: 16),
              const Text('عدّل التطبيق', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              TextField(controller: editCtl, minLines: 2, maxLines: 5, decoration: InputDecoration(hintText: tr('مثال: أضف الوضع الليلي وغيّر اللون الأساسي إلى الأخضر'))),
              const SizedBox(height: 8),
              FilledButton.icon(onPressed: _edit, icon: const Icon(Icons.edit), label: const Text('تعديل التطبيق')),
            ],
          ]);
        },
      ),
    );
  }
}

// ───────────────────────── الإعدادات ─────────────────────────
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Future<void> _confirm(BuildContext c, String title, String body, Future<void> Function() act, String done) async {
    final ok = await showDialog<bool>(
      context: c,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('تأكيد')),
        ],
      ),
    );
    if (ok == true) {
      await act();
      if (c.mounted) appSnack(c, done);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الإعدادات')),
      body: ListenableBuilder(
        listenable: Listenable.merge([L10n.i, Session.i, Notifier.i, Projects.i]),
        builder: (context, _) {
          final s = Session.i;
          return ListView(padding: const EdgeInsets.all(16), children: [
            const ProfileCard(),
            appCard(
              context,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('اللغة', style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'ar', label: Text('العربية')),
                      ButtonSegment(value: 'en', label: Text('English')),
                      ButtonSegment(value: 'fr', label: Text('Français')),
                      ButtonSegment(value: 'es', label: Text('Español')),
                    ],
                    selected: {L10n.i.lang},
                    onSelectionChanged: (v) => L10n.i.setLang(v.first),
                  ),
                ),
                const SizedBox(height: 16),
                const Text('المظهر', style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'dark', label: Text('ليلي'), icon: Icon(Icons.dark_mode, size: 16)),
                      ButtonSegment(value: 'light', label: Text('نهاري'), icon: Icon(Icons.light_mode, size: 16)),
                      ButtonSegment(value: 'system', label: Text('تلقائي'), icon: Icon(Icons.brightness_auto, size: 16)),
                    ],
                    selected: {L10n.i.theme},
                    onSelectionChanged: (v) => L10n.i.setTheme(v.first),
                  ),
                ),
              ]),
            ),
            appCard(
              context,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Column(children: [
                SwitchListTile(
                  secondary: const Icon(Icons.notifications_active),
                  title: const Text('تفعيل الإشعارات'),
                  subtitle: const Text('تنبيهك عند بدء البناء ونجاحه وعند الأخطاء أو نفاد الرصيد/الحد.', style: TextStyle(fontSize: 12)),
                  value: Notifier.i.enabled,
                  onChanged: (v) => Notifier.i.setEnabled(v),
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.cloud_upload),
                  title: const Text('رفع التطبيق تلقائيًا بعد البناء'),
                  subtitle: const Text('يُسجَّل التطبيق كمرفوع على GitHub فور اكتمال بنائه مع إشعار بالحالة.', style: TextStyle(fontSize: 12)),
                  value: s.autoUpload,
                  onChanged: (v) => s.setAutoUpload(v),
                ),
                ListTile(
                  leading: const Icon(Icons.notification_add),
                  title: const Text('اختبار إشعار'),
                  onTap: () async {
                    final ok = await Notifier.i.test();
                    if (!ok && context.mounted) appSnack(context, 'إشعارات النظام معطّلة. فعّلها لـ AppForge من إعدادات أندرويد.');
                  },
                ),
              ]),
            ),
            _KeysCard(),
            _CustomKeyCard(),
            const MultiKeysCard(),
            appCard(
              context,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: ListTile(
                leading: const Icon(Icons.extension, color: kPurple),
                title: const Text('ربط التطبيقات والخدمات'),
                subtitle: const Text('أضف خدمات وميزات خارجية للتطبيقات المولّدة.', style: TextStyle(fontSize: 12)),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const IntegrationsScreen())),
              ),
            ),
            appCard(
              context,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Column(children: [
                ListTile(
                  leading: Icon(Icons.hub, color: s.ghLinked ? kGreen : Colors.grey),
                  title: const Text('حساب GitHub'),
                  subtitle: Text(s.ghLinked ? 'تم الربط ✓ · @${s.login}' : 'غير مربوط'),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                  child: SizedBox(
                    width: double.infinity,
                    child: s.ghLinked
                        ? OutlinedButton.icon(style: OutlinedButton.styleFrom(foregroundColor: kRed), onPressed: () => logoutFlow(context), icon: const Icon(Icons.logout), label: const Text('تسجيل الخروج من GitHub'))
                        : FilledButton.icon(onPressed: () => openLink(context), icon: const Icon(Icons.login), label: const Text('تسجيل الدخول إلى GitHub')),
                  ),
                ),
              ]),
            ),
            appCard(
              context,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('إدارة البيانات', style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Text('${tr('المشاريع')}: ${Projects.i.items.length}  ·  ${tr('المرفوعة')}: ${Projects.i.uploadedCount}', style: const TextStyle(fontSize: 13)),
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  OutlinedButton.icon(
                    onPressed: () => _confirm(context, tr('حذف ملفات APK؟'), tr('تُحذف الملفات المنزّلة من الجهاز فقط، وتبقى المشاريع والمستودعات.'), () async => Projects.i.clearApks(), tr('تم الحذف')),
                    icon: const Icon(Icons.delete_sweep, size: 18),
                    label: const Text('حذف ملفات APK'),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: kRed),
                    onPressed: () => _confirm(context, tr('حذف كل المشاريع؟'), tr('سيُحذف سجل المشاريع من هذا التطبيق فقط، وتبقى المستودعات على GitHub.'), Session.i.clearAppData, tr('تم الحذف')),
                    icon: const Icon(Icons.delete_forever, size: 18),
                    label: const Text('حذف كل المشاريع'),
                  ),
                ]),
              ]),
            ),
            const ContactCard(),
            const SizedBox(height: 8),
            const Center(child: Text('AppForge 3.1', style: TextStyle(fontSize: 12))),
          ]);
        },
      ),
    );
  }
}

/// مفاتيح الذكاء الاصطناعي الاختيارية: Gemini و OpenRouter. وجودها يعزّز التوليد، وغيابها لا يوقف أي شيء.
class _KeysCard extends StatefulWidget {
  const _KeysCard();
  @override
  State<_KeysCard> createState() => _KeysCardState();
}

class _KeysCardState extends State<_KeysCard> {
  final gem = TextEditingController();
  final orc = TextEditingController();
  bool gemBusy = false, orBusy = false;
  String? err;

  @override
  void dispose() {
    gem.dispose();
    orc.dispose();
    super.dispose();
  }

  Future<void> _saveGem() async {
    setState(() {
      gemBusy = true;
      err = null;
    });
    try {
      await Session.i.saveGeminiKey(gem.text);
      gem.clear();
      if (mounted) appSnack(context, tr('تم حفظ مفتاح Gemini ✅'));
    } catch (e) {
      if (mounted) setState(() => err = errText(e));
    } finally {
      if (mounted) setState(() => gemBusy = false);
    }
  }

  Future<void> _saveOr() async {
    setState(() {
      orBusy = true;
      err = null;
    });
    try {
      await Session.i.completeOpenRouter(orc.text);
      orc.clear();
    } catch (e) {
      if (mounted) setState(() => err = errText(e));
    } finally {
      if (mounted) setState(() => orBusy = false);
    }
  }

  Future<void> _openOr() async {
    setState(() => err = null);
    try {
      await Session.i.quickOpenRouter();
    } catch (e) {
      if (mounted) setState(() => err = errText(e));
    }
  }

  String _mask(String k) => k.length <= 8 ? '••••' : '••••${k.substring(k.length - 4)}';

  @override
  Widget build(BuildContext context) {
    final s = Session.i;
    return appCard(
      context,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.key, color: kPurple),
          const SizedBox(width: 10),
          const Expanded(child: Text('مفاتيح الذكاء الاصطناعي (اختيارية)', style: TextStyle(fontWeight: FontWeight.w700))),
        ]),
        const SizedBox(height: 6),
        const Text('البناء الاحترافي يعمل كاملًا بدون أي مفتاح. إضافة مفتاح تعزّز جودة التوليد فقط، وتُحفظ المفاتيح على جهازك.', style: TextStyle(fontSize: 12)),
        const SizedBox(height: 14),
        const Text('Gemini', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        if (s.geminiLinked)
          Row(children: [
            const Icon(Icons.check_circle, color: kGreen, size: 18),
            const SizedBox(width: 8),
            Expanded(child: Text('${tr('تم الربط ✓')} · ${_mask(s.geminiKey)}')),
            TextButton(onPressed: s.unlinkGemini, child: const Text('حذف المفتاح')),
          ])
        else ...[
          TextField(
            controller: gem,
            obscureText: true,
            maxLines: 1,
            autocorrect: false,
            enableSuggestions: false,
            inputFormatters: [FilteringTextInputFormatter.deny(RegExp(r'\s'))],
            onSubmitted: (_) => gemBusy ? null : _saveGem(),
            decoration: const InputDecoration(hintText: 'AIza…'),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            FilledButton.tonal(onPressed: gemBusy ? null : _saveGem, child: gemBusy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('تحقق وحفظ')),
            TextButton(onPressed: () => launchUrl(Uri.parse('https://aistudio.google.com/apikey'), mode: LaunchMode.externalApplication), child: const Text('الحصول على مفتاح')),
          ]),
        ],
        const Divider(height: 28),
        const Text('OpenRouter', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        if (s.aiLinked)
          Row(children: [
            const Icon(Icons.check_circle, color: kGreen, size: 18),
            const SizedBox(width: 8),
            Expanded(child: Text('${tr('تم الربط ✓')} · ${_mask(s.aiKey)}')),
            TextButton(onPressed: s.unlinkAi, child: const Text('فك الربط')),
          ])
        else ...[
          TextField(
            controller: orc,
            maxLines: 1,
            autocorrect: false,
            enableSuggestions: false,
            inputFormatters: [FilteringTextInputFormatter.deny(RegExp(r'\s'))],
            onSubmitted: (_) => orBusy ? null : _saveOr(),
            decoration: const InputDecoration(hintText: 'sk-or-v1-…'),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            FilledButton.tonal(onPressed: orBusy ? null : _saveOr, child: const Text('إتمام الربط')),
            TextButton(onPressed: _openOr, child: const Text('ربط بضغطة واحدة')),
          ]),
        ],
        if (err != null || s.linkError != null)
          Padding(padding: const EdgeInsets.only(top: 8), child: Text(err ?? s.linkError!, style: const TextStyle(color: kRed))),
      ]),
    );
  }
}

/// مزوّد إضافي متوافق مع OpenAI.
class _CustomKeyCard extends StatefulWidget {
  const _CustomKeyCard();
  @override
  State<_CustomKeyCard> createState() => _CustomKeyCardState();
}

class _CustomKeyCardState extends State<_CustomKeyCard> {
  final url = TextEditingController(), key_ = TextEditingController(), model = TextEditingController();
  bool busy = false;

  @override
  void dispose() {
    url.dispose();
    key_.dispose();
    model.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => busy = true);
    try {
      await Session.i.saveCustom(url.text, key_.text, model.text);
      key_.clear();
    } catch (e) {
      if (mounted) appSnack(context, errText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _field(TextEditingController c, String hint, {bool secret = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(controller: c, obscureText: secret, autocorrect: false, enableSuggestions: false, textDirection: TextDirection.ltr, decoration: InputDecoration(hintText: hint)),
      );

  @override
  Widget build(BuildContext context) {
    final s = Session.i;
    return appCard(
      context,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('مزوّد آخر (متوافق مع OpenAI)', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        if (s.customLinked)
          Row(children: [
            Expanded(child: Text('${s.customModel}\n${s.customUrl}')),
            TextButton(onPressed: s.unlinkCustom, child: const Text('حذف المفتاح')),
          ])
        else ...[
          _field(url, 'https://…/v1'),
          _field(key_, 'API key', secret: true),
          _field(model, 'model'),
          FilledButton.tonal(onPressed: busy ? null : _save, child: const Text('تحقق وحفظ')),
        ],
      ]),
    );
  }
}
