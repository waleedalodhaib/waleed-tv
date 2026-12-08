import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/models.dart';
import '../api/stremio.dart';
import 'widgets.dart';

/// Shows a slow slideshow of film art when the app is left alone.
/// Players call [Screensaver.hold]/[Screensaver.release] so it never
/// covers something you are watching.
class Screensaver {
  static final holds = ValueNotifier<int>(0); // players currently open
  static void hold() => holds.value++;
  static void release() => holds.value = math.max(0, holds.value - 1);
  static bool get held => holds.value > 0;
  static bool showing = false;
}

class IdleWatcher extends StatefulWidget {
  final GlobalKey<NavigatorState> navigator;
  final Widget child;
  final Duration after;
  const IdleWatcher({
    super.key,
    required this.navigator,
    required this.child,
    this.after = const Duration(minutes: 4),
  });

  @override
  State<IdleWatcher> createState() => _IdleWatcherState();
}

class _IdleWatcherState extends State<IdleWatcher> {
  Timer? _t;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
    _reset();
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _t?.cancel();
    super.dispose();
  }

  bool _onKey(KeyEvent e) {
    _reset();
    return false; // never swallow keys
  }

  void _reset() {
    _t?.cancel();
    _t = Timer(widget.after, _fire);
  }

  void _fire() {
    if (Screensaver.held || Screensaver.showing) {
      _reset();
      return;
    }
    final nav = widget.navigator.currentState;
    if (nav == null) return;
    Screensaver.showing = true;
    nav
        .push(PageRouteBuilder(
          opaque: true,
          transitionDuration: const Duration(milliseconds: 900),
          pageBuilder: (_, __, ___) => const _ScreensaverPage(),
          transitionsBuilder: (_, a, __, c) => FadeTransition(opacity: a, child: c),
        ))
        .then((_) {
      Screensaver.showing = false;
      _reset();
    });
  }

  @override
  Widget build(BuildContext context) => Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => _reset(),
        onPointerSignal: (_) => _reset(),
        child: widget.child,
      );
}

class _ScreensaverPage extends StatefulWidget {
  const _ScreensaverPage();
  @override
  State<_ScreensaverPage> createState() => _ScreensaverPageState();
}

class _ScreensaverPageState extends State<_ScreensaverPage> {
  List<MetaItem> _items = const [];
  int _i = 0;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    () async {
      final rows = await Stremio.instance.homeCatalogs();
      final all = <MetaItem>[];
      for (final r in rows.take(3)) {
        all.addAll((await Stremio.instance.catalog(r.$1, r.$2)).where((m) => m.background != null));
      }
      all.shuffle();
      if (mounted) setState(() => _items = all.take(30).toList());
    }();
    _t = Timer.periodic(const Duration(seconds: 12), (_) {
      if (mounted && _items.isNotEmpty) setState(() => _i = (_i + 1) % _items.length);
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  void _close() => Navigator.of(context).maybePop();

  @override
  Widget build(BuildContext context) {
    final m = _items.isEmpty ? null : _items[_i];
    final now = TimeOfDay.now();
    return Focus(
      autofocus: true,
      onKeyEvent: (_, e) {
        if (e is KeyDownEvent) _close();
        return KeyEventResult.handled;
      },
      child: GestureDetector(
        onTap: _close,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(fit: StackFit.expand, children: [
            AnimatedSwitcher(
              duration: const Duration(seconds: 2),
              child: m == null
                  ? const SizedBox.expand()
                  : TweenAnimationBuilder<double>(
                      key: ValueKey(m.id),
                      tween: Tween(begin: 1.0, end: 1.12),
                      duration: const Duration(seconds: 13),
                      builder: (_, v, child) => Transform.scale(scale: v, child: child),
                      child: SizedBox.expand(child: NetImage(m.background, cacheWidth: 1280)),
                    ),
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [Color(0xDD000000), Colors.transparent],
                  stops: [0, 0.5],
                ),
              ),
            ),
            if (m != null)
              Positioned(
                right: 48,
                bottom: 44,
                left: 48,
                child: AnimatedSwitcher(
                  duration: const Duration(seconds: 1),
                  child: Column(
                    key: ValueKey(m.id),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(m.name,
                          style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900, height: 1.1)),
                      if (m.releaseInfo != null)
                        Text(m.releaseInfo!, style: const TextStyle(color: Colors.white60, fontSize: 16)),
                    ],
                  ),
                ),
              ),
            Positioned(
              top: 30,
              left: 44,
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  '${now.hourOfPeriod == 0 ? 12 : now.hourOfPeriod}:${now.minute.toString().padLeft(2, '0')}',
                  style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w300, color: Colors.white70),
                ),
              ),
            ),
            const Positioned(
              top: 34,
              right: 44,
              child: Row(children: [
                Text('Waleed', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
                Text(' TV', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: kAccent)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
