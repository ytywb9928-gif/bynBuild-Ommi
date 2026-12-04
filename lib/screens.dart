import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'core.dart';

const kBg = Color(0xFF080B24);
const kPanel = Color(0xFF111638);
const kLine = Color(0xFF282E61);
const kMuted = Color(0xFFA8AFD0);
const kPurple = Color(0xFF8B5CF6);
const kGrad = LinearGradient(colors: [Color(0xFF7639ED), Color(0xFF315CFF)]);

Color hexColor(String h) {
  try {
    return Color(int.parse('FF${h.replaceAll('#', '')}', radix: 16));
  } catch (_) {
    return kPurple;
  }
}

void snack(BuildContext c, String m) =>
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m), behavior: SnackBarBehavior.floating));

Future<void> openUrl(String u) => launchUrl(Uri.parse(u), mode: LaunchMode.externalApplication);

// ───────────── عناصر مشتركة ─────────────
class GradButton extends StatelessWidget {
  const GradButton({super.key, required this.label, this.icon, this.onTap, this.loading = false, this.outline = false});
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool loading, outline;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null && !loading;
    return Opacity(
      opacity: enabled || loading ? 1 : 0.5,
      child: Material(
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(
            gradient: outline ? null : kGrad,
            color: outline ? const Color(0x14FFFFFF) : null,
            border: outline ? Border.all(color: kLine) : null,
            borderRadius: BorderRadius.circular(14),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: enabled ? onTap : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 18),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (loading)
                    const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                  else if (icon != null)
                    Icon(icon, size: 20, color: Colors.white),
                  if (loading || icon != null) const SizedBox(width: 8),
                  Flexible(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w800, color: Colors.white), textAlign: TextAlign.center)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.margin = const EdgeInsets.only(bottom: 14)});
  final Widget child;
  final EdgeInsets margin;
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        margin: margin,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: kPanel, borderRadius: BorderRadius.circular(20), border: Border.all(color: kLine)),
        child: child,
      );
}

class LogoMark extends StatelessWidget {
  const LogoMark({super.key, this.size = 44});
  final double size;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * 0.28),
          gradient: const LinearGradient(
              begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0xFFA78BFA), Color(0xFF6D4AFF), Color(0xFF22D3EE)]),
        ),
        child: Icon(Icons.auto_awesome, color: Colors.white, size: size * 0.55),
      );
}

// ───────────── الدخول: GitHub ثم مفتاح الذكاء الاصطناعي ─────────────
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key});
  @override
  State<SetupScreen> createState() => _SetupState();
}

class _SetupState extends State<SetupScreen> {
  final _pat = TextEditingController();
  final _cid = TextEditingController(text: Session.i.clientId);
  final _key = TextEditingController();
  final _model = TextEditingController(text: Session.i.aiModel);
  String _prov = Session.i.provider;
  String? _busy, _err;
  bool _patMode = false;
  DeviceCode? _dev;

  @override
  void dispose() {
    Session.i.cancelDevice();
    Session.i.cancelQuick();
    _pat.dispose();
    _cid.dispose();
    _key.dispose();
    _model.dispose();
    super.dispose();
  }

  Future<void> _run(String key, Future<void> Function() f) async {
    setState(() {
      _busy = key;
      _err = null;
    });
    try {
      await f();
    } catch (e) {
      _err = errText(e);
    }
    if (mounted) setState(() => _busy = null);
  }

  Future<void> _device() async {
    await Session.i.setClientId(_cid.text);
    await _run('gh', () async {
      final d = await Session.i.startDevice();
      if (mounted) setState(() => _dev = d);
      await Clipboard.setData(ClipboardData(text: d.userCode));
      await openUrl(d.uri);
      try {
        await Session.i.pollDevice(d);
      } finally {
        if (mounted) setState(() => _dev = null);
      }
    });
  }

