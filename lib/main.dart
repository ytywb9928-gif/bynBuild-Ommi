import 'dart:async';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'services.dart';

void main() => runApp(const App());

void toast(BuildContext c, String m) =>
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));

Future<void> openUrl(BuildContext c, String u) async {
  var ok = false;
  try {
    ok = await launchUrl(Uri.parse(u), mode: LaunchMode.externalApplication);
  } catch (_) {}
  if (!ok && c.mounted) toast(c, 'تعذّر فتح الرابط');
}

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'AppForge',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          brightness: Brightness.dark,
          colorSchemeSeed: const Color(0xFF4C8DFF),
          scaffoldBackgroundColor: const Color(0xFF080B24),
        ),
        builder: (c, child) => Directionality(textDirection: TextDirection.rtl, child: child!),
        home: const HomePage(),
      );
}

// ───────────── الرئيسية ─────────────
class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  List<Project> items = [];
  Settings? st;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await Settings.load();
    final p = await Repo.all();
    if (!mounted) return;
    setState(() {
      st = s;
      items = p;
      loading = false;
    });
  }

  Future<void> _go(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    _load();
  }

  void _newProject() {
    if (st?.ready != true) {
      toast(context, 'أضف مفاتيح GitHub والذكاء الاصطناعي أولًا');
      _go(const SettingsPage());
      return;
    }
    _go(NewPage(st!));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Row(children: [
          Icon(Icons.auto_awesome, color: Color(0xFF4C8DFF)),
          SizedBox(width: 8),
          Text('AppForge', style: TextStyle(fontWeight: FontWeight.bold)),
        ]),
        actions: [
          IconButton(
            tooltip: 'الإعدادات',
            icon: const Icon(Icons.settings),
            onPressed: () => _go(const SettingsPage()),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _newProject,
        icon: const Icon(Icons.add),
        label: const Text('مشروع جديد'),
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : items.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.rocket_launch, size: 64, color: Colors.white38),
                      SizedBox(height: 16),
                      Text('اكتب فكرة تطبيق أو لعبة، وسأبرمجها وأبنيها لك كملف APK.',
                          textAlign: TextAlign.center, style: TextStyle(fontSize: 16)),
                    ]),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                  itemCount: items.length,
                  itemBuilder: (_, i) {
                    final p = items[i];
                    return Card(
                      child: ListTile(
                        leading: Icon(p.kind == 'game' ? Icons.sports_esports : Icons.phone_android),
                        title: Text(p.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text('${p.owner}/${p.repo} · ${p.date}',
                            textDirection: TextDirection.ltr, maxLines: 1, overflow: TextOverflow.ellipsis),
                        trailing: const Icon(Icons.chevron_left),
                        onTap: () => _go(ProjectPage(p)),
                      ),
                    );
                  },
                ),
    );
  }
}

// ───────────── الإعدادات ─────────────
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final gh = TextEditingController(), key = TextEditingController(), model = TextEditingController();
  String provider = 'gemini';
  bool busy = false;

  @override
  void initState() {
    super.initState();
    Settings.load().then((s) {
      if (!mounted) return;
      setState(() {
        gh.text = s.ghToken;
        key.text = s.aiKey;
        model.text = s.model;
        provider = s.provider;
      });
    });
  }

  @override
  void dispose() {
    gh.dispose();
    key.dispose();
    model.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (gh.text.trim().isEmpty || key.text.trim().isEmpty) {
      toast(context, 'املأ توكن GitHub ومفتاح الذكاء الاصطناعي');
      return;
    }
    setState(() => busy = true);
    try {
      final s = Settings()
        ..ghToken = gh.text.trim()
        ..aiKey = key.text.trim()
        ..provider = provider
        ..model = model.text.trim();
      s.ghUser = await GH(s.ghToken).login();
      await s.save();
      if (!mounted) return;
      toast(context, 'تم الحفظ — مرتبط بحساب ${s.ghUser}');
      Navigator.pop(context);
    } on AppError catch (e) {
      if (mounted) toast(context, e.msg);
    } catch (e) {
      if (mounted) toast(context, 'تعذّر الحفظ: $e');
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الإعدادات')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('GitHub', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        TextField(
          controller: gh,
          obscureText: true,
          decoration: const InputDecoration(labelText: 'Personal Access Token', border: OutlineInputBorder()),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            onPressed: () => openUrl(context, 'https://github.com/settings/tokens/new?scopes=repo,workflow&description=AppForge'),
            child: const Text('إنشاء توكن (صلاحيتا repo و workflow)'),
          ),
        ),
        const SizedBox(height: 16),
        const Text('الذكاء الاصطناعي', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'gemini', label: Text('Gemini')),
            ButtonSegment(value: 'claude', label: Text('Claude')),
          ],
          selected: {provider},
          onSelectionChanged: (v) => setState(() => provider = v.first),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: key,
          obscureText: true,
          decoration: const InputDecoration(labelText: 'API Key', border: OutlineInputBorder()),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            onPressed: () => openUrl(
                context,
                provider == 'claude'
                    ? 'https://console.anthropic.com/settings/keys'
                    : 'https://aistudio.google.com/apikey'),
            child: const Text('الحصول على مفتاح'),
          ),
        ),
        TextField(
          controller: model,
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(
            labelText: 'النموذج (اختياري)',
            hintText: provider == 'claude' ? 'claude-sonnet-5-5' : 'gemini-2.5-flash',
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        const Text('تُحفظ المفاتيح مشفّرة على جهازك فقط وتُرسل مباشرة إلى GitHub ومزوّد الذكاء الاصطناعي.',
            style: TextStyle(color: Colors.white60)),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: busy ? null : _save,
          child: busy
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('تحقق وحفظ'),
        ),
      ]),
    );
  }
}

