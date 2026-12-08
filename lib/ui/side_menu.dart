import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/models.dart';
import '../api/stremio.dart';
import 'browse_page.dart';
import 'rows.dart';
import 'widgets.dart';

String _animeLabel(CatalogDef c) {
  final id = c.id.toLowerCase();
  if (id.contains('trending')) return 'الرائج الآن';
  if (id.contains('airing')) return 'يُعرض هذا الموسم';
  if (id.contains('popular')) return 'الأكثر شعبية';
  if (id.contains('rating')) return 'الأعلى تقييمًا';
  return c.name;
}

IconData _animeIcon(CatalogDef c) {
  final id = c.id.toLowerCase();
  if (id.contains('trending')) return Icons.local_fire_department_rounded;
  if (id.contains('airing')) return Icons.live_tv_rounded;
  if (id.contains('popular')) return Icons.favorite_rounded;
  if (id.contains('rating')) return Icons.emoji_events_rounded;
  return Icons.auto_awesome_rounded;
}

/// Side menu of curated lists (anime, movie genres, series genres). It slides in
/// from the right edge; ← or Back closes it.
Future<void> showSideMenu(BuildContext context) async {
  final page = await showGeneralDialog<Widget>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'lists',
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 240),
    pageBuilder: (ctx, _, __) => const Align(alignment: Alignment.centerRight, child: _SideMenu()),
    transitionBuilder: (ctx, a, _, child) => SlideTransition(
      position: Tween(begin: const Offset(0.35, 0), end: Offset.zero)
          .animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
      child: FadeTransition(opacity: a, child: child),
    ),
  );
  if (page != null && context.mounted) {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }
}

class _SideMenu extends StatefulWidget {
  const _SideMenu();
  @override
  State<_SideMenu> createState() => _SideMenuState();
}

class _SideMenuState extends State<_SideMenu> {
  late final Future<(List<(Addon, CatalogDef)>, List<(Addon, CatalogDef)>)> _data = () async {
    final results = await Future.wait([
      Stremio.instance.animeCatalogs(),
      Stremio.instance.homeCatalogs(),
    ]);
    return (results[0], results[1]);
  }();

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.arrowLeft) {
      return KeyEventResult.ignored;
    }
    final f = FocusManager.instance.primaryFocus;
    if (f == null || !f.focusInDirection(TraversalDirection.left)) Navigator.of(context).pop();
    return KeyEventResult.handled;
  }

  void _go(Widget page) => Navigator.of(context).pop(page);

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.of(context).size.height;
    return Focus(
      onKeyEvent: _onKey,
      child: Material(
        type: MaterialType.transparency,
        child: Container(
          width: 440,
          height: h,
          margin: const EdgeInsets.fromLTRB(0, 16, 16, 16),
          decoration: BoxDecoration(
            color: const Color(0xF20D1422),
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: Colors.white10),
            boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 40)],
          ),
          child: FutureBuilder(
            future: _data,
            builder: (context, snap) {
              if (!snap.hasData) {
                return const Center(child: CircularProgressIndicator(color: kAccent));
              }
              final (anime, home) = snap.data!;
              final movieTop = home.where((r) => r.$2.type == 'movie').firstOrNull;
              final seriesTop = home.where((r) => r.$2.type == 'series').firstOrNull;
              var first = true;
              bool takeFirst() {
                final f = first;
                first = false;
                return f;
              }

              return ListView(padding: const EdgeInsets.fromLTRB(22, 26, 22, 30), children: [
                const Row(children: [
                  Icon(Icons.grid_view_rounded, color: kAccent, size: 28),
                  SizedBox(width: 10),
                  Text('القوائم', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900)),
                ]),
                const SizedBox(height: 22),
                if (anime.isNotEmpty) ...[
                  const _SectionTitle('أنمي'),
                  for (final r in anime)
                    _Tile(
                      autofocus: takeFirst(),
                      icon: _animeIcon(r.$2),
                      label: _animeLabel(r.$2),
                      onTap: () => _go(CollectionPage(
                        title: 'أنمي · ${_animeLabel(r.$2)}',
                        type: 'anime',
                        load: () => Stremio.instance.catalog(r.$1, r.$2),
                      )),
                    ),
                ],
                for (final (label, top) in [('أفلام', movieTop), ('مسلسلات', seriesTop)])
                  if (top != null) ...[
                    const SizedBox(height: 18),
                    _SectionTitle('$label حسب النوع'),
                    Wrap(spacing: 10, runSpacing: 10, children: [
                      for (final g in top.$2.genres)
                        _Pill(
                          autofocus: takeFirst(),
                          label: genreLabel(g),
                          onTap: () => _go(CollectionPage(
                            title: '$label · ${genreLabel(g)}',
                            type: top.$2.type,
                            load: () => Stremio.instance.catalog(top.$1, top.$2, genre: g),
                          )),
                        ),
                    ]),
                  ],
              ]);
            },
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;
  const _SectionTitle(this.text);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Text(text,
            style: const TextStyle(color: Colors.white60, fontSize: 15, fontWeight: FontWeight.w800)),
      );
}

class _Tile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool autofocus;
  const _Tile({required this.icon, required this.label, required this.onTap, this.autofocus = false});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TvFocusable(
          autofocus: autofocus,
          focusScale: 1.03,
          radius: const BorderRadius.all(Radius.circular(18)),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            color: Colors.white.withValues(alpha: 0.06),
            child: Row(children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  gradient: LinearGradient(colors: [kAccent, kAccent.withValues(alpha: 0.5)]),
                ),
                child: Icon(icon, color: const Color(0xFF04121F)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(label, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              ),
              const Icon(Icons.chevron_left_rounded, color: Colors.white38),
            ]),
          ),
        ),
      );
}

class _Pill extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  final bool autofocus;
  const _Pill({required this.label, required this.onTap, this.autofocus = false});

  @override
  Widget build(BuildContext context) => TvFocusable(
        autofocus: autofocus,
        focusScale: 1.08,
        radius: const BorderRadius.all(Radius.circular(22)),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          color: Colors.white.withValues(alpha: 0.08),
          child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
      );
}