  Widget _head(String title, String sub) => Column(children: [
        const SizedBox(height: 14),
        const Center(child: LogoMark(size: 78)),
        const SizedBox(height: 14),
        Center(child: Text(title, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900))),
        const SizedBox(height: 6),
        Center(child: Text(sub, style: const TextStyle(color: kMuted), textAlign: TextAlign.center)),
        const SizedBox(height: 22),
      ]);

  Widget _githubStep() {
    final d = _dev;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _head('أهلًا بك في AppForge', 'سجّل الدخول بحساب GitHub لتبدأ'),
      Panel(
        child: d != null
            ? Column(children: [
                const Text('اكتب هذا الكود في صفحة GitHub', style: TextStyle(color: kMuted)),
                const SizedBox(height: 10),
                SelectableText(d.userCode, textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900, letterSpacing: 4)),
                const SizedBox(height: 6),
                const Text('تم نسخه تلقائيًا. بعد الموافقة ستعود هنا تلقائيًا.', style: TextStyle(color: kMuted, fontSize: 12.5), textAlign: TextAlign.center),
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(child: GradButton(label: 'نسخ', icon: Icons.copy, outline: true, onTap: () => Clipboard.setData(ClipboardData(text: d.userCode)))),
                  const SizedBox(width: 10),
                  Expanded(child: GradButton(label: 'فتح GitHub', icon: Icons.open_in_new, onTap: () => openUrl(d.uri))),
                ]),
                const SizedBox(height: 14),
                const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                  SizedBox(width: 10),
                  Text('بانتظار موافقتك...', style: TextStyle(color: kMuted)),
                ]),
                TextButton(
                  onPressed: () {
                    Session.i.cancelDevice();
                    setState(() => _dev = null);
                  },
                  child: const Text('إلغاء'),
                ),
              ])
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                GradButton(label: 'تسجيل الدخول بجيت هاب', icon: Icons.hub_outlined, loading: _busy == 'gh', onTap: _busy != null ? null : _device),
                const SizedBox(height: 10),
                GradButton(label: 'الدخول بالكود (بديل)', icon: Icons.key, outline: true, onTap: _busy != null ? null : () => setState(() => _patMode = !_patMode)),
                if (_patMode) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: _pat,
                    obscureText: true,
                    textDirection: TextDirection.ltr,
                    decoration: const InputDecoration(hintText: 'ghp_... أو github_pat_...'),
                  ),
                  const SizedBox(height: 6),
                  const Text('أنشئ توكن (classic) من GitHub ← Settings ← Developer settings بصلاحيتي repo و workflow.', style: TextStyle(color: kMuted, fontSize: 12)),
                  const SizedBox(height: 10),
                  GradButton(label: 'دخول', icon: Icons.login, loading: _busy == 'pat', onTap: _busy != null ? null : () => _run('pat', () => Session.i.loginWithToken(_pat.text))),
                  TextButton(onPressed: () => openUrl('https://github.com/settings/tokens/new?scopes=repo,workflow&description=AppForge'), child: const Text('إنشاء توكن الآن')),
                ],
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text('GitHub Client ID (اختياري)', style: TextStyle(fontSize: 13.5, color: kMuted)),
                  children: [
                    TextField(controller: _cid, textDirection: TextDirection.ltr, decoration: const InputDecoration(hintText: 'Iv1.xxxxxxxx أو Ov23...')),
                    const SizedBox(height: 6),
                    const Text('من GitHub ← Developer settings ← OAuth Apps (فعّل Enable Device Flow). لا حاجة لـ Client Secret.', style: TextStyle(color: kMuted, fontSize: 12)),
                    const SizedBox(height: 8),
                  ],
                ),
              ]),
      ),
    ]);
  }

  Widget _aiStep() {
    final s = Session.i;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _head('ربط الذكاء الاصطناعي', 'تم الدخول كـ @${s.login}. أضف مفتاح مزوّدك ويُحفظ على هاتفك فقط'),
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (s.keys.isNotEmpty) ...[
            Text('محفوظ على هاتفك: ${s.keys.keys.map((k) => kProviders[k]).join(' ، ')} (يتم التبديل بينها تلقائيًا عند نفاد الحد)', style: const TextStyle(color: kMuted, fontSize: 12.5)),
            const SizedBox(height: 10),
            GradButton(label: 'متابعة بالمحفوظ', icon: Icons.play_arrow_rounded, onTap: s.continueSaved),
            TextButton(onPressed: s.clearKeys, child: const Text('حذف كل المفاتيح')),
            const Divider(height: 24),
          ],
          GradButton(label: 'ربط سريع بضغطة واحدة (OpenRouter)', icon: Icons.bolt, loading: _busy == 'quick', onTap: _busy != null ? null : () => _run('quick', s.quickOpenRouter)),
          const SizedBox(height: 4),
          const Text('يفتح OpenRouter للموافقة ثم يعيدك تلقائيًا دون نسخ أي مفتاح. يُخصم الاستخدام من رصيدك في OpenRouter.', style: TextStyle(color: kMuted, fontSize: 12), textAlign: TextAlign.center),
          const Divider(height: 28),
          const Text('أو أدخل مفتاحًا مباشرة', style: TextStyle(color: kMuted)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final e in kProviders.entries)
              ChoiceChip(label: Text(e.value), selected: _prov == e.key, onSelected: (_) => setState(() => _prov = e.key)),
          ]),
          const SizedBox(height: 12),
          TextField(controller: _key, obscureText: true, textDirection: TextDirection.ltr, decoration: InputDecoration(hintText: _prov == 'groq' ? 'gsk_...' : _prov == 'openrouter' ? 'sk-or-...' : 'API Key')),
          const SizedBox(height: 10),
          TextField(controller: _model, textDirection: TextDirection.ltr, decoration: InputDecoration(hintText: 'الموديل (اختياري) — ${kDefaultModels[_prov]}')),
          const SizedBox(height: 12),
          GradButton(label: 'اختبار وحفظ (إضافة كمزوّد)', icon: Icons.auto_awesome, loading: _busy == 'ai', onTap: _busy != null ? null : () => _run('ai', () => s.saveAi(_prov, _key.text, _model.text))),
          TextButton(
            onPressed: () => openUrl(_prov == 'gemini'
                ? 'https://aistudio.google.com/apikey'
                : _prov == 'openai'
                    ? 'https://platform.openai.com/api-keys'
                    : _prov == 'groq'
                        ? 'https://console.groq.com/keys'
                        : _prov == 'openrouter'
                            ? 'https://openrouter.ai/settings/keys'
                            : 'https://console.anthropic.com/settings/keys'),
            child: const Text('الحصول على مفتاح'),
          ),
          TextButton(onPressed: s.logout, child: const Text('تغيير حساب GitHub')),
        ]),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Session.i,
      builder: (context, _) {
        final s = Session.i;
        final msg = _err ?? s.error;
        return Scaffold(
          body: SafeArea(
            child: ListView(padding: const EdgeInsets.all(18), children: [
              s.token.isEmpty ? _githubStep() : _aiStep(),
              if (msg != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 12, 6, 0),
                  child: Text(msg, style: const TextStyle(color: Color(0xFFFCA5A5))),
                ),
            ]),
          ),
        );
      },
    );
  }
}

