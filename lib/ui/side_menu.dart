import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/models.dart';
import '../api/stremio.dart';
import '../api/tmdb.dart';
import '../api/mdblist_lists.dart';
import 'live_page.dart';
import '../api/trakt.dart';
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
  late final Future<(List<(Addon, CatalogDef)>, List<(Addon, CatalogDef)>, bool)> _data = () async {
    final results = await Future.wait([
      Stremio.instance.animeCatalogs(),
      Stremio.instance.homeCatalogs(),
    ]);
    return (results[0], results[1], await Tmdb.instance.hasKey());
  }();

  // Movies + series of one TMDB discover query, mixed by popularity.
  static Future<List<MetaItem>> _both(Map<String, String> q, {Map<String, String>? tvQ}) async {
    final r = await Future.wait([
      Tmdb.instance.list('movie', '/discover/movie', q),
      Tmdb.instance.list('tv', '/discover/tv', tvQ ?? q),
    ]);
    final out = <MetaItem>[];
    for (var i = 0; i < 40; i++) {
      if (i < r[1].length) out.add(r[1][i]);
      if (i < r[0].length) out.add(r[0][i]);
    }
    return out;
  }

  // Streaming platform: try Saudi availability first, then the US catalog.
  static Future<List<MetaItem>> _platform(String ids) async {
    for (final region in const ['SA', 'US']) {
      final l = await _both({
        'with_watch_providers': ids,
        'watch_region': region,
        'sort_by': 'popularity.desc',
      });
      if (l.isNotEmpty) return l;
    }
    return const [];
  }

  static final _platforms = <(String, String, IconData)>[
    ('Netflix', '8', Icons.movie_filter_rounded),
    ('Prime Video', '9|119', Icons.local_shipping_rounded),
    ('Disney+', '337', Icons.castle_rounded),
    ('Apple TV+', '350|2', Icons.phone_iphone_rounded),
    ('HBO Max', '1899|384', Icons.theaters_rounded),
    ('شاهد VIP', '1715', Icons.live_tv_rounded),
    ('OSN+', '629', Icons.tv_rounded),
    ('Crunchyroll', '283', Icons.auto_awesome_rounded),
  ];

  static final _languages = <(String, String, String)>[
    ('عربي', 'ar', 'العربية'),
    ('كوري', 'ko', 'الكورية'),
    ('تركي', 'tr', 'التركية'),
    ('ياباني', 'ja', 'اليابانية'),
    ('هندي', 'hi', 'الهندية'),
    ('إسباني', 'es', 'الإسبانية'),
    ('صيني', 'zh', 'الصينية'),
  ];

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
          margin: EdgeInsets.fromLTRB(
            0,
            16 + MediaQuery.viewPaddingOf(context).top,
            16 + MediaQuery.viewPaddingOf(context).right,
            16 + MediaQuery.viewPaddingOf(context).bottom,
          ),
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
              final (anime, home, tmdb) = snap.data!;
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
                _Tile(
                  autofocus: takeFirst(),
                  icon: Icons.live_tv_rounded,
                  label: 'قنوات مباشرة',
                  onTap: () => _go(const LivePage()),
                ),
                if (Trakt.instance.user.value != null) ...[
                  _Tile(
                    icon: Icons.auto_awesome_rounded,
                    label: 'مقترحة لك (Trakt)',
                    onTap: () => _go(CollectionPage(
                      title: 'مقترحة لك',
                      type: 'movie',
                      load: Trakt.instance.recommendations,
                    )),
                  ),
                  _Tile(
                    icon: Icons.bookmark_added_rounded,
                    label: 'قائمة المشاهدة (Trakt)',
                    onTap: () => _go(CollectionPage(
                      title: 'قائمة المشاهدة',
                      type: 'movie',
                      load: Trakt.instance.watchlist,
                    )),
                  ),
                ],
                const SizedBox(height: 8),
                if (tmdb) ...[
                  const _SectionTitle('مختارات'),
                  _Tile(
                    autofocus: takeFirst(),
                    icon: Icons.trending_up_rounded,
                    label: 'الرائج هذا الأسبوع',
                    onTap: () => _go(CollectionPage(
                      title: 'الرائج هذا الأسبوع',
                      type: 'movie',
                      load: () async {
                        final r = await Future.wait([
                          Tmdb.instance.list('movie', '/trending/movie/week'),
                          Tmdb.instance.list('tv', '/trending/tv/week'),
                        ]);
                        return [for (var i = 0; i < 40; i++) ...[
                          if (i < r[0].length) r[0][i],
                          if (i < r[1].length) r[1][i],
                        ]];
                      },
                    )),
                  ),
                  _Tile(
                    icon: Icons.local_movies_rounded,
                    label: 'في السينما الآن',
                    onTap: () => _go(CollectionPage(
                      title: 'في السينما الآن',
                      type: 'movie',
                      load: () => Tmdb.instance.list('movie', '/movie/now_playing', {'region': 'SA'}),
                    )),
                  ),
                  _Tile(
                    icon: Icons.event_rounded,
                    label: 'قادم قريبًا',
                    onTap: () => _go(CollectionPage(
                      title: 'قادم قريبًا',
                      type: 'movie',
                      load: () => Tmdb.instance.list('movie', '/movie/upcoming'),
                    )),
                  ),
                  _Tile(
                    icon: Icons.workspace_premium_rounded,
                    label: 'الأعلى تقييمًا على الإطلاق',
                    onTap: () => _go(CollectionPage(
                      title: 'الأعلى تقييمًا',
                      type: 'movie',
                      load: () => _both({'sort_by': 'vote_average.desc', 'vote_count.gte': '5000'},
                          tvQ: {'sort_by': 'vote_average.desc', 'vote_count.gte': '2000'}),
                    )),
                  ),
                  _Tile(
                    icon: Icons.child_care_rounded,
                    label: 'للأطفال والعائلة',
                    onTap: () => _go(CollectionPage(
                      title: 'للأطفال والعائلة',
                      type: 'movie',
                      load: () => _both({
                        'with_genres': '10751',
                        'certification_country': 'US',
                        'certification.lte': 'PG',
                        'sort_by': 'popularity.desc',
                      }, tvQ: {'with_genres': '10762', 'sort_by': 'popularity.desc'}),
                    )),
                  ),
                  const SizedBox(height: 18),
                  const _SectionTitle('المنصات'),
                  Wrap(spacing: 10, runSpacing: 10, children: [
                    for (final (name, ids, icon) in _platforms)
                      _Pill(
                        label: name,
                        icon: icon,
                        onTap: () => _go(CollectionPage(
                          title: name,
                          type: 'movie',
                          load: () => _platform(ids),
                        )),
                      ),
                  ]),
                  const SizedBox(height: 18),
                  const _SectionTitle('حسب اللغة'),
                  Wrap(spacing: 10, runSpacing: 10, children: [
                    for (final (name, code, word) in _languages)
                      _Pill(
                        label: name,
                        onTap: () => _go(CollectionPage(
                          title: 'أعمال باللغة $word',
                          type: 'movie',
                          load: () => _both({
                            'with_original_language': code,
                            'sort_by': 'popularity.desc',
                            'vote_count.gte': '30',
                            if (code == 'ja') 'without_genres': '16',
                          }),
                        )),
                      ),
                  ]),
                  const SizedBox(height: 18),
                ],
                if (anime.isNotEmpty || tmdb) ...[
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
                  if (tmdb) ...[
                    _Tile(
                      autofocus: takeFirst(),
                      icon: Icons.whatshot_rounded,
                      label: 'أشهر مسلسلات الأنمي',
                      onTap: () => _go(CollectionPage(
                        title: 'أشهر مسلسلات الأنمي',
                        type: 'series',
                        load: () => Tmdb.instance.list('tv', '/discover/tv', {
                          'with_genres': '16',
                          'with_original_language': 'ja',
                          'sort_by': 'popularity.desc',
                        }),
                      )),
                    ),
                    _Tile(
                      icon: Icons.movie_creation_rounded,
                      label: 'أفلام أنمي',
                      onTap: () => _go(CollectionPage(
                        title: 'أفلام أنمي',
                        type: 'movie',
                        load: () => Tmdb.instance.list('movie', '/discover/movie', {
                          'with_genres': '16',
                          'with_original_language': 'ja',
                          'sort_by': 'popularity.desc',
                        }),
                      )),
                    ),
                  ],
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
                FutureBuilder<List<(int, String, int, bool)>>(
                  future: MdbLists.instance.lists(),
                  builder: (_, l) {
                    final lists = l.data ?? const [];
                    if (lists.isEmpty) return const SizedBox();
                    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      const SizedBox(height: 18),
                      const _SectionTitle('قوائم MDBList'),
                      for (final (id, name, count, mine) in lists)
                        _Tile(
                          icon: mine ? Icons.bookmark_rounded : Icons.public_rounded,
                          label: count > 0 ? '$name ($count)' : name,
                          onTap: () => _go(CollectionPage(
                            title: name,
                            type: 'movie',
                            load: () => MdbLists.instance.items(id),
                          )),
                        ),
                    ]);
                  },
                ),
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
  final IconData? icon;
  const _Pill({required this.label, required this.onTap, this.autofocus = false, this.icon});

  @override
  Widget build(BuildContext context) => TvFocusable(
        autofocus: autofocus,
        focusScale: 1.08,
        radius: const BorderRadius.all(Radius.circular(22)),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          color: Colors.white.withValues(alpha: 0.08),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: 18, color: kAccent), const SizedBox(width: 6)],
            Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
          ]),
        ),
      );
}
