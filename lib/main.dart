import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:media_kit/media_kit.dart';

import 'data/smart_store.dart';
import 'data/crash_log.dart';
import 'data/profiles.dart';
import 'data/sync_service.dart';
import 'data/pairing.dart';
import 'api/stremio.dart';
import 'api/trakt.dart';
import 'ui/home_page.dart';
import 'ui/app_shell.dart';
import 'ui/sections.dart';
import 'ui/screensaver.dart';
import 'ui/tv_pointer.dart';
import 'ui/widgets.dart';
import 'ui/ui_scale.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Never leave a blank screen: show what went wrong and report it.
  FlutterError.onError = (d) {
    FlutterError.presentError(d);
    CrashLog.add('${d.exceptionAsString()}\n${d.stack}');
  };
  PlatformDispatcher.instance.onError = (e, st) {
    CrashLog.add('$e\n$st');
    return true;
  };
  ErrorWidget.builder = (d) => Material(
        color: const Color(0xFF080B12),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('صار خطأ في هذا الجزء (انرسل تلقائيًا للإصلاح):\n${d.exceptionAsString()}',
                textDirection: TextDirection.rtl,
                style: const TextStyle(color: Colors.white70, fontSize: 14)),
          ),
        ),
      );
  Future<void> safe(Future<void> Function() f, String what) async {
    try {
      await f().timeout(const Duration(seconds: 8));
    } catch (e, st) {
      CrashLog.add('startup $what: $e\n$st');
    }
  }

  try {
    MediaKit.ensureInitialized();
  } catch (e, st) {
    CrashLog.add('MediaKit: $e\n$st');
  }
  await safe(TvPointer.instance.load, 'pointer');
  if (Platform.isAndroid) SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  await safe(SmartStore.instance.load, 'smart');
  await safe(Profiles.instance.load, 'profiles');
  try {
    SyncService.instance.start();
    Pairing.instance.start();
    // Add-ons added on the other device show up here right away.
    SyncService.instance.changed.addListener(Stremio.instance.resetAddons);
    Trakt.instance.loadUser();
  } catch (e, st) {
    CrashLog.add('startup services: $e\n$st');
  }
  HardwareKeyboard.instance.addHandler(OkGuard.handle);
  runApp(const WaleedTvApp());
}

final _nav = GlobalKey<NavigatorState>();
final _canPop = _CanPopObserver();

/// Tracks whether there is a page to go back to.
class _CanPopObserver extends NavigatorObserver {
  final can = ValueNotifier<bool>(false);
  final _pages = <Route>[];
  void _update() => WidgetsBinding.instance.addPostFrameCallback((_) {
        // Only real pages count; a menu, sheet or dialog on top hides the arrow.
        can.value = _pages.length > 1 && _pages.last is PageRoute;
      });
  @override
  void didPush(Route route, Route? previousRoute) {
    _pages.add(route);
    _update();
  }

  @override
  void didPop(Route route, Route? previousRoute) {
    _pages.remove(route);
    _update();
  }

  @override
  void didRemove(Route route, Route? previousRoute) {
    _pages.remove(route);
    _update();
  }

  @override
  void didReplace({Route? newRoute, Route? oldRoute}) {
    final i = oldRoute == null ? -1 : _pages.indexOf(oldRoute);
    if (i >= 0 && newRoute != null) {
      _pages[i] = newRoute;
    } else if (newRoute != null) {
      _pages.add(newRoute);
    }
    _update();
  }
}

/// iPhone/iPad: a small back arrow on every page, so you never get stuck.
class _FloatingBack extends StatelessWidget {
  const _FloatingBack();
  @override
  Widget build(BuildContext context) {
    final vp = MediaQuery.viewPaddingOf(context);
    return ValueListenableBuilder<int>(
      valueListenable: Screensaver.holds,
      builder: (_, holds, __) => ValueListenableBuilder<bool>(
      valueListenable: _canPop.can,
      builder: (_, can, __) => !can || holds > 0
          ? const SizedBox.shrink()
          : Positioned(
              top: vp.top + 10,
              right: vp.right + 14,
              child: GestureDetector(
                onTap: () => _nav.currentState?.maybePop(),
                child: const BackArrowBody(),
              ),
            ),
      ),
    );
  }
}