// ───────────── الرئيسية ─────────────
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeState();
}

class _HomeState extends State<HomeScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && Projects.i.items.isEmpty) {
        Navigator.push(context, MaterialPageRoute(builder: (_) => const NewProjectScreen()));
      }
    });
  }

  (String, Color) _status(Project p) {
    switch (p.status) {
      case 'ok':
        return ('جاهز · بناء ${p.run}', const Color(0xFF22C55E));
      case 'building':
        return ('قيد البناء', const Color(0xFFFBBF24));
      case 'failed':
        return ('فشل البناء', const Color(0xFFF87171));
      default:
        return ('جديد', kMuted);
    }
  }

  void _settings(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: kPanel,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('الحساب والربط', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            ListTile(leading: const Icon(Icons.person_outline), title: Text('@${Session.i.login}'), subtitle: const Text('حساب GitHub')),
            ListTile(leading: const Icon(Icons.auto_awesome), title: Text(Session.i.aiName), subtitle: const Text('الذكاء الاصطناعي')),
            const SizedBox(height: 8),
            GradButton(label: 'تسجيل الخروج من GitHub', icon: Icons.logout, outline: true, onTap: () {
              Navigator.pop(c);
              Session.i.logout();
            }),
            const SizedBox(height: 8),
            GradButton(label: 'إدارة مزوّدي الذكاء الاصطناعي', icon: Icons.swap_horiz, outline: true, onTap: () {
              Navigator.pop(c);
              Session.i.resetAi();
            }),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Row(mainAxisSize: MainAxisSize.min, children: [LogoMark(size: 30), SizedBox(width: 10), Text('AppForge', style: TextStyle(fontWeight: FontWeight.w900))]),
        actions: [IconButton(onPressed: () => _settings(context), icon: const Icon(Icons.settings_outlined))],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const NewProjectScreen())),
        icon: const Icon(Icons.add),
        label: const Text('فكرة جديدة'),
      ),
      body: ListenableBuilder(
        listenable: Projects.i,
        builder: (context, _) {
          final items = Projects.i.items;
          if (items.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(30),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const LogoMark(size: 84),
                  const SizedBox(height: 18),
                  const Text('فكرتك تستحق أن تصبح تطبيقًا', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900), textAlign: TextAlign.center),
                  const SizedBox(height: 8),
                  const Text('اكتب فكرتك، وسيبني الذكاء الاصطناعي التطبيق ويثبّته لك مباشرة.', style: TextStyle(color: kMuted), textAlign: TextAlign.center),
                ]),
              ),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
            itemCount: items.length,
            itemBuilder: (context, i) {
              final p = items[i];
              final st = _status(p);
              return Panel(
                margin: const EdgeInsets.only(bottom: 12),
                child: InkWell(
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ProjectScreen(project: p))),
                  child: Row(children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(color: hexColor(p.color), borderRadius: BorderRadius.circular(15)),
                      child: const Icon(Icons.apps_rounded, color: Colors.white),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 4),
                        Row(children: [
                          Icon(Icons.circle, size: 9, color: st.$2),
                          const SizedBox(width: 6),
                          Text(st.$1, style: TextStyle(color: st.$2, fontSize: 12.5)),
                          const SizedBox(width: 10),
                          Text(p.private ? '🔒 خاص' : '🌍 عام', style: const TextStyle(color: kMuted, fontSize: 12.5)),
                        ]),
                      ]),
                    ),
                    const Icon(Icons.chevron_left, color: kMuted),
                  ]),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

