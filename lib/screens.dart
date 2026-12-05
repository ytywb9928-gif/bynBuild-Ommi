import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'core.dart';
import 'i18n.dart';
import 'notify.dart';

const kBg = Color(0xFF080B24);
const kPanel = Color(0xFF111638);
const kPurple = Color(0xFF8B5CF6);
const kGreen = Color(0xFF22C55E);
const kRed = Color(0xFFEF4444);

bool _dark(BuildContext c) => Theme.of(c).brightness == Brightness.dark;

Widget _card(BuildContext c, {required Widget child, EdgeInsets padding = const EdgeInsets.all(16)}) => Container(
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

void _snack(BuildContext c, String msg) {
  ScaffoldMessenger.of(c).showSnackBar(SnackBar(behavior: SnackBarBehavior.floating, content: Text(msg)));
}

// ───────────────────────── الجذر: الربط أو الشاشة الرئيسية ─────────────────────────
class Root extends StatelessWidget {
  const Root({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Session.i,
        builder: (_, __) => Session.i.ready ? const HomeScreen() : const LinkScreen(),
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
  void dispose() {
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
      if (!ok && mounted) _snack(context, tr('لم تتم الموافقة بعد. أكمل الخطوات في GitHub ثم اضغط إتمام التحقق.'));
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
    try {
      final d = await Session.i.startDevice();
      await Clipboard.setData(ClipboardData(text: d.userCode));
      if (!mounted) return;
      setState(() => code = d);
      try {
        await launchUrl(Uri.parse(d.uri), mode: LaunchMode.externalApplication);
      } catch (_) {}
      await Session.i.pollDevice(d);
    } catch (e) {
      if (mounted) setState(() => err = errText(e));
    } finally {
      if (mounted) {
        setState(() {
          ghBusy = false;
          code = null;
        });
      }
    }
  }

  Widget _linkCard({required IconData icon, required String title, required String hint, required bool done, required bool busy, required VoidCallback onTap, Widget? extra}) {
    return _card(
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
            TextButton(onPressed: Session.i.cancelDevice, child: const Text('إلغاء')),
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
                      for (final l in const [('ar', 'العربية'), ('en', 'English'), ('fr', 'Français')])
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
                    const Text('اربط حسابيك بضغطة «موافق» واحدة، دون نسخ أي مفتاح.', textAlign: TextAlign.center),
                    const SizedBox(height: 22),
                    _linkCard(
                      icon: Icons.psychology,
                      title: 'ربط الذكاء الاصطناعي بضغطة واحدة',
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
      _snack(context, 'اكتب فكرتك بتفصيل أكثر قليلًا.');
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
      default:
        return ('جديد', Colors.grey);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('AppForge', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [IconButton(tooltip: tr('الإعدادات'), icon: const Icon(Icons.settings), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())))],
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
        const SizedBox(height: 22),
        ListenableBuilder(
          listenable: Projects.i,
          builder: (context, _) {
            final items = Projects.i.items;
            if (items.isEmpty) return const SizedBox();
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('مشاريعي', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              for (final p in items)
                _card(
                  context,
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: ListTile(
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => BuildScreen(p))),
                    leading: Icon(p.kind == 'game' ? Icons.sports_esports : Icons.apps, color: kPurple),
                    title: Text(p.name.isEmpty ? 'AppForge' : p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(_status(p).$1, style: TextStyle(color: _status(p).$2)),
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
      _snack(context, 'اكتب التعديل المطلوب.');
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
            _card(
              context,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(spacing: 8, runSpacing: 6, children: [
                  for (var i = 0; i < Job.stages.length; i++)
                    Chip(
                      avatar: Icon(
                        p.status == 'ok' || job.stage > i + 1 ? Icons.check_circle : (busy && job.stage == i + 1 ? Icons.autorenew : Icons.radio_button_unchecked),
                        size: 18,
                        color: p.status == 'ok' || job.stage > i + 1 ? kGreen : (busy && job.stage == i + 1 ? kPurple : Colors.grey),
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
              _card(
                context,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('سجل العمل', style: TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  for (final l in logs) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(l, style: const TextStyle(fontSize: 13))),
                ]),
              ),
            if (job.error != null)
              _card(
                context,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(job.error!, style: const TextStyle(color: kRed)),
                  if (job.failLog != null)
                    TextButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: job.failLog!));
                        _snack(context, 'تم نسخ سجل الخطأ.');
                      },
                      icon: const Icon(Icons.copy, size: 16),
                      label: const Text('نسخ سجل الخطأ'),
                    ),
                ]),
              ),
            if (job.notice != null) _card(context, child: Text(job.notice!)),
            if (!busy && p.apk.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 18), backgroundColor: kGreen, foregroundColor: Colors.white),
                  onPressed: job.install,
                  icon: const Icon(Icons.download_done),
                  label: const Text('تحميل وتثبيت التطبيق (APK)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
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
            if (!busy && p.repo.isNotEmpty) ...[
              Wrap(spacing: 8, children: [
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

  Future<void> _unlink(BuildContext c, Future<void> Function() f) async {
    await f();
    if (c.mounted) Navigator.popUntil(c, (r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الإعدادات')),
      body: ListenableBuilder(
        listenable: Listenable.merge([L10n.i, Session.i, Notifier.i]),
        builder: (context, _) {
          final s = Session.i;
          return ListView(padding: const EdgeInsets.all(16), children: [
            _card(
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
                    ],
                    selected: {L10n.i.lang},
                    onSelectionChanged: (v) => L10n.i.setLang(v.first),
                  ),
                ),
              ]),
            ),
            _card(
              context,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Column(children: [
                SwitchListTile(
                  secondary: const Icon(Icons.dark_mode),
                  title: const Text('الوضع الليلي'),
                  value: L10n.i.theme != 'light',
                  onChanged: (v) => L10n.i.setTheme(v ? 'dark' : 'light'),
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.notifications_active),
                  title: const Text('تفعيل الإشعارات'),
                  subtitle: const Text('تنبيهك عند بدء البناء ونجاحه وعند الأخطاء أو نفاد الرصيد/الحد.', style: TextStyle(fontSize: 12)),
                  value: Notifier.i.enabled,
                  onChanged: (v) => Notifier.i.setEnabled(v),
                ),
                ListTile(
                  leading: const Icon(Icons.notification_add),
                  title: const Text('اختبار إشعار'),
                  onTap: () async {
                    final ok = await Notifier.i.test();
                    if (!ok && context.mounted) _snack(context, 'إشعارات النظام معطّلة. فعّلها لـ AppForge من إعدادات أندرويد.');
                  },
                ),
              ]),
            ),
            _card(
              context,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Column(children: [
                ListTile(
                  leading: Icon(Icons.psychology, color: s.aiLinked ? kGreen : Colors.grey),
                  title: const Text('الذكاء الاصطناعي (OpenRouter مجاني)'),
                  subtitle: Text(s.aiLinked ? 'تم الربط ✓' : 'غير مربوط'),
                  trailing: s.aiLinked ? TextButton(onPressed: () => _unlink(context, s.unlinkAi), child: const Text('فك الربط')) : null,
                ),
                ListTile(
                  leading: Icon(Icons.hub, color: s.ghLinked ? kGreen : Colors.grey),
                  title: const Text('حساب GitHub'),
                  subtitle: Text(s.ghLinked ? 'تم الربط ✓ · @${s.login}' : 'غير مربوط'),
                  trailing: s.ghLinked ? TextButton(onPressed: () => _unlink(context, s.unlinkGithub), child: const Text('فك الربط')) : null,
                ),
              ]),
            ),
            const SizedBox(height: 8),
            const Center(child: Text('AppForge 2.0', style: TextStyle(fontSize: 12))),
          ]);
        },
      ),
    );
  }
}
