import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'i18n.dart' show tr;

/// إشعارات داخل التطبيق (SnackBar) + إشعارات نظام أندرويد.
class Notifier extends ChangeNotifier {
  Notifier._();
  static final Notifier i = Notifier._();
  static final GlobalKey<ScaffoldMessengerState> msgKey = GlobalKey<ScaffoldMessengerState>();

  final FlutterLocalNotificationsPlugin _p = FlutterLocalNotificationsPlugin();
  SharedPreferences? _prefs;
  bool enabled = true, _ready = false;
  String _last = '';

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    enabled = _prefs!.getBool('notifEnabled') ?? true;
    try {
      await _p.initialize(const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
      _ready = true;
      if (enabled) await requestPermission();
    } catch (_) {}
  }

  AndroidFlutterLocalNotificationsPlugin? get _a => _p.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  Future<bool> requestPermission() async {
    try {
      return await _a?.requestNotificationsPermission() ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> allowed() async {
    try {
      return await _a?.areNotificationsEnabled() ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> setEnabled(bool v) async {
    enabled = v;
    await _prefs?.setBool('notifEnabled', v);
    if (v) {
      await requestPermission();
    } else {
      try {
        await _p.cancelAll();
      } catch (_) {}
    }
    notifyListeners();
  }

  void _toast(String msg, int kind) {
    final m = msgKey.currentState;
    if (m == null) return;
    final color = kind == 1 ? const Color(0xFF166534) : (kind == 2 ? const Color(0xFF991B1B) : const Color(0xFF1E2559));
    final icon = kind == 1 ? Icons.check_circle : (kind == 2 ? Icons.error_outline : Icons.notifications_active_outlined);
    m.hideCurrentSnackBar();
    m.showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      backgroundColor: color,
      content: Row(children: [
        Icon(icon, color: Colors.white),
        const SizedBox(width: 10),
        Expanded(child: Text(msg)),
      ]),
    ));
  }

  Future<void> _show(int id, String title, String body, {bool progress = false}) async {
    if (!_ready) return;
    try {
      await _p.show(
        id,
        title,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            progress ? 'appforge_progress' : 'appforge_events',
            progress ? tr('قيد التشغيل') : tr('اكتمال وأخطاء'),
            channelDescription: progress ? tr('حالة البناء الجارية') : tr('نجاح البناء والأخطاء'),
            importance: progress ? Importance.low : Importance.high,
            priority: progress ? Priority.low : Priority.high,
            ongoing: progress,
            onlyAlertOnce: true,
            showProgress: progress,
            indeterminate: progress,
            autoCancel: !progress,
          ),
        ),
      );
    } catch (_) {}
  }

  Future<void> _end() async {
    _last = '';
    try {
      await _p.cancel(1);
    } catch (_) {}
  }

  void begin(String name) {
    if (!enabled) return;
    _toast('${tr('قيد التشغيل…')} $name', 0);
    progress(name, 'قيد التشغيل…');
  }

  void progress(String name, String text) {
    if (!enabled || text == _last) return;
    _last = text;
    _show(1, 'AppForge · $name', tr(text), progress: true);
  }

  void done(String name, String text) {
    if (!enabled) return;
    _end();
    final tt = tr(text);
    _toast('✅ $name: $tt', 1);
    _show(2, tr('اكتمل البناء ✅'), '$name — $tt');
  }

  void fail(String name, String text) {
    if (!enabled) return;
    _end();
    final limit = RegExp(r'رصيد|حد |توكن|429|402|credit|limit|token|quota', caseSensitive: false).hasMatch(text);
    final title = tr(limit ? 'توقف بسبب الرصيد أو حد الاستخدام' : 'فشل أو توقف البناء');
    final tt = tr(text);
    _toast('$title: $tt', 2);
    _show(3, title, '$name — $tt');
  }

  void info(String text) {
    final tt = tr(text);
    _toast(tt, 1);
    if (enabled) _show(4, 'AppForge', tt);
  }

  void endProgress() => _end();

  /// يرجع true إذا كانت إشعارات النظام مسموحة.
  Future<bool> test() async {
    _toast(tr('هذا إشعار تجريبي داخل التطبيق 🔔'), 0);
    if (!await allowed()) await requestPermission();
    await _show(9, 'AppForge', tr('إشعار تجريبي: كل شيء يعمل ✅'));
    return allowed();
  }
}