// ───────────── فكرة جديدة ─────────────
class NewProjectScreen extends StatefulWidget {
  const NewProjectScreen({super.key});
  @override
  State<NewProjectScreen> createState() => _NewProjectState();
}

class _NewProjectState extends State<NewProjectScreen> {
  final _idea = TextEditingController();
  bool _private = true;
  static const _examples = [
    'تطبيق أذكار الصباح والمساء مع عدّاد تسبيح ووضع ليلي',
    'قائمة مهام يومية مع تصنيفات وتذكير بالمهام المنجزة',
    'حاسبة مصاريف شهرية تحفظ البيانات وتعرض إجمالي كل فئة',
    'تطبيق طقس يعرض حالة الجو بمدينتي من خدمة مجانية',
  ];

  void _go() {
    final t = _idea.text.trim();
    if (t.length < 8) {
      snack(context, 'اكتب فكرتك بتفصيل أكثر قليلًا.');
      return;
    }
    final p = Projects.i.create(t, _private);
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => ProjectScreen(project: p, autoStart: t)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('فكرة جديدة')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('ماذا تريد أن نبني؟', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
        const SizedBox(height: 6),
        const Text('اشرح الفكرة بأي تفاصيل تحب: الميزات، الألوان، اللغة…', style: TextStyle(color: kMuted)),
        const SizedBox(height: 14),
        TextField(controller: _idea, minLines: 5, maxLines: 9, decoration: const InputDecoration(hintText: 'مثال: أريد تطبيق أذكار فيه أذكار الصباح والمساء ووضع ليلي…')),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final e in _examples) ActionChip(label: Text(e, style: const TextStyle(fontSize: 12)), onPressed: () => setState(() => _idea.text = e)),
        ]),
        const SizedBox(height: 14),
        Panel(
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _private,
            onChanged: (v) => setState(() => _private = v),
            title: Text(_private ? '🔒 مستودع خاص' : '🌍 مستودع عام'),
            subtitle: const Text('يمكنك نشر التطبيق لاحقًا بضغطة زر'),
          ),
        ),
        GradButton(label: 'ابنِ تطبيقي', icon: Icons.auto_awesome, onTap: _go),
      ]),
    );
  }
}