// ───────────── مشروع جديد ─────────────
class NewPage extends StatefulWidget {
  final Settings st;
  const NewPage(this.st, {super.key});
  @override
  State<NewPage> createState() => _NewPageState();
}

class _NewPageState extends State<NewPage> {
  final idea = TextEditingController();
  String kind = 'app';
  bool priv = true, busy = false;
  String stage = '';
  String? error;

  @override
  void dispose() {
    idea.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    if (idea.text.trim().length < 8) {
      toast(context, 'اكتب وصفًا أوضح للفكرة');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final p = await createProject(widget.st, idea.text.trim(), kind, priv, (s) {
        if (mounted) setState(() => stage = s);
      });
      if (!mounted) return;
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => ProjectPage(p)));
      return;
    } on AppError catch (e) {
      error = e.msg;
    } catch (e) {
      error = 'حدث خطأ غير متوقع: $e';
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('مشروع جديد')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'app', label: Text('تطبيق'), icon: Icon(Icons.phone_android)),
            ButtonSegment(value: 'game', label: Text('لعبة'), icon: Icon(Icons.sports_esports)),
          ],
          selected: {kind},
          onSelectionChanged: busy ? null : (v) => setState(() => kind = v.first),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: idea,
          enabled: !busy,
          minLines: 6,
          maxLines: 12,
          decoration: const InputDecoration(
            labelText: 'اكتب فكرتك بالتفصيل',
            hintText: 'مثال: تطبيق أذكار الصباح والمساء مع عدّاد ووضع ليلي...',
            border: OutlineInputBorder(),
            alignLabelWithHint: true,
          ),
        ),
        SwitchListTile(
          value: priv,
          onChanged: busy ? null : (v) => setState(() => priv = v),
          title: const Text('مستودع خاص'),
          subtitle: const Text('يُنشأ على حسابك في GitHub'),
        ),
        const SizedBox(height: 8),
        if (busy) ...[
          const LinearProgressIndicator(),
          const SizedBox(height: 8),
          Text(stage),
        ] else
          FilledButton.icon(onPressed: _run, icon: const Icon(Icons.auto_awesome), label: const Text('إنشاء وبناء')),
        if (error != null) ...[
          const SizedBox(height: 12),
          Text(error!, style: const TextStyle(color: Colors.redAccent)),
        ],
      ]),
    );
  }
}

// ───────────── صفحة المشروع ─────────────
class ProjectPage extends StatefulWidget {
  final Project p;
  const ProjectPage(this.p, {super.key});
  @override
  State<ProjectPage> createState() => _ProjectPageState();
}

class _ProjectPageState extends State<ProjectPage> {
  late final Project p = widget.p;
  Settings? st;
  Map<String, dynamic>? run;
  String? err;
  bool busy = false;
  String busyMsg = '';
  int afterId = 0;
  Timer? timer;
  final req = TextEditingController();

  @override
  void initState() {
    super.initState();
    _poll();
    timer = Timer.periodic(const Duration(seconds: 8), (_) => _poll());
  }

  @override
  void dispose() {
    timer?.cancel();
    req.dispose();
    super.dispose();
  }

  bool get _done => run != null && run!['status'] == 'completed';

  Future<void> _poll() async {
    if (_done) return;
    try {
      st ??= await Settings.load();
      if (st!.ghToken.isEmpty) return;
      final r = await GH(st!.ghToken).latestRun(p.owner, p.repo, p.sha, afterId: afterId);
      if (mounted) {
        setState(() {
          run = r;
          err = null;
        });
      }
    } on AppError catch (e) {
      if (mounted) setState(() => err = e.msg);
    }
  }

  Future<void> _work(String msg, Future<void> Function() job) async {
    setState(() {
      busy = true;
      busyMsg = msg;
      err = null;
    });
    try {
      st = await Settings.load();
      if (!st!.ready) throw AppError('أضف مفاتيح GitHub والذكاء الاصطناعي من الإعدادات.');
      await job();
    } on AppError catch (e) {
      err = e.msg;
    } catch (e) {
      err = 'حدث خطأ غير متوقع: $e';
    }
    if (!mounted) return;
    setState(() => busy = false);
    _poll();
  }

