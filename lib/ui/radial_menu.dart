import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'widgets.dart';

class RadialAction {
  final IconData icon;
  final String label;
  final Future<void> Function() onTap;
  const RadialAction(this.icon, this.label, this.onTap);
}

/// A round options menu: the title's poster in the middle and the actions on a
/// ring around it. Remote: ←/→ (or ↑/↓) move around the ring, OK chooses,
/// Back closes. Touch/pointer: tap an action.
Future<void> showRadialMenu(
  BuildContext context, {
  required String title,
  String? image,
  required List<RadialAction> actions,
}) async {
  final chosen = await showGeneralDialog<RadialAction>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'menu',
    barrierColor: Colors.black.withValues(alpha: 0.78),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (ctx, _, __) => _RadialMenu(title: title, image: image, actions: actions),
    transitionBuilder: (ctx, a, _, child) => FadeTransition(
      opacity: a,
      child: ScaleTransition(
        scale: Tween(begin: 0.85, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOutBack)),
        child: child,
      ),
    ),
  );
  if (chosen != null) await chosen.onTap();
}

class _RadialMenu extends StatefulWidget {
  final String title;
  final String? image;
  final List<RadialAction> actions;
  const _RadialMenu({required this.title, required this.image, required this.actions});

  @override
  State<_RadialMenu> createState() => _RadialMenuState();
}

class _RadialMenuState extends State<_RadialMenu> {
  int _sel = 0;
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final n = widget.actions.length;
    if (k == LogicalKeyboardKey.arrowRight || k == LogicalKeyboardKey.arrowDown) {
      setState(() => _sel = (_sel + 1) % n);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowUp) {
      setState(() => _sel = (_sel - 1 + n) % n);
      return KeyEventResult.handled;
    }
    if (OkGuard.isOk(k) && e is KeyDownEvent) {
      Navigator.of(context).pop(widget.actions[_sel]);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final ring = math.min(size.width, size.height) * 0.36; // ring radius
    const btn = 92.0;
    final n = widget.actions.length;

    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Center(
        child: SizedBox(
          width: ring * 2 + btn + 140,
          height: ring * 2 + btn + 60,
          child: Stack(alignment: Alignment.center, children: [
            // Soft ring
            Container(
              width: ring * 2,
              height: ring * 2,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white.withValues(alpha: 0.10), width: 2),
                gradient: RadialGradient(colors: [
                  kAccent.withValues(alpha: 0.10),
                  Colors.transparent,
                ]),
              ),
            ),
            // Center: poster + title + current action
            Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: ring * 0.62,
                height: ring * 0.62 * 1.45,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.white24),
                ),
                clipBehavior: Clip.antiAlias,
                child: NetImage(widget.image, cacheWidth: 360),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: ring * 1.1,
                child: Text(widget.title,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              ),
              const SizedBox(height: 6),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 150),
                child: Text(widget.actions[_sel].label,
                    key: ValueKey(_sel),
                    style: const TextStyle(color: kAccent, fontSize: 15, fontWeight: FontWeight.w700)),
              ),
            ]),
            // Actions on the ring
            for (var i = 0; i < n; i++)
              Builder(builder: (_) {
                final angle = -math.pi / 2 + 2 * math.pi * i / n;
                final selected = i == _sel;
                return Transform.translate(
                  offset: Offset(math.cos(angle) * ring, math.sin(angle) * ring),
                  child: GestureDetector(
                    onTap: () => Navigator.of(context).pop(widget.actions[i]),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 140),
                        width: selected ? btn + 10 : btn,
                        height: selected ? btn + 10 : btn,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: selected ? kAccent : const Color(0xFF1B2333),
                          border: Border.all(
                              color: selected ? Colors.white : Colors.white24, width: selected ? 3 : 1),
                        ),
                        child: Icon(widget.actions[i].icon,
                            size: selected ? 40 : 34,
                            color: selected ? const Color(0xFF04121F) : Colors.white),
                      ),
                    ]),
                  ),
                );
              }),
          ]),
        ),
      ),
    );
  }
}