// ───────────── صفحة المشروع ─────────────
class ProjectScreen extends StatefulWidget {
  const ProjectScreen({super.key, required this.project, this.autoStart});
  final Project project;
  final String? autoStart;
  @override
  State<ProjectScreen> createState() => _ProjectState();
}

class _ProjectState extends State<ProjectScreen> {
  late final Job job = Job.of(widget.project);
  final _change = TextEditingController();
  Project get p => widget.project;

  @override
  void initState() {
    super.initState();
    if (widget.autoStart != null && !job.busy) {
      WidgetsBinding.instance.addPostFrameCallback((_) => job.start(widget.autoStart!, record: true));
    }
  }

  Widget _tracker(int stage) => Column(children: [
        for (var i = 0; i < Job.stages.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(children: [
              if (stage > i + 1)
                const Icon(Icons.check_circle, size: 20, color: Color(0xFF22C55E))
              else if (stage == i + 1)
                const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
              else
                const Icon(Icons.radio_button_unchecked, size: 20, color: kMuted),
              const SizedBox(width: 10),
              Expanded(child: Text(Job.stages[i], style: TextStyle(fontWeight: stage == i + 1 ? FontWeight.w800 : FontWeight.w500, color: stage >= i + 1 ? Colors.white : kMuted))),
            ]),
          ),
      ]);