  Future<void> _edit() async {
    final t = req.text.trim();
    if (t.length < 4) {
      toast(context, 'اكتب التعديل المطلوب');
      return;
    }
    await _work('جارٍ تنفيذ التعديل ورفعه…', () async {
      await applyChange(st!, p, t);
      run = null;
      afterId = 0;
      req.clear();
    });
  }

  Future<void> _fix() => _work('جارٍ قراءة سجل الخطأ وإصلاحه…', () async {
        final log = await GH(st!.ghToken).failedLog(p.owner, p.repo, run!['id'] as int);
        await applyChange(st!, p, 'The GitHub Actions build failed. Fix the code so it compiles and builds.\nBuild log tail:\n$log');
        run = null;
        afterId = 0;
      });

  Future<void> _rerun() => _work('جارٍ إعادة تشغيل البناء…', () async {
        final id = (run?['id'] as int?) ?? 0;
        await GH(st!.ghToken).dispatch(p.owner, p.repo);
        afterId = id;
        run = null;
      });

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('حذف المشروع؟'),
        content: const Text('سيُحذف من هذا الجهاز فقط، ويبقى المستودع على GitHub.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('حذف')),
        ],
      ),
    );
    if (ok != true) return;
    await Repo.remove(p.id);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final ok = _done && run!['conclusion'] == 'success';
    final failed = _done && !ok;
    String label;
    IconData icon;
    Color color;
    if (run == null) {
      label = 'في الانتظار…';
      icon = Icons.hourglass_top;
      color = Colors.orange;
    } else if (!_done) {
      label = 'جارٍ البناء…';
      icon = Icons.autorenew;
      color = Colors.lightBlue;
    } else if (ok) {
      label = 'اكتمل البناء بنجاح';
      icon = Icons.check_circle;
      color = Colors.green;
    } else {
      label = 'فشل البناء';
      icon = Icons.error;
      color = Colors.redAccent;
    }
    final repoUrl = 'https://github.com/${p.owner}/${p.repo}';

    return Scaffold(
      appBar: AppBar(
        title: Text(p.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(tooltip: 'فتح المستودع', icon: const Icon(Icons.open_in_new), onPressed: () => openUrl(context, repoUrl)),
          IconButton(tooltip: 'حذف', icon: const Icon(Icons.delete_outline), onPressed: _delete),
        ],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(icon, color: color),
                const SizedBox(width: 8),
                Text(label, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ]),
              if (!_done) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
              const SizedBox(height: 8),
              Text('${p.owner}/${p.repo}', textDirection: TextDirection.ltr, style: const TextStyle(color: Colors.white60)),
              if (ok)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('افتح صفحة التشغيل ونزّل الملف app-release-apk من قسم Artifacts (يلزم تسجيل الدخول إلى GitHub)، ثم فك الضغط وثبّت الـ APK.'),
                ),
              if (err != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(err!, style: const TextStyle(color: Colors.redAccent)),
                ),
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: [
                if (ok)
                  FilledButton.icon(
                    onPressed: () => openUrl(context, run!['html_url'] as String),
                    icon: const Icon(Icons.download),
                    label: const Text('تحميل APK'),
                  ),
                if (failed)
                  FilledButton.icon(
                    onPressed: busy ? null : _fix,
                    icon: const Icon(Icons.build),
                    label: const Text('إصلاح تلقائي'),
                  ),
                if (failed)
                  OutlinedButton(
                    onPressed: () => openUrl(context, run!['html_url'] as String),
                    child: const Text('عرض السجل'),
                  ),
                if (_done)
                  OutlinedButton.icon(
                    onPressed: busy ? null : _rerun,
                    icon: const Icon(Icons.refresh),
                    label: const Text('إعادة البناء'),
                  ),
              ]),
            ]),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('طلب تعديل', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              TextField(
                controller: req,
                enabled: !busy,
                minLines: 2,
                maxLines: 6,
                decoration: const InputDecoration(
                  hintText: 'مثال: أضف وضعًا ليليًا وغيّر اللون الأساسي للأخضر',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              if (busy) ...[
                const LinearProgressIndicator(),
                const SizedBox(height: 6),
                Text(busyMsg),
              ] else
                FilledButton.icon(onPressed: _edit, icon: const Icon(Icons.auto_fix_high), label: const Text('تنفيذ التعديل')),
            ]),
          ),
        ),
        const SizedBox(height: 12),
        Text('الملفات (${p.files.length})', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        for (final e in p.files.entries)
          ExpansionTile(
            title: Text(e.key, textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 14)),
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.all(12),
                  child: SelectableText(
                    e.value,
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  ),
                ),
              ),
            ],
          ),
      ]),
    );
  }
}
