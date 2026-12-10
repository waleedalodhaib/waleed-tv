import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../api/anilist.dart';
import 'package:flutter/services.dart';

import '../api/ratings.dart';
import 'tv_pointer.dart';
import 'ui_scale.dart';
import 'sections.dart';
import 'side_menu.dart' show showSideMenu;

const kAccent = Color(0xFF38BDF8); // sky blue
const kBg = Color(0xFF080B12);
const kSurface = Color(0xFF121826);

/// Shared "ambient" backdrop: the art of whatever is focused, blurred and
/// faded behind the whole screen (like Apple TV / Google TV).
final ambientBackdrop = ValueNotifier<String?>(null);

class AmbientBackground extends StatelessWidget {
  final Widget child;
  final bool safe; // keep content clear of the Dynamic Island / corners
  const AmbientBackground({super.key, required this.child, this.safe = true});

  @override
  Widget build(BuildContext context) {
    // Kept deliberately light for TV boxes: one gradient + the focused title's
    // art at low opacity (no blur, which is expensive).
    return Stack(fit: StackFit.expand, children: [
      const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: [Color(0xFF0E1A2B), kBg],
          ),
        ),
      ),
      const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x33080B12), Color(0xE6080B12)],
          ),
        ),
      ),
      safe ? SafeArea(child: child) : child,
    ]);
  }
}

/// Horizontal content inset: 40 plus whatever the screen edge needs.
EdgeInsets rowPadding(BuildContext context, double vertical) {
  final vp = MediaQuery.viewPaddingOf(context);
  final m = sideMargin(context);
  return EdgeInsets.fromLTRB(m + vp.left, vertical, m + vp.right, vertical);
}

/// Page side margin: wide on TV, slim on phones so content uses the width.
double sideMargin(BuildContext context) => MediaQuery.sizeOf(context).width < 700 ? 16 : 40;

/// After a press-and-hold opens a menu, the remote keeps sending OK while the
/// button is still held. Without this, that OK would instantly press the first
/// item of the menu (e.g. "play"). The guard swallows OK until it is released.
class OkGuard {
  static bool _active = false;
  static Timer? _timer;
  static bool get active => _active;

  static bool isOk(LogicalKeyboardKey k) =>
      k == LogicalKeyboardKey.select ||
      k == LogicalKeyboardKey.enter ||
      k == LogicalKeyboardKey.numpadEnter ||
      k == LogicalKeyboardKey.gameButtonA;

  static void arm() {
    _active = true;
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 3), () => _active = false);
  }

  /// HardwareKeyboard handler: true = swallowed.
  static bool handle(KeyEvent e) {
    if (!_active || !isOk(e.logicalKey)) return false;
    _timer?.cancel();
    if (e is KeyUpEvent) {
      // Down/up pairs while holding: stay armed a moment after each release.
      _timer = Timer(const Duration(milliseconds: 400), () => _active = false);
    } else {
      _timer = Timer(const Duration(seconds: 2), () => _active = false);
    }
    return true;
  }
}

/// A focusable, clickable tile. Focused: slightly bigger with an accent ring.
/// Press = open; press-and-hold (remote OK or touch) = options menu.
class TvFocusable extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  final bool autofocus;
  final BorderRadius radius;
  final double focusScale;
  final ValueChanged<bool>? onFocus;
  final VoidCallback? onLongPress;
  final FocusNode? focusNode;
  final KeyEventResult Function(KeyEvent e)? onKey;

  /// Draw the white outline when focused. Buttons turn white instead
  /// (see [FocusedScope]) and pass false.
  final bool ring;

  /// For buttons in a page's header: focusing one brings the page back to
  /// its top (so the header is whole) instead of centring the button.
  final bool scrollTop;

  const TvFocusable({
    super.key,
    required this.child,
    required this.onTap,
    this.onLongPress,
    this.autofocus = false,
    this.radius = const BorderRadius.all(Radius.circular(12)),
    this.focusScale = 1.09,
    this.onFocus,
    this.focusNode,
    this.onKey,
    this.ring = true,
    this.scrollTop = false,
  });

  @override
  State<TvFocusable> createState() => _TvFocusableState();
}

class _TvFocusableState extends State<TvFocusable> {
  bool _focused = false;
  bool _hovered = false; // remote pointer is over this tile

  @override
  void initState() {
    super.initState();
    TvPointer.instance.position.addListener(_checkHover);
  }