  Future<void> _publish() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('نشر التطبيق'),
        content: Text(p.private
            ? 'سيتحول المستودع إلى عام (Public) ليتمكن أي شخص من تنزيل التطبيق عبر الرابط. سيصبح الكود (وكذلك مفتاح توقيع التطبيق) ظاهرًا للجميع. متابعة؟'
            : 'سيتم مشاركة رابط التنزيل العام لآخر إصدار.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('نشر')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await job.publish();
      await Share.share('${p.name}\nhttps://github.com/${p.repo}/releases/latest');
    } catch (e) {
      if (mounted) snack(context, errText(e));
    }
  }

  Future<void> _shareApk() async {
    if (p.apk.isEmpty || !File(p.apk).existsSync()) {
      snack(context, 'ملف APK غير موجود. اضغط «تحقق من البناء» لتنزيله.');
      return;
    }
    await Share.shareXFiles([XFile(p.apk, mimeType: 'application/vnd.android.package-archive')], text: p.name);
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('حذف من التطبيق'),
        content: const Text('سيُحذف المشروع من هذا التطبيق فقط، ويبقى المستودع على GitHub.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('حذف')),
        ],
      ),
    );
    if (ok == true && mounted) {
      Projects.i.remove(p);
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: job,
      builder: (context, _) {
        final hasApk = p.apk.isNotEmpty && File(p.apk).existsSync();
        return Scaffold(
          appBar: AppBar(
            title: Text(p.name, overflow: TextOverflow.ellipsis),
            actions: [
              if (p.repo.isNotEmpty) IconButton(tooltip: 'فتح المستودع', onPressed: () => openUrl('https://github.com/${p.repo}'), icon: const Icon(Icons.open_in_new)),
              if (!job.busy) IconButton(tooltip: 'حذف', onPressed: _delete, icon: const Icon(Icons.delete_outline)),
            ],
          ),
          body: ListView(padding: const EdgeInsets.all(16), children: [
            Panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Container(width: 46, height: 46, decoration: BoxDecoration(color: hexColor(p.color), borderRadius: BorderRadius.circular(14)), child: const Icon(Icons.apps_rounded, color: Colors.white)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(p.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                      Text(p.repo.isEmpty ? 'لم يُنشأ المستودع بعد' : p.repo, textDirection: TextDirection.ltr, style: const TextStyle(color: kMuted, fontSize: 12)),
                    ]),
                  ),
                ]),
                const SizedBox(height: 14),
                if (job.busy) ...[
                  _tracker(job.stage),
                  const SizedBox(height: 12),
                  LinearProgressIndicator(value: job.progress, minHeight: 6, borderRadius: BorderRadius.circular(6)),
                  const SizedBox(height: 10),
                  Text(job.logs.isEmpty ? 'جارٍ العمل…' : job.logs.last, style: const TextStyle(color: kMuted)),
                  const SizedBox(height: 4),
                  const Text('قد يستغرق البناء عدة دقائق. يمكنك إبقاء التطبيق مفتوحًا.', style: TextStyle(color: kMuted, fontSize: 12)),
                ] else ...[
                  if (job.error != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(job.error!, style: const TextStyle(color: Color(0xFFFCA5A5)))),
                  if (job.notice != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(job.notice!, style: const TextStyle(color: Color(0xFFFBBF24)))),
                  if (hasApk) ...[
                    GradButton(label: p.run > 1 ? 'تثبيت / تحديث التطبيق' : 'تثبيت التطبيق', icon: Icons.download_done, onTap: job.install),
                    if (p.run > 0) ...[
                      const SizedBox(height: 8),
                      GradButton(label: 'رابط تنزيل APK (GitHub)', icon: Icons.link, outline: true, onTap: () => openUrl('https://github.com/${p.repo}/releases/tag/build-${p.run}')),
                    ],
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(child: GradButton(label: 'مشاركة APK', icon: Icons.share, outline: true, onTap: _shareApk)),
                      const SizedBox(width: 8),
                      Expanded(child: GradButton(label: 'نشر', icon: Icons.public, outline: true, onTap: _publish)),
                    ]),
                  ],
                  if (p.status == 'failed') ...[
                    GradButton(label: 'إصلاح تلقائي', icon: Icons.build_circle_outlined, onTap: job.fix),
                    const SizedBox(height: 8),
                  ],
                  if (p.repo.isNotEmpty && (p.status == 'failed' || p.status == 'building' || !hasApk))
                    GradButton(label: 'تحقق من البناء', icon: Icons.refresh, outline: true, onTap: job.resume),
                ],
              ]),
            ),
            if (job.logs.isNotEmpty)
              Panel(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('سجل العمل', style: TextStyle(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  for (final l in job.logs.length > 40 ? job.logs.sublist(job.logs.length - 40) : job.logs)
                    Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Text(l, style: const TextStyle(color: kMuted, fontSize: 13))),
                ]),
              ),
            if (p.repo.isNotEmpty)
              Panel(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Text('أضف ميزة أو عدّل التطبيق', style: TextStyle(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 10),
                  TextField(controller: _change, minLines: 3, maxLines: 6, decoration: const InputDecoration(hintText: 'مثال: أضف الوضع الليلي وغيّر اللون الأساسي إلى الأخضر')),
                  const SizedBox(height: 10),
                  GradButton(
                    label: 'نفّذ التعديل وابنِ نسخة جديدة',
                    icon: Icons.bolt,
                    onTap: job.busy
                        ? null
                        : () {
                            final t = _change.text.trim();
                            if (t.isEmpty) return;
                            _change.clear();
                            FocusScope.of(context).unfocus();
                            job.start(t);
                          },
                  ),
                ]),
              ),
            if (p.history.isNotEmpty)
              Panel(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('الطلبات السابقة', style: TextStyle(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  for (var i = p.history.length - 1; i >= 0; i--)
                    Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text('${i + 1}. ${p.history[i]}', style: const TextStyle(color: kMuted, fontSize: 13))),
                ]),
              ),
          ]),
        );
      },
    );
  }
}
