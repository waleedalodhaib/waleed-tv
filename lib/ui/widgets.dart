import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/ratings.dart';

const kAccent = Color(0xFFE8A33D);
const kBg = Color(0xFF0B0A0F);
const kSurface = Color(0xFF17151D);

/// Shared "ambient" backdrop: the art of whatever is focused, blurred and
/// faded behind the whole screen (like Apple TV / Google TV).
final ambientBackdrop = ValueNotifier<String?>(null);

class AmbientBackground extends StatelessWidget {
  final Widget child;
  const AmbientBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Stack(fit: StackFit.expand, children: [
      const DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(-0.6, -0.8),
            radius: 1.4,
            colors: [Color(0xFF2A1C14), kBg],
          ),
        ),
      ),
      ValueListenableBuilder<String?>(
        valueListenable: ambientBackdrop,
        builder: (_, url, __) => AnimatedSwitcher(
          duration: const Duration(milliseconds: 700),
          child: url == null
              ? const SizedBox.expand()
              : SizedBox.expand(
                  key: ValueKey(url),
                  child: ImageFiltered(
                    imageFilter: ImageFilter.blur(sigmaX: 2, sigmaY: 2),
                    child: Opacity(opacity: 0.32, child: NetImage(url)),
                  ),
                ),
        ),
      ),
      const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x330B0A0F), Color(0xCC0B0A0F), kBg],
            stops: [0, 0.55, 1],
          ),
        ),
      ),
      child,
    ]);
  }
}

/// A focusable, clickable tile that grows and gets a gold ring + glow when
/// the TV remote focuses it, and scrolls itself into view.
class TvFocusable extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  final bool autofocus;
  final BorderRadius radius;
  final double focusScale;
  final ValueChanged<bool>? onFocus;

  /// Hold OK on the remote (or long-press on touch) for the options menu.
  final VoidCallback? onLongPress;

  const TvFocusable({
    super.key,
    required this.child,
    required this.onTap,
    this.onLongPress,
    this.autofocus = false,
    this.radius = const BorderRadius.all(Radius.circular(14)),
    this.focusScale = 1.08,
    this.onFocus,
  });

  @override
  State<TvFocusable> createState() => _TvFocusableState();
}

class _TvFocusableState extends State<TvFocusable> {
  bool _focused = false;
  int _okRepeats = 0;
  bool _longFired = false;

  static bool _isOk(LogicalKeyboardKey k) =>
      k == LogicalKeyboardKey.select ||
      k == LogicalKeyboardKey.enter ||
      k == LogicalKeyboardKey.numpadEnter ||
      k == LogicalKeyboardKey.gameButtonA;

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (widget.onLongPress == null || !_isOk(e.logicalKey)) return KeyEventResult.ignored;
    if (e is KeyDownEvent) {
      _okRepeats = 0;
      _longFired = false;
    } else if (e is KeyRepeatEvent) {
      _okRepeats++;
      if (_okRepeats >= 6 && !_longFired) {
        _longFired = true;
        HapticFeedback.mediumImpact();
        widget.onLongPress!();
      }
    } else if (e is KeyUpEvent) {
      if (!_longFired) widget.onTap();
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: _focused ? widget.focusScale : 1,
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        decoration: BoxDecoration(
          borderRadius: widget.radius,
          border: Border.all(color: _focused ? kAccent : Colors.transparent, width: 3),
          boxShadow: _focused
              ? [BoxShadow(color: kAccent.withValues(alpha: 0.45), blurRadius: 26, spreadRadius: 1)]
              : const [BoxShadow(color: Colors.black54, blurRadius: 10, offset: Offset(0, 4))],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _onKey,
            child: InkWell(
            autofocus: widget.autofocus,
            borderRadius: widget.radius,
            onTap: widget.onTap,
            onLongPress: widget.onLongPress,
            onFocusChange: (f) {
              setState(() => _focused = f);
              widget.onFocus?.call(f);
              if (f) {
                Scrollable.ensureVisible(
                  context,
                  alignment: 0.5,
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                );
              }
            },
            child: ClipRRect(borderRadius: widget.radius, child: widget.child),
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
  const NetImage(this.url, {super.key, this.fit = BoxFit.cover, this.alignment = Alignment.center});

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(colors: [Color(0xFF221D26), Color(0xFF16131A)]),
      ),
    );
    if (url == null || url!.isEmpty) return placeholder;
    return CachedNetworkImage(
      imageUrl: url!,
      fit: fit,
      alignment: alignment,
      fadeInDuration: const Duration(milliseconds: 250),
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
  const RatingRow({super.key, required this.id, this.imdb, this.scale = 1});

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
        ]);
      },
    );
  }
}

// ---------------- cards ----------------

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
              if (f && backdrop != null) ambientBackdrop.value = backdrop;
            },
            child: AspectRatio(
              aspectRatio: 2 / 3,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  NetImage(poster),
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
          Text(title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
          if (subtitle != null)
            Text(subtitle!,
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
          if (f && image != null) ambientBackdrop.value = image;
        },
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: Stack(fit: StackFit.expand, children: [
            NetImage(image),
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
                radius: 22,
                backgroundColor: Color(0x99000000),
                child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: 30),
              ),
            ),
            Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                if (subtitle != null)
                  Text(subtitle!,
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
        padding: const EdgeInsets.fromLTRB(40, 26, 40, 6),
        child: Row(children: [
          Container(
            width: 4,
            height: 20,
            decoration: BoxDecoration(color: kAccent, borderRadius: BorderRadius.circular(2)),
          ),
          const SizedBox(width: 10),
          Text(text, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
        ]),
      );
}

/// Pill button used on hero/details.
class PillButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool primary;
  final bool autofocus;
  const PillButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.primary = false,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) => TvFocusable(
        autofocus: autofocus,
        radius: const BorderRadius.all(Radius.circular(30)),
        focusScale: 1.06,
        onTap: onTap,
        child: Container(
          color: primary ? kAccent : Colors.white.withValues(alpha: 0.14),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, color: primary ? Colors.black : Colors.white),
            const SizedBox(width: 8),
            Text(label,
                style: TextStyle(
                    color: primary ? Colors.black : Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 16)),
          ]),
        ),
      );
}