  void _checkHover() {
    if (!TvPointer.instance.active) {
      if (_hovered) setState(() => _hovered = false);
      return;
    }
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return;
    final rect = Rect.fromPoints(
        box.localToGlobal(Offset.zero), box.localToGlobal(box.size.bottomRight(Offset.zero)));
    final inside = rect.contains(TvPointer.instance.position.value * UiScale.value);
    if (inside != _hovered) setState(() => _hovered = inside);
  }
  bool _holding = false;
  bool _longFired = false;
  Timer? _holdTimer, _releaseTimer;

  static bool _isOk(LogicalKeyboardKey k) =>
      k == LogicalKeyboardKey.select ||
      k == LogicalKeyboardKey.enter ||
      k == LogicalKeyboardKey.numpadEnter ||
      k == LogicalKeyboardKey.gameButtonA;

  @override
  void dispose() {
    TvPointer.instance.position.removeListener(_checkHover);
    _holdTimer?.cancel();
    _releaseTimer?.cancel();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    final custom = widget.onKey?.call(e);
    if (custom == KeyEventResult.handled) return custom!;
    if (widget.onLongPress == null || !_isOk(e.logicalKey)) return KeyEventResult.ignored;
    if (e is KeyDownEvent) {
      // Some remotes send down/up pairs while held: a new "down" right after
      // an "up" means the button is still held.
      _releaseTimer?.cancel();
      if (!_holding) {
        _holding = true;
        _longFired = false;
        _holdTimer?.cancel();
        _holdTimer = Timer(const Duration(milliseconds: 550), () {
          if (_holding && !_longFired) {
            _longFired = true;
            _holding = false;
            OkGuard.arm(); // the rest of this hold must not press the menu
            HapticFeedback.mediumImpact();
            widget.onLongPress!();
          }
        });
      }
    } else if (e is KeyUpEvent) {
      _releaseTimer?.cancel();
      _releaseTimer = Timer(const Duration(milliseconds: 280), () {
        _holding = false;
        _holdTimer?.cancel();
        if (!_longFired) widget.onTap();
      });
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    // Focused (or under the pointer): grows a little + soft light layer.
    final on = _focused || _hovered;
    return RepaintBoundary(
      child: AnimatedScale(
        scale: on ? widget.focusScale : 1,
        duration: const Duration(milliseconds: 110),
        child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: widget.radius,
          border: Border.all(
              color: on && widget.ring ? Colors.white : Colors.transparent,
              width: 2,
              strokeAlign: BorderSide.strokeAlignOutside),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _onKey,
            child: InkWell(
              focusNode: widget.focusNode,
              autofocus: widget.autofocus,
              borderRadius: widget.radius,
              onTap: widget.onTap,
              onLongPress: widget.onLongPress == null
                  ? null
                  : () {
                      OkGuard.arm();
                      widget.onLongPress!();
                    },
              onFocusChange: (f) {
                setState(() => _focused = f);
                widget.onFocus?.call(f);
                if (f && widget.scrollTop) {
                  final pos = Scrollable.maybeOf(context)?.position;
                  if (pos != null && pos.pixels > 0) {
                    pos.animateTo(0, duration: const Duration(milliseconds: 180), curve: Curves.easeOut);
                  }
                } else if (f) {
                  Scrollable.ensureVisible(context,
                      alignment: 0.5, duration: const Duration(milliseconds: 180), curve: Curves.easeOut);
                }
              },
              child: ClipRRect(
                borderRadius: widget.radius,
                child: FocusedScope(on: on, child: widget.child),
              ),
            ),
          ),
        ),
      ),
      ),
    );
  }
}

class NetImage extends StatelessWidget {
  final String? url;
  final BoxFit fit;
  final Alignment alignment;

  /// Decode at this width (pixels) to save memory and CPU on TV boxes.
  final int? cacheWidth;
  const NetImage(this.url,
      {super.key, this.fit = BoxFit.cover, this.alignment = Alignment.center, this.cacheWidth});

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      color: const Color(0xFF151C2A),
    );
    if (url == null || url!.isEmpty) return placeholder;
    return CachedNetworkImage(
      imageUrl: url!,
      fit: fit,
      alignment: alignment,
      fadeInDuration: const Duration(milliseconds: 150),
      memCacheWidth: cacheWidth,
      placeholder: (_, __) => placeholder,
      errorWidget: (_, __, ___) => placeholder,
    );
  }
}

// ---------------- rating badges ----------------