/// Swipe in from the left or right edge of the screen to go back
/// (instead of pressing ✕ or the back arrow).
class _EdgeSwipeBack extends StatefulWidget {
  final GlobalKey<NavigatorState> navigator;
  final Widget child;
  const _EdgeSwipeBack({required this.navigator, required this.child});
  @override
  State<_EdgeSwipeBack> createState() => _EdgeSwipeBackState();
}

class _EdgeSwipeBackState extends State<_EdgeSwipeBack> {
  Offset? _start;
  int? _pointer;

  @override
  Widget build(BuildContext context) {
    // iOS uses the native interactive swipe (page follows the finger).
    if (Platform.isIOS) return widget.child;
    final w = MediaQuery.sizeOf(context).width;
    final vp = MediaQuery.viewPaddingOf(context);
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) {
        if (e.kind != PointerDeviceKind.touch || _pointer != null) return;
        final x = e.position.dx;
        if (x < 32 + vp.left || x > w - 32 - vp.right) {
          _start = e.position;
          _pointer = e.pointer;
        }
      },
      onPointerUp: (e) {
        if (e.pointer != _pointer || _start == null) return;
        final d = e.position - _start!;
        final fromLeft = _start!.dx < w / 2;
        _start = null;
        _pointer = null;
        if (d.dy.abs() > 80) return;
        if ((fromLeft && d.dx > 70) || (!fromLeft && d.dx < -70)) {
          widget.navigator.currentState?.maybePop();
        }
      },
      onPointerCancel: (e) {
        if (e.pointer == _pointer) {
          _start = null;
          _pointer = null;
        }
      },
      child: widget.child,
    );
  }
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
        // iPhone/iPad: the native iOS slide, so swiping back drags the page
        // with your finger and shows the previous one underneath.
        pageTransitionsTheme: PageTransitionsTheme(builders: {
          TargetPlatform.android: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        }),
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF080B12),
        appBarTheme: const AppBarTheme(backgroundColor: Color(0xFF080B12), elevation: 0, centerTitle: false),
        fontFamily: 'App',
        // Small dark toast (not the wide light bar).
        snackBarTheme: SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          backgroundColor: const Color(0xF21A1F2B),
          contentTextStyle: const TextStyle(color: Colors.white, fontSize: 14, fontFamily: 'App', height: 1.4),
          actionTextColor: accent,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          elevation: 0,
          width: Platform.isAndroid ? 460 : null,
        ),
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        hoverColor: Colors.transparent,
        colorScheme: ColorScheme.fromSeed(
          seedColor: accent,
          brightness: Brightness.dark,
          primary: accent,
          surface: const Color(0xFF121826),
        ),
        focusColor: Colors.transparent,
      ),
      // iPhone/iPad: keep everything clear of the Dynamic Island, notch,
      // rounded corners and the home bar (TV boxes have no such insets).
      navigatorKey: _nav,
      navigatorObservers: [_canPop],
      builder: (context, child) {
        final app = _EdgeSwipeBack(
          navigator: _nav,
          child: Stack(children: [
            IdleWatcher(navigator: _nav, child: TvPointerOverlay(child: child ?? const SizedBox())),
            if (Platform.isIOS) const _FloatingBack(),
          ]),
        );
        // TV: draw on a 1280-wide canvas so everything has the compact,
        // sharp proportions of the big streaming apps (see UiScale).
        final mq = MediaQuery.of(context);
        final sz = mq.size;
        final tv = Platform.isAndroid && sz.width > sz.height && sz.height >= 480 && sz.width < 1280;
        final s = tv ? sz.width / 1280 : 1.0;
        UiScale.value = s;
        if (s == 1) return app;
        final virtual = Size(sz.width / s, sz.height / s);
        return ClipRect(
          child: OverflowBox(
            alignment: Alignment.topLeft,
            minWidth: virtual.width,
            maxWidth: virtual.width,
            minHeight: virtual.height,
            maxHeight: virtual.height,
            child: Transform.scale(
              scale: s,
              alignment: Alignment.topLeft,
              child: MediaQuery(
                data: mq.copyWith(
                  size: virtual,
                  devicePixelRatio: mq.devicePixelRatio * s,
                  padding: mq.padding / s,
                  viewPadding: mq.viewPadding / s,
                  viewInsets: mq.viewInsets / s,
                ),
                child: app,
              ),
            ),
          ),
        );
      },
      home: Platform.isIOS ? const AppShell() : const SectionHost(),
    );
  }
}
