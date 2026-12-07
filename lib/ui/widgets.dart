import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

const kAccent = Color(0xFFE8A33D);

/// A focusable, clickable tile that grows and gets a gold border when the
/// TV remote focuses it, and scrolls itself into view.
class TvFocusable extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  final bool autofocus;
  final BorderRadius radius;
  final double focusScale;

  const TvFocusable({
    super.key,
    required this.child,
    required this.onTap,
    this.autofocus = false,
    this.radius = const BorderRadius.all(Radius.circular(12)),
    this.focusScale = 1.08,
  });

  @override
  State<TvFocusable> createState() => _TvFocusableState();
}

class _TvFocusableState extends State<TvFocusable> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: _focused ? widget.focusScale : 1,
      duration: const Duration(milliseconds: 140),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        decoration: BoxDecoration(
          borderRadius: widget.radius,
          border: Border.all(color: _focused ? kAccent : Colors.transparent, width: 3),
          boxShadow: _focused
              ? [BoxShadow(color: kAccent.withValues(alpha: 0.35), blurRadius: 18)]
              : const [],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            autofocus: widget.autofocus,
            borderRadius: widget.radius,
            onTap: widget.onTap,
            onFocusChange: (f) {
              setState(() => _focused = f);
              if (f) {
                Scrollable.ensureVisible(
                  context,
                  alignment: 0.5,
                  duration: const Duration(milliseconds: 180),
                );
              }
            },
            child: ClipRRect(borderRadius: widget.radius, child: widget.child),
          ),
        ),
      ),
    );
  }
}

class NetImage extends StatelessWidget {
  final String? url;
  final BoxFit fit;
  const NetImage(this.url, {super.key, this.fit = BoxFit.cover});

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(color: const Color(0xFF2A221D));
    if (url == null || url!.isEmpty) return placeholder;
    return CachedNetworkImage(
      imageUrl: url!,
      fit: fit,
      placeholder: (_, __) => placeholder,
      errorWidget: (_, __, ___) => placeholder,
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

  const PosterCard({
    super.key,
    required this.poster,
    required this.title,
    required this.onTap,
    this.progress,
    this.subtitle,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 150,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TvFocusable(
            autofocus: autofocus,
            onTap: onTap,
            child: AspectRatio(
              aspectRatio: 2 / 3,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  NetImage(poster),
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
          const SizedBox(height: 6),
          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          if (subtitle != null)
            Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: Colors.white60)),
        ],
      ),
    );
  }
}

class RowTitle extends StatelessWidget {
  final String text;
  const RowTitle(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(32, 24, 32, 10),
        child: Text(text, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      );
}