class ImdbBadge extends StatelessWidget {
  final String rating;
  final double scale;
  const ImdbBadge(this.rating, {super.key, this.scale = 1});

  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.symmetric(horizontal: 5 * scale, vertical: 2 * scale),
        decoration: BoxDecoration(
          color: const Color(0xFFF5C518),
          borderRadius: BorderRadius.circular(4 * scale),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text('IMDb',
              style: TextStyle(
                  color: Colors.black,
                  fontWeight: FontWeight.w900,
                  fontSize: 9.5 * scale,
                  letterSpacing: -0.3)),
          SizedBox(width: 3 * scale),
          Text(rating,
              style: TextStyle(
                  color: Colors.black, fontWeight: FontWeight.w800, fontSize: 11 * scale)),
        ]),
      );
}

class AniListBadge extends StatelessWidget {
  final String rating;
  final double scale;
  const AniListBadge(this.rating, {super.key, this.scale = 1});

  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.symmetric(horizontal: 5 * scale, vertical: 2 * scale),
        decoration: BoxDecoration(
          color: const Color(0xFF02A9FF),
          borderRadius: BorderRadius.circular(4 * scale),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text('AL',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 9.5 * scale)),
          SizedBox(width: 3 * scale),
          Text(rating,
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 11 * scale)),
        ]),
      );
}

class TomatoBadge extends StatelessWidget {
  final int percent;
  final double scale;
  const TomatoBadge(this.percent, {super.key, this.scale = 1});

  @override
  Widget build(BuildContext context) {
    final fresh = percent >= 60;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 5 * scale, vertical: 2 * scale),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(4 * scale),
        border: Border.all(color: fresh ? const Color(0xFFFA320A) : const Color(0xFF0AC855)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Text(fresh ? '🍅' : '🤢', style: TextStyle(fontSize: 10 * scale)),
        SizedBox(width: 3 * scale),
        Text('$percent%',
            style: TextStyle(
                color: Colors.white, fontWeight: FontWeight.w800, fontSize: 11 * scale)),
      ]),
    );
  }
}

/// IMDb from the catalog right away; Rotten Tomatoes appears when available.
class RatingRow extends StatelessWidget {
  final String id;
  final String? imdb;
  final double scale;
  final bool anime;
  const RatingRow({super.key, required this.id, this.imdb, this.scale = 1, this.anime = false});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Ratings?>(
      future: RatingsService.instance.get(id),
      builder: (_, snap) {
        final r = snap.data;
        final i = (imdb != null && imdb!.isNotEmpty && imdb != '0') ? imdb : r?.imdb;
        return Wrap(spacing: 4 * scale, runSpacing: 4 * scale, children: [
          if (i != null && i.isNotEmpty) ImdbBadge(i, scale: scale),
          if (r?.tomatoes != null) TomatoBadge(r!.tomatoes!, scale: scale),
          if (anime || id.startsWith('kitsu:'))
            FutureBuilder<String?>(
              future: AniListScore.instance.get(id),
              builder: (_, a) => a.data == null ? const SizedBox() : AniListBadge(a.data!, scale: scale),
            ),
        ]);
      },
    );
  }
}

// ---------------- cards ----------------

/// Tells what's inside a [TvFocusable] whether it is focused right now.
class FocusedScope extends InheritedWidget {
  final bool on;
  const FocusedScope({super.key, required this.on, required super.child});
  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FocusedScope>()?.on ?? false;
  @override
  bool updateShouldNotify(FocusedScope old) => old.on != on;
}

/// Text that reads the right way round: Arabic right-to-left, English
/// left-to-right (so an English sentence's full stop lands at its end).
class DirText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  const DirText(this.text, {super.key, this.style, this.maxLines, this.overflow});

  static bool isRtl(String t) => RegExp(r'[\u0590-\u08FF\uFB1D-\uFEFC]').hasMatch(t);

  @override
  Widget build(BuildContext context) {
    final rtl = isRtl(text);
    final ambient = Directionality.of(context) == TextDirection.rtl;
    return Text(
      text,
      style: style,
      maxLines: maxLines,
      overflow: overflow,
      textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
      // Stay on the reading side of the page either way.
      textAlign: rtl == ambient ? TextAlign.start : TextAlign.end,
    );
  }
}

class PosterCard extends StatelessWidget {
  final String? poster;
  final String title;
  final double? progress;
  final String? subtitle;
  final VoidCallback onTap;
  final bool autofocus;
  final String? id;
  final String? imdbRating;
  final String? backdrop;
  final VoidCallback? onLongPress;

