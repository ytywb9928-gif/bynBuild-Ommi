import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core.dart';
import 'extras.dart';
import 'i18n.dart' show L10n;
import 'notify.dart';
import 'screens.dart';

/// يلتقط روابط appforge://… أثناء عمل التطبيق (قبل أي مستمع آخر).
class _Links with WidgetsBindingObserver {
  @override
  Future<bool> didPushRouteInformation(RouteInformation routeInformation) async {
    final u = routeInformation.uri;
    if (u.scheme == 'appforge') {
      unawaited(Session.i.handleLink(u));
      return true;
    }
    return false;
  }
}

final _links = _Links();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  WidgetsBinding.instance.addObserver(_links);
  await Session.i.load();
  await L10n.i.load();
  Profile.i.load();
  await RemoteCfg.i.load();
  try {
    await Notifier.i.init();
  } catch (_) {}
  Projects.i.load();
  unawaited(Session.i.validate());
  final start = PlatformDispatcher.instance.defaultRouteName;
  if (start.startsWith('appforge:')) unawaited(Session.i.handleLink(Uri.parse(start)));
  runApp(const AppForgeApp());
}

ThemeData _theme(Brightness b) {
  final dark = b == Brightness.dark;
  final border = OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: dark ? const Color(0xFF343C70) : const Color(0xFFC9CDE6)));
  return ThemeData(
    useMaterial3: true,
    brightness: b,
    colorScheme: ColorScheme.fromSeed(seedColor: kPurple, brightness: b).copyWith(surface: dark ? kPanel : Colors.white),
    scaffoldBackgroundColor: dark ? kBg : const Color(0xFFF3F4FB),
    appBarTheme: const AppBarTheme(backgroundColor: Colors.transparent, elevation: 0, centerTitle: true),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dark ? const Color(0xFF090E2B) : Colors.white,
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(borderSide: const BorderSide(color: kPurple, width: 1.6)),
      hintStyle: TextStyle(color: dark ? const Color(0xFF7B83AD) : const Color(0xFF8D94B8)),
    ),
  );
}

class AppForgeApp extends StatelessWidget {
  const AppForgeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: L10n.i,
      builder: (context, _) => MaterialApp(
        title: 'AppForge',
        debugShowCheckedModeBanner: false,
        scaffoldMessengerKey: Notifier.msgKey,
        locale: Locale(L10n.i.lang),
        supportedLocales: const [Locale('ar'), Locale('en'), Locale('fr'), Locale('es')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        themeMode: L10n.i.mode,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        home: const PaidGate(child: Root()),
        onGenerateInitialRoutes: (_) => [MaterialPageRoute<void>(builder: (_) => const PaidGate(child: Root()))],
        onUnknownRoute: (_) => MaterialPageRoute<void>(builder: (_) => const PaidGate(child: Root())),
      ),
    );
  }
}
