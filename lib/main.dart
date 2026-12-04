import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core.dart';
import 'notify.dart';
import 'screens.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Session.i.load();
  try {
    await Notifier.i.init();
  } catch (_) {}
  Projects.i.load();
  unawaited(Session.i.validate());
  runApp(const AppForgeApp());
}

class AppForgeApp extends StatelessWidget {
  const AppForgeApp({super.key});

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFF343C70)));
    return MaterialApp(
      title: 'AppForge',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: Notifier.msgKey,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: kPurple, brightness: Brightness.dark).copyWith(surface: kPanel),
        scaffoldBackgroundColor: kBg,
        appBarTheme: const AppBarTheme(backgroundColor: Colors.transparent, elevation: 0, centerTitle: true, foregroundColor: Colors.white),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFF090E2B),
          border: border,
          enabledBorder: border,
          focusedBorder: border.copyWith(borderSide: const BorderSide(color: kPurple, width: 1.6)),
          hintStyle: const TextStyle(color: Color(0xFF7B83AD)),
        ),
      ),
      home: ListenableBuilder(
        listenable: Session.i,
        builder: (context, _) => Session.i.ready ? const HomeScreen() : const SetupScreen(),
      ),
    );
  }
}
