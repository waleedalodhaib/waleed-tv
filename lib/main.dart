import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:media_kit/media_kit.dart';

import 'data/smart_store.dart';
import 'data/profiles.dart';
import 'data/sync_service.dart';
import 'api/trakt.dart';
import 'ui/home_page.dart';
import 'ui/tv_pointer.dart';
import 'ui/widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  await TvPointer.instance.load();
  await SmartStore.instance.load();
  await Profiles.instance.load();
  SyncService.instance.start();
  Trakt.instance.loadUser();
  HardwareKeyboard.instance.addHandler(OkGuard.handle);
  runApp(const WaleedTvApp());
}

class WaleedTvApp extends StatelessWidget {
  const WaleedTvApp({super.key});

  static const accent = Color(0xFF38BDF8);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Waleed TV',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      // TV remotes send "select" / "dpad center"; treat them like Enter.
      shortcuts: {
        ...WidgetsApp.defaultShortcuts,
        const SingleActivator(LogicalKeyboardKey.select): const ActivateIntent(),
        const SingleActivator(LogicalKeyboardKey.enter): const ActivateIntent(),
        const SingleActivator(LogicalKeyboardKey.gameButtonA): const ActivateIntent(),
      },
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF080B12),
        appBarTheme: const AppBarTheme(backgroundColor: Color(0xFF080B12), elevation: 0, centerTitle: false),
        snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
        colorScheme: ColorScheme.fromSeed(
          seedColor: accent,
          brightness: Brightness.dark,
          primary: accent,
          surface: const Color(0xFF121826),
        ),
        focusColor: accent.withValues(alpha: 0.25),
      ),
      // iPhone/iPad: keep everything clear of the Dynamic Island, notch,
      // rounded corners and the home bar (TV boxes have no such insets).
      builder: (context, child) {
        final app = TvPointerOverlay(child: child ?? const SizedBox());
        if (!Platform.isIOS) return app;
        return ColoredBox(color: Colors.black, child: SafeArea(child: app));
      },
      home: const HomePage(),
    );
  }
}
