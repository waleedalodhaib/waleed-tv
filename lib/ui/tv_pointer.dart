import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'widgets.dart';
import 'ui_scale.dart';

/// A mouse-style pointer for the TV remote.
/// Arrows move it, OK clicks, holding an arrow at the screen edge scrolls,
/// Back works as usual. Turned off inside the video player.
class TvPointer {
  TvPointer._();
  static final TvPointer instance = TvPointer._();
  static const _prefKey = 'tv_pointer_enabled';

  // Off unless you turn it on: the remote's arrows move between items, the
  // way every TV app works.
  final enabled = ValueNotifier<bool>(false);
  final position = ValueNotifier<Offset>(const Offset(200, 200));
  final visible = ValueNotifier<bool>(false);
  int _suspended = 0;

  bool get active => enabled.value && _suspended == 0;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    enabled.value = p.getBool(_prefKey) ?? false;
  }

  Future<void> setEnabled(bool v) async {
    enabled.value = v;
    final p = await SharedPreferences.getInstance();
    await p.setBool(_prefKey, v);
  }

  void suspend() {
    _suspended++;
    visible.value = active;
  }

  void resume() {
    if (_suspended > 0) _suspended--;
    visible.value = active;
  }
}

class TvPointerOverlay extends StatefulWidget {
  final Widget child;
  const TvPointerOverlay({super.key, required this.child});

  @override
  State<TvPointerOverlay> createState() => _TvPointerOverlayState();
}