  const PosterCard({
    this.onLongPress,
    super.key,
    required this.poster,
    required this.title,
    required this.onTap,
    this.progress,
    this.subtitle,
    this.autofocus = false,
    this.id,
    this.imdbRating,
    this.backdrop,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 156,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TvFocusable(
            autofocus: autofocus,
            onTap: onTap,
            onLongPress: onLongPress,
            onFocus: (f) {
            },
            child: AspectRatio(
              aspectRatio: 2 / 3,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  NetImage(poster, cacheWidth: 330),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.center,
                        colors: [Color(0x99000000), Colors.transparent],
                      ),
                    ),
                  ),
                  if (id != null)
                    Positioned(
                      top: 7,
                      left: 7,
                      right: 7,
                      child: Directionality(
                        textDirection: TextDirection.ltr,
                        child: RatingRow(id: id!, imdb: imdbRating, scale: 0.95),
                      ),
                    ),
                  if (progress != null)
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 4,
                        color: kAccent,
                        backgroundColor: Colors.black54,
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          DirText(title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
          if (subtitle != null)
            DirText(subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11.5, color: Colors.white54)),
        ],
      ),
    );
  }
}

/// Wide card for "continue watching": backdrop, title, episode, progress.
class LandscapeCard extends StatelessWidget {
  final String? image;
  final String title;
  final String? subtitle;
  final double? progress;
  final VoidCallback onTap;
  final bool autofocus;
  final VoidCallback? onLongPress;

  const LandscapeCard({
    super.key,
    this.onLongPress,
    required this.image,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.progress,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 300,
      child: TvFocusable(
        autofocus: autofocus,
        focusScale: 1.06,
        onTap: onTap,
        onLongPress: onLongPress,
        onFocus: (f) {
        },
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: Stack(fit: StackFit.expand, children: [
            NetImage(image, cacheWidth: 640),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Color(0xE6000000)],
                  stops: [0.35, 1],
                ),
              ),
            ),
            const Center(
              child: CircleAvatar(
                radius: 18,
                backgroundColor: Color(0x80000000),
                child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: 24),
              ),
            ),
            Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                DirText(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                if (subtitle != null)
                  DirText(subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white70, fontSize: 12)),
                if (progress != null) ...[
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 4,
                      color: kAccent,
                      backgroundColor: Colors.white24,
                    ),
                  ),
                ],
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class RowTitle extends StatelessWidget {
  final String text;
  const RowTitle(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: rowPadding(context, 0).copyWith(top: 26, bottom: 6),
        child: Text(text, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
      );
}

/// Pill button used on hero/details.
class PillButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool primary;
  final bool autofocus;
  final FocusNode? focusNode;
  final KeyEventResult Function(KeyEvent e)? onKey;
  final bool scrollTop;
  const PillButton({
    super.key,
    this.focusNode,
    this.onKey,
    this.scrollTop = false,
    required this.icon,
    required this.label,
    required this.onTap,
    this.primary = false,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) => TvFocusable(
        autofocus: autofocus,
        focusNode: focusNode,
        onKey: onKey,
        radius: const BorderRadius.all(Radius.circular(10)),
        focusScale: 1.04,
        ring: false,
        scrollTop: scrollTop,
        onTap: onTap,
        child: GlassButtonBody(icon: icon, label: label, primary: primary),
      );
}

/// The app's button look: light glass (like the side menu); the main action
/// is soft white. No big solid colour blocks.
class GlassButtonBody extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool primary;
  final bool small;
  const GlassButtonBody({super.key, required this.icon, required this.label, this.primary = false, this.small = false});

  @override
  Widget build(BuildContext context) {
    // Flat, no outline. Focused = solid white, like the big TV apps.
    final on = FocusedScope.of(context);
    final light = primary || on;
    final fg = light ? const Color(0xFF0B0F18) : Colors.white;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 110),
      padding: EdgeInsets.symmetric(horizontal: small ? 14 : 18, vertical: small ? 8 : 10),
      decoration: BoxDecoration(
        color: on
            ? Colors.white
            : primary
                ? Colors.white.withValues(alpha: 0.88)
                : Colors.white.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, color: fg, size: small ? 18 : 21),
        SizedBox(width: small ? 6 : 8),
        Text(label, style: TextStyle(color: fg, fontWeight: FontWeight.w600, fontSize: small ? 13.5 : 15)),
      ]),
    );
  }
}