class _TvPointerOverlayState extends State<TvPointerOverlay> {
  final _p = TvPointer.instance;
  int _pointerId = 9000;
  int _repeat = 0;
  bool _down = false;
  Timer? _hide;
  Timer? _upTimer;
  Timer? _okTimer, _okRelease;
  bool _okHeld = false;
  bool _longDone = false;
  Size _size = Size.zero;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
    _p.enabled.addListener(_sync);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _p.enabled.removeListener(_sync);
    _hide?.cancel();
    _upTimer?.cancel();
    _okTimer?.cancel();
    _okRelease?.cancel();
    super.dispose();
  }

  void _sync() => _p.visible.value = _p.active;

  void _show() {
    _p.visible.value = true;
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 6), () => _p.visible.value = false);
  }

  bool _onKey(KeyEvent e) {
    final k = e.logicalKey;
    // "Menu" key toggles the pointer.
    if (k == LogicalKeyboardKey.contextMenu && e is KeyDownEvent) {
      _p.setEnabled(!_p.enabled.value);
      _sync();
      return true;
    }
    if (!_p.active) return false;

    final isOk = k == LogicalKeyboardKey.select ||
        k == LogicalKeyboardKey.enter ||
        k == LogicalKeyboardKey.numpadEnter ||
        k == LogicalKeyboardKey.gameButtonA;

    // Let text fields keep their own keys while typing.
    final focus = FocusManager.instance.primaryFocus;
    final ctx = focus?.context;
    final typing = ctx != null &&
        (ctx.widget is EditableText || ctx.findAncestorWidgetOfExactType<EditableText>() != null);
    final horizontal = k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight;
    // While typing, left/right move the text cursor; up/down still move the pointer.
    if (typing && horizontal) return false;

    Offset? dir;
    if (k == LogicalKeyboardKey.arrowUp) dir = const Offset(0, -1);
    if (k == LogicalKeyboardKey.arrowDown) dir = const Offset(0, 1);
    if (k == LogicalKeyboardKey.arrowLeft) dir = const Offset(-1, 0);
    if (k == LogicalKeyboardKey.arrowRight) dir = const Offset(1, 0);

    if (dir != null) {
      if (e is KeyUpEvent) {
        _repeat = 0;
        return true;
      }
      _repeat = e is KeyRepeatEvent ? _repeat + 1 : 0;
      _move(dir);
      return true;
    }

    if (isOk) {
      // OK is fully timed here, so the remote's own repeat behaviour can't
      // turn one hold into "tap + hold":
      //  released before 0.6 s  -> a normal press (tap)
      //  still held at 0.6 s    -> press-and-hold (options menu), nothing else
      if (e is KeyDownEvent) {
        _okRelease?.cancel(); // down/up pairs while held = still holding
        if (!_okHeld) {
          _okHeld = true;
          _longDone = false;
          if (typing) focus?.unfocus();
          _okTimer?.cancel();
          _okTimer = Timer(const Duration(milliseconds: 600), () {
            if (_okHeld && !_longDone) {
              _longDone = true;
              _longPressAt(_p.position.value);
            }
          });
        }
      } else if (e is KeyUpEvent && _okHeld) {
        _okRelease?.cancel();
        _okRelease = Timer(const Duration(milliseconds: 280), () {
          _okHeld = false;
          _okTimer?.cancel();
          if (!_longDone) _tapAt(_p.position.value);
        });
      }
      _show();
      return true;
    }
    return false;
  }

  void _tapAt(Offset at) {
    final pos = at * UiScale.value;
    final id = ++_pointerId;
    GestureBinding.instance.handlePointerEvent(
        PointerDownEvent(pointer: id, position: pos, kind: PointerDeviceKind.touch));
    Timer(const Duration(milliseconds: 40), () {
      GestureBinding.instance.handlePointerEvent(
          PointerUpEvent(pointer: id, position: pos, kind: PointerDeviceKind.touch));
    });
  }

  void _longPressAt(Offset at) {
    final pos = at * UiScale.value;
    final id = ++_pointerId;
    GestureBinding.instance.handlePointerEvent(
        PointerDownEvent(pointer: id, position: pos, kind: PointerDeviceKind.touch));
    Timer(kLongPressTimeout + const Duration(milliseconds: 120), () {
      GestureBinding.instance.handlePointerEvent(
          PointerUpEvent(pointer: id, position: pos, kind: PointerDeviceKind.touch));
    });
  }

  void _move(Offset dir) {
    _show();
    final speed = (14.0 + _repeat * 4.0).clamp(14.0, 46.0);
    final size = _size;
    var next = _p.position.value + dir * speed;
    const edge = 24.0;
    // At an edge, scroll whatever is under the pointer instead.
    final atEdge = (dir.dy < 0 && next.dy < edge) ||
        (dir.dy > 0 && next.dy > size.height - edge) ||
        (dir.dx < 0 && next.dx < edge) ||
        (dir.dx > 0 && next.dx > size.width - edge);
    next = Offset(
      next.dx.clamp(edge, (size.width - edge).clamp(edge, double.infinity)),
      next.dy.clamp(edge, (size.height - edge).clamp(edge, double.infinity)),
    );
    _p.position.value = next;
    if (atEdge) {
      GestureBinding.instance.handlePointerEvent(PointerScrollEvent(
        position: next * UiScale.value,
        kind: PointerDeviceKind.mouse,
        scrollDelta: dir * (90.0 + _repeat * 20.0).clamp(90.0, 320.0),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      _size = Size(c.maxWidth, c.maxHeight);
      return Stack(children: [
        widget.child,
        ValueListenableBuilder<bool>(
          valueListenable: _p.visible,
          builder: (_, vis, __) => !(vis && _p.active)
              ? const SizedBox.shrink()
              : ValueListenableBuilder<Offset>(
                  valueListenable: _p.position,
                  builder: (_, pos, __) => Positioned(
                    left: pos.dx - 4,
                    top: pos.dy - 4,
                    child: const IgnorePointer(child: _Cursor()),
                  ),
                ),
        ),
      ]);
    });
  }
}

class _Cursor extends StatelessWidget {
  const _Cursor();
  @override
  Widget build(BuildContext context) => Transform.rotate(
        angle: -0.5,
        child: const Icon(Icons.navigation, size: 34, color: Color(0xFF38BDF8), shadows: [
          Shadow(color: Colors.black, blurRadius: 6),
        ]),
      );
}