/// A text box that does NOT pop up the keyboard when the remote just passes
/// over it. Pressing it opens an editor with the keyboard.
class TvTextField extends StatefulWidget {
  final TextEditingController controller;
  final String hint;
  final bool obscure;
  final IconData icon;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final bool autofocus;

  const TvTextField({
    super.key,
    required this.controller,
    required this.hint,
    this.obscure = false,
    this.icon = Icons.edit,
    this.onSubmitted,
    this.onChanged,
    this.autofocus = false,
  });

  @override
  State<TvTextField> createState() => _TvTextFieldState();
}

/// Types right in the field (no extra box). Passing over it with the remote
/// does NOT open the keyboard; pressing OK (or tapping) starts typing.
class _TvTextFieldState extends State<TvTextField> {
  final _input = FocusNode(canRequestFocus: false, skipTraversal: true);
  bool _editing = false;

  @override
  void initState() {
    super.initState();
    _input.addListener(() {
      if (!_input.hasFocus && _editing) _stop();
    });
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _start() {
    setState(() => _editing = true);
    _input.canRequestFocus = true;
    _input.requestFocus();
    SystemChannels.textInput.invokeMethod('TextInput.show');
  }

  void _stop() {
    if (!mounted) return;
    _input.canRequestFocus = false;
    setState(() => _editing = false);
  }

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      autofocus: widget.autofocus,
      focusScale: 1.02,
      radius: const BorderRadius.all(Radius.circular(14)),
      onTap: _start,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: _editing ? 0.12 : 0.06),
          border: Border.all(color: _editing ? kAccent : Colors.white12, width: _editing ? 1.5 : 1),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(children: [
          Icon(widget.icon, color: _editing ? kAccent : Colors.white54),
          const SizedBox(width: 12),
          Expanded(
            child: IgnorePointer(
              ignoring: !_editing,
              child: TextField(
                controller: widget.controller,
                focusNode: _input,
                readOnly: !_editing,
                showCursor: _editing,
                obscureText: widget.obscure && !_editing,
                textInputAction: TextInputAction.done,
                style: const TextStyle(fontSize: 16),
                decoration: InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  hintText: widget.hint,
                  hintStyle: const TextStyle(color: Colors.white38),
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                ),
                onChanged: widget.onChanged,
                onSubmitted: (v) {
                  _stop();
                  widget.onSubmitted?.call(v.trim());
                },
                onTapOutside: (_) {
                  if (_editing) _input.unfocus();
                },
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Asks for a short text (opens the keyboard only after the user chose to type).
Future<String?> askText(BuildContext context, {required String hint, String initial = ''}) async {
  final temp = TextEditingController(text: initial);
  final r = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: kSurface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      content: SizedBox(
        width: 520,
        child: TextField(
          controller: temp,
          autofocus: true,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(hintText: hint, border: const OutlineInputBorder()),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(ctx, temp.text), child: const Text('تم')),
      ],
    ),
  );
  final t = r?.trim();
  return (t == null || t.isEmpty) ? null : t;
}


/// Small, clean back arrow used at the top of pages (TV). On iPhone/iPad a
/// floating one is always shown instead (see main.dart), so this hides there.
class BackArrow extends StatelessWidget {
  const BackArrow({super.key});

  @override
  Widget build(BuildContext context) {
    if (SectionScope.of(context)) {
      // Section root: the corner button opens the side menu.
      final body = Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.40),
          shape: BoxShape.circle,
        ),
        child: const Icon(Icons.menu_rounded, size: 20, color: Colors.white),
      );
      return Padding(
        padding: const EdgeInsetsDirectional.only(end: 14),
        child: TvFocusable(
          radius: const BorderRadius.all(Radius.circular(20)),
          focusScale: 1.1,
          onTap: () => showSideMenu(context),
          child: body,
        ),
      );
    }
    // iPhone/iPad: leave room for the floating arrow instead.
    if (Platform.isIOS) return const SizedBox(width: 52, height: 40);
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 14),
      child: TvFocusable(
        radius: const BorderRadius.all(Radius.circular(20)),
        focusScale: 1.1,
        onTap: () => Navigator.of(context).maybePop(),
        child: const BackArrowBody(),
      ),
    );
  }
}

class BackArrowBody extends StatelessWidget {
  const BackArrowBody({super.key});
  @override
  Widget build(BuildContext context) => Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.40),
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        // RTL: "back" points to the right.
        child: const Icon(Icons.arrow_forward_ios_rounded, size: 17, color: Colors.white),
      );
}
