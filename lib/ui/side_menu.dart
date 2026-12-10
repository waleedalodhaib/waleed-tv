import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/mdblist_lists.dart';
import '../api/models.dart';
import '../api/new_episodes.dart';
import '../api/stremio.dart';
import '../api/tmdb.dart';
import '../api/trakt.dart';
import '../data/profiles.dart';
import 'browse_page.dart';
import 'downloads_page.dart';
import 'live_page.dart';
import 'playback.dart';
import 'profiles_page.dart';
import 'rows.dart';
import 'search_page.dart';
import 'settings_page.dart';
import 'widgets.dart';
import 'sections.dart';

// ===================================================================
// Lists shared by the rail, the Categories page and the rows pages
// ===================================================================

class _Lists {
  static Future<List<MetaItem>> both(Map<String, String> q, {Map<String, String>? tvQ}) async {
    final r = await Future.wait([
      Tmdb.instance.list('movie', '/discover/movie', q),
      Tmdb.instance.list('tv', '/discover/tv', tvQ ?? q),
    ]);
    return [
      for (var i = 0; i < 40; i++) ...[
        if (i < r[1].length) r[1][i],
        if (i < r[0].length) r[0][i],
      ]
    ];
  }

  static Future<List<MetaItem>> platform(String ids) async {
    for (final region in const ['SA', 'US']) {
      final l = await both({'with_watch_providers': ids, 'watch_region': region, 'sort_by': 'popularity.desc'});
      if (l.isNotEmpty) return l;
    }
    return const [];
  }

  static Future<List<MetaItem>> trending() async {
    final r = await Future.wait([
      Tmdb.instance.list('movie', '/trending/movie/week'),
      Tmdb.instance.list('tv', '/trending/tv/week'),
    ]);
    return [
      for (var i = 0; i < 40; i++) ...[
        if (i < r[0].length) r[0][i],
        if (i < r[1].length) r[1][i],
      ]
    ];
  }

  static const platforms = <(String, String, int)>[
    ('Netflix', '8', 0xFFE50914),
    ('شاهد VIP', '1715', 0xFF1BB27B),
    ('Prime Video', '9|119', 0xFF00A8E1),
    ('Disney+', '337', 0xFF113CCF),
    ('Apple TV+', '350|2', 0xFF555555),
    ('HBO Max', '1899|384', 0xFF6B2BD9),
    ('OSN+', '629', 0xFFE4B14B),
    ('Crunchyroll', '283', 0xFFF47521),
  ];

  static const languages = <(String, String, String)>[
    ('عربي', 'ar', 'العربية'),
    ('كوري', 'ko', 'الكورية'),
    ('تركي', 'tr', 'التركية'),
    ('ياباني', 'ja', 'اليابانية'),
    ('هندي', 'hi', 'الهندية'),
    ('إسباني', 'es', 'الإسبانية'),
    ('صيني', 'zh', 'الصينية'),
  ];
}

/// Public helpers for the home screen rows.
Future<List<MetaItem>> platformTitles(String ids) => _Lists.platform(ids);
Future<List<MetaItem>> languageTitles(String code) =>
    _Lists.both({'with_original_language': code, 'sort_by': 'popularity.desc', 'vote_count.gte': '10'});

// ===================================================================
// The rail (Netflix / Shahid style), opened from the right edge
// ===================================================================

Future<void> showSideMenu(BuildContext context) async {
  final picked = await showGeneralDialog<Object>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'menu',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (ctx, _, __) => const _Rail(),
    transitionBuilder: (ctx, a, _, child) => FadeTransition(
      opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
      child: SlideTransition(
        position: Tween(begin: const Offset(0.08, 0), end: Offset.zero)
            .animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
        child: child,
      ),
    ),
  );
  if (picked is String) {
    Sections.current.value = picked; // switch section in place
  } else if (picked is Widget && context.mounted) {
    await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(builder: (_) => picked));
  }
}

class _Rail extends StatefulWidget {
  const _Rail();
  @override
  State<_Rail> createState() => _RailState();
}

class _RailState extends State<_Rail> {
  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.arrowLeft) return KeyEventResult.ignored;
    Navigator.of(context).pop(); // ← back to the content
    return KeyEventResult.handled;
  }

  void _go(Widget page) => Navigator.of(context).pop(page);

  @override
  Widget build(BuildContext context) {
    final vp = MediaQuery.viewPaddingOf(context);
    final h = MediaQuery.sizeOf(context).height;
    final p = Profiles.instance.current.value;
    final phone = Platform.isIOS;
    final items = <(IconData, String, String)>[
      if (!phone) (Icons.search_rounded, 'بحث', 'search'),
      (Icons.home_rounded, 'الرئيسية', 'home'),
      (Icons.tv_rounded, 'مسلسلات', 'series'),
      (Icons.movie_rounded, 'أفلام', 'movies'),
      (Icons.auto_awesome_rounded, 'أنمي', 'anime'),
      (Icons.language_rounded, 'عربي', 'arabic'),
      (Icons.flag_rounded, 'تركي', 'turkish'),
      if (!phone) (Icons.local_fire_department_rounded, 'جديد ورائج', 'newhot'),
      if (!phone) (Icons.bookmark_rounded, 'قائمتي', 'mylist'),
      (Icons.live_tv_rounded, 'قنوات مباشرة', 'live'),
      (Icons.grid_view_rounded, 'التصنيفات', 'categories'),
    ];
    final cur = Sections.current.value;
    return Focus(
      onKeyEvent: _onKey,
      child: Material(
        type: MaterialType.transparency,
        child: Stack(children: [
          // Soft darkening from the right edge over the page behind.
          Positioned.fill(
            child: GestureDetector(
              onTap: () => Navigator.of(context).pop(),
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerRight,
                    end: Alignment.centerLeft,
                    // Solid behind the list so nothing shows through the words.
                    colors: [Color(0xFA05070B), Color(0xF205070B), Color(0x9905070B), Color(0x4D05070B)],
                    stops: [0, 0.3, 0.6, 1],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            width: 360 + vp.right,
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 30 + vp.top, 34 + vp.right, 24 + vp.bottom),
              child: SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: (h - 54 - vp.top - vp.bottom).clamp(0, double.infinity)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        if (!phone) _RailItem(
                          leading: Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: Color(p.color),
                              borderRadius: BorderRadius.circular(9),
                            ),
                            alignment: Alignment.center,
                            child: Text(p.name.characters.first,
                                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                          ),
                          label: p.name,
                          small: true,
                          onTap: () => _go(const ProfilesPage()),
                        ),
                        SizedBox(height: phone ? 10 : 26),
                        for (var i = 0; i < items.length; i++)
                          _RailItem(
                            autofocus: items[i].$3 == cur,
                            selected: items[i].$3 == cur,
                            icon: items[i].$1,
                            label: items[i].$2,
                            onTap: () => Navigator.of(context).pop(items[i].$3),
                          ),
                      ]),
                      if (!phone)
                        _RailItem(
                          icon: Icons.settings_rounded,
                          label: 'الإعدادات',
                          small: true,
                          onTap: () => _go(const SettingsPage()),
                        )
                      else
                        const SizedBox(),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

class _RailItem extends StatefulWidget {
  final IconData? icon;
  final Widget? leading;
  final String label;
  final VoidCallback onTap;
  final bool autofocus;
  final bool small;
  final bool selected;
  const _RailItem({
    this.icon,
    this.leading,
    required this.label,
    required this.onTap,
    this.autofocus = false,
    this.small = false,
    this.selected = false,
  });

  @override
  State<_RailItem> createState() => _RailItemState();
}

class _RailItemState extends State<_RailItem> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final on = _focused || widget.selected;
    final color = on ? Colors.white : Colors.white.withValues(alpha: 0.55);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: TvFocusable(
        autofocus: widget.autofocus,
        focusScale: 1.0,
        ring: false,
        radius: const BorderRadius.all(Radius.circular(10)),
        onFocus: (f) => setState(() => _focused = f),
        onTap: widget.onTap,
        child: Container(
          color: _focused ? Colors.white.withValues(alpha: 0.16) : Colors.transparent,
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: widget.small ? 9 : 11),
          child: Row(children: [
            widget.leading ??
                Icon(widget.icon, size: widget.small ? 21 : 23, color: color),
            const SizedBox(width: 18),
            Expanded(
              child: AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 160),
                style: TextStyle(
                  fontFamily: DefaultTextStyle.of(context).style.fontFamily,
                  fontSize: widget.small ? 16 : 18,
                  fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                  color: color,
                ),
                child: Text(widget.label),
              ),
            ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: 3,
              height: widget.selected ? 20 : 0,
              decoration: BoxDecoration(color: kAccent, borderRadius: BorderRadius.circular(2)),
            ),
          ]),
        ),
      ),
    );
  }
}

// ===================================================================
// Rows pages (Anime, New & Hot): same look as the home screen
// ===================================================================

class _RowsPage extends StatelessWidget {
  final String title;
  final List<(String, String, Future<List<MetaItem>> Function())> rows; // title, type, load
  final List<Widget> extra;
  final bool needsTmdb;
  const _RowsPage({required this.title, required this.rows, this.extra = const [], this.needsTmdb = false});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBg,
      body: AmbientBackground(
        child: ListView(padding: const EdgeInsets.only(bottom: 60), children: [
          _PageHeader(title: title),
          if (needsTmdb)
            FutureBuilder<bool>(
              future: Tmdb.instance.hasKey(),
              builder: (context, k) => k.data != false
                  ? const SizedBox()
                  : Padding(
                      padding: rowPadding(context, 30),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text(
                          'هذا القسم يحتاج مفتاح TMDB في هذا الجهاز.\n'
                          'أضفه من الإعدادات ← الإضافات، أو اربط المزامنة وينتقل من التلفزيون تلقائيًا.',
                          style: TextStyle(fontSize: 17, height: 1.7, color: Colors.white70),
                        ),
                        const SizedBox(height: 16),
                        PillButton(
                          autofocus: true,
                          primary: true,
                          icon: Icons.settings_rounded,
                          label: 'افتح الإعدادات',
                          onTap: () => Navigator.of(context, rootNavigator: true)
                              .push(MaterialPageRoute(builder: (_) => const SettingsPage())),
                        ),
                      ]),
                    ),
            ),
          ...extra,
          for (var i = 0; i < rows.length; i++)
            FutureRow(rows[i].$1, rows[i].$2, rows[i].$3, first: i == 0 && extra.isEmpty),
        ]),
      ),
    );
  }
}

class FutureRow extends StatefulWidget {
  final String title, type;
  final Future<List<MetaItem>> Function() load;
  final bool first;
  const FutureRow(this.title, this.type, this.load, {super.key, this.first = false});
  @override
  State<FutureRow> createState() => FutureRowState();
}

class FutureRowState extends State<FutureRow> {
  late final Future<List<MetaItem>> _items = widget.load();

  @override
  Widget build(BuildContext context) => FutureBuilder<List<MetaItem>>(
        future: _items,
        builder: (context, snap) {
          final items = snap.data ?? const [];
          if (snap.connectionState == ConnectionState.done && items.isEmpty) return const SizedBox();
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            RowTitle(widget.title),
            if (items.isEmpty)
              const SizedBox(height: 312, child: Center(child: CircularProgressIndicator(color: kAccent)))
            else
              PosterRow(
                count: items.length,
                builder: (i) => posterFor(context, items[i], widget.type, autofocus: widget.first && i == 0),
              ),
          ]);
        },
      );
}

class _PageHeader extends StatelessWidget {
  final String title;
  const _PageHeader({required this.title});
  @override
  Widget build(BuildContext context) => Padding(
        padding: rowPadding(context, 0).copyWith(top: 24, bottom: 4),
        child: Row(children: [
          const BackArrow(),
          Text(title, style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900)),
        ]),
      );
}

class AnimePage extends StatelessWidget {
  const AnimePage({super.key});

  static String _label(CatalogDef c) {
    final id = c.id.toLowerCase();
    if (id.contains('trending')) return 'الرائج الآن';
    if (id.contains('airing')) return 'يُعرض هذا الموسم';
    if (id.contains('popular')) return 'الأكثر شعبية';
    if (id.contains('rating')) return 'الأعلى تقييمًا';
    return c.name;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<(Addon, CatalogDef)>>(
        future: Stremio.instance.animeCatalogs(),
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Scaffold(
              backgroundColor: kBg,
              body: Center(child: CircularProgressIndicator(color: kAccent)),
            );
          }
          final kitsu = snap.data ?? const [];
          return _RowsPage(title: 'أنمي', rows: [
            for (final r in kitsu) (_label(r.$2), 'anime', () => Stremio.instance.catalog(r.$1, r.$2)),
            (
              'أشهر المسلسلات',
              'series',
              () => Tmdb.instance.list('tv', '/discover/tv',
                  {'with_genres': '16', 'with_original_language': 'ja', 'sort_by': 'popularity.desc'})
            ),
            (
              'أفلام أنمي',
              'movie',
              () => Tmdb.instance.list('movie', '/discover/movie',
                  {'with_genres': '16', 'with_original_language': 'ja', 'sort_by': 'popularity.desc'})
            ),
          ]);
        },
      );
}

class NewHotPage extends StatelessWidget {
  const NewHotPage({super.key});

  @override
  Widget build(BuildContext context) => _RowsPage(
        title: 'جديد ورائج',
        needsTmdb: true,
        extra: const [_NewEpisodesRow()],
        rows: [
          ('الرائج هذا الأسبوع', 'movie', _Lists.trending),
          ('في السينما الآن', 'movie', () => Tmdb.instance.list('movie', '/movie/now_playing', {'region': 'SA'})),
          ('قادم قريبًا', 'movie', () => Tmdb.instance.list('movie', '/movie/upcoming')),
          ('مسلسلات تُعرض الآن', 'series', () => Tmdb.instance.list('tv', '/tv/on_the_air')),
          if (Trakt.instance.user.value != null) ('مقترحة لك', 'movie', Trakt.instance.recommendations),
        ],
      );
}

class _NewEpisodesRow extends StatefulWidget {
  const _NewEpisodesRow();
  @override
  State<_NewEpisodesRow> createState() => _NewEpisodesRowState();
}

class _NewEpisodesRowState extends State<_NewEpisodesRow> {
  late final Future<List<NewEpisode>> _f = NewEpisodes.find();

  @override
  Widget build(BuildContext context) => FutureBuilder<List<NewEpisode>>(
        future: _f,
        builder: (context, snap) {
          final list = snap.data ?? const [];
          if (list.isEmpty) return const SizedBox();
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const RowTitle('حلقات جديدة من اللي تتابعه'),
            SizedBox(
              height: 200,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                padding: rowPadding(context, 14),
                itemCount: list.length,
                separatorBuilder: (_, __) => const SizedBox(width: 20),
                itemBuilder: (_, i) => LandscapeCard(
                  autofocus: i == 0,
                  image: list[i].episode.thumbnail ?? list[i].show.background,
                  title: list[i].show.name,
                  subtitle: 'جديد · ${Playback.label(list[i].episode) ?? ''}',
                  onTap: () => Playback.start(context, list[i].show, list[i].show.type, list[i].episode),
                ),
              ),
            ),
          ]);
        },
      );
}

// ===================================================================
// Categories: big colourful tiles (platforms, languages, genres, lists)
// ===================================================================

class CategoriesPage extends StatelessWidget {
  const CategoriesPage({super.key});

  static const _palette = [
    [0xFF0EA5E9, 0xFF1E3A8A],
    [0xFFF43F5E, 0xFF7F1D1D],
    [0xFFA855F7, 0xFF3B0764],
    [0xFF10B981, 0xFF064E3B],
    [0xFFF59E0B, 0xFF78350F],
    [0xFF6366F1, 0xFF1E1B4B],
    [0xFFEC4899, 0xFF500724],
    [0xFF14B8A6, 0xFF134E4A],
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBg,
      body: AmbientBackground(
        child: FutureBuilder<List<Object>>(
          future: Future.wait<Object>([Stremio.instance.homeCatalogs(), Tmdb.instance.hasKey()]),
          builder: (context, snap) {
            if (!snap.hasData) return const Center(child: CircularProgressIndicator(color: kAccent));
            final home = snap.data![0] as List<(Addon, CatalogDef)>;
            final tmdb = snap.data![1] as bool;
            final movieTop = home.where((r) => r.$2.type == 'movie').firstOrNull;
            final seriesTop = home.where((r) => r.$2.type == 'series').firstOrNull;
            var n = 0;
            var first = true;
            Widget tile(String label, VoidCallback onTap, {int? color, IconData? icon}) {
              final c = _palette[n++ % _palette.length];
              final af = first;
              first = false;
              return _CategoryTile(
                label: label,
                icon: icon,
                colors: color != null ? [color, 0xFF0B0F18] : c,
                autofocus: af,
                onTap: onTap,
              );
            }

            void open(String title, String type, Future<List<MetaItem>> Function() load) =>
                Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => CollectionPage(title: title, type: type, load: load)));

            return ListView(padding: const EdgeInsets.only(bottom: 60), children: [
              const _PageHeader(title: 'التصنيفات'),
              if (tmdb) ...[
                const RowTitle('المنصات'),
                _TileWrap([
                  for (final (name, ids, color) in _Lists.platforms)
                    tile(name, () => open(name, 'movie', () => _Lists.platform(ids)), color: color),
                ]),
                const RowTitle('حسب اللغة'),
                _TileWrap([
                  for (final (name, code, word) in _Lists.languages)
                    tile(
                        name,
                        () => open(
                            'أعمال باللغة $word',
                            'movie',
                            () => _Lists.both({
                                  'with_original_language': code,
                                  'sort_by': 'popularity.desc',
                                  'vote_count.gte': '30',
                                  if (code == 'ja') 'without_genres': '16',
                                })),
                        icon: Icons.translate_rounded),
                ]),
                const RowTitle('مختارات'),
                _TileWrap([
                  tile(
                      'الأعلى تقييمًا',
                      () => open(
                          'الأعلى تقييمًا',
                          'movie',
                          () => _Lists.both({'sort_by': 'vote_average.desc', 'vote_count.gte': '5000'},
                              tvQ: {'sort_by': 'vote_average.desc', 'vote_count.gte': '2000'})),
                      icon: Icons.workspace_premium_rounded),
                  tile(
                      'للأطفال والعائلة',
                      () => open(
                          'للأطفال والعائلة',
                          'movie',
                          () => _Lists.both({
                                'with_genres': '10751',
                                'certification_country': 'US',
                                'certification.lte': 'PG',
                                'sort_by': 'popularity.desc',
                              }, tvQ: {'with_genres': '10762', 'sort_by': 'popularity.desc'})),
                      icon: Icons.child_care_rounded),
                  if (Trakt.instance.user.value != null) ...[
                    tile('مقترحة لك', () => open('مقترحة لك', 'movie', Trakt.instance.recommendations),
                        icon: Icons.auto_awesome_rounded),
                    tile('قائمة Trakt', () => open('قائمة المشاهدة', 'movie', Trakt.instance.watchlist),
                        icon: Icons.bookmark_added_rounded),
                  ],
                ]),
              ],
              for (final (label, top) in [('أفلام', movieTop), ('مسلسلات', seriesTop)])
                if (top != null) ...[
                  RowTitle('$label حسب النوع'),
                  _TileWrap([
                    for (final g in top.$2.genres)
                      tile(genreLabel(g), () => open('$label · ${genreLabel(g)}', top.$2.type,
                          () => Stremio.instance.catalog(top.$1, top.$2, genre: g))),
                  ]),
                ],
              FutureBuilder<List<(int, String, int, bool)>>(
                future: MdbLists.instance.lists(),
                builder: (_, l) {
                  final lists = l.data ?? const [];
                  if (lists.isEmpty) return const SizedBox();
                  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const RowTitle('قوائم MDBList'),
                    _TileWrap([
                      for (final (id, name, _, mine) in lists)
                        tile(name, () => open(name, 'movie', () => MdbLists.instance.items(id)),
                            icon: mine ? Icons.bookmark_rounded : Icons.public_rounded),
                    ]),
                  ]);
                },
              ),
            ]);
          },
        ),
      ),
    );
  }
}

class _TileWrap extends StatelessWidget {
  final List<Widget> children;
  const _TileWrap(this.children);
  @override
  Widget build(BuildContext context) => Padding(
        padding: rowPadding(context, 12),
        child: Wrap(spacing: 18, runSpacing: 18, children: children),
      );
}

class _CategoryTile extends StatelessWidget {
  final String label;
  final IconData? icon;
  final List<int> colors;
  final bool autofocus;
  final VoidCallback onTap;
  const _CategoryTile({
    required this.label,
    required this.colors,
    required this.onTap,
    this.icon,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) => TvFocusable(
        autofocus: autofocus,
        focusScale: 1.08,
        radius: const BorderRadius.all(Radius.circular(18)),
        onTap: onTap,
        child: Container(
          width: 230,
          height: 120,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [Color(colors[0]), Color(colors[1])],
            ),
          ),
          child: Stack(children: [
            if (icon != null)
              Positioned(
                left: -10,
                bottom: -14,
                child: Icon(icon, size: 90, color: Colors.white.withValues(alpha: 0.14)),
              ),
            Positioned(
              right: 16,
              bottom: 14,
              left: 16,
              child: Text(label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    height: 1.2,
                    shadows: [Shadow(color: Colors.black45, blurRadius: 8)],
                  )),
            ),
          ]),
        ),
      );
}

// ===================================================================
// Arabic / Turkish content pages
// ===================================================================

class LanguagePage extends StatelessWidget {
  final String code;
  final String title;
  const LanguagePage({super.key, required this.code, required this.title});
  const LanguagePage.arabic({super.key})
      : code = 'ar',
        title = 'عربي';
  const LanguagePage.turkish({super.key})
      : code = 'tr',
        title = 'تركي';

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now().toIso8601String().substring(0, 10);
    Future<List<MetaItem>> tv(Map<String, String> q) =>
        Tmdb.instance.list('tv', '/discover/tv', {'with_original_language': code, ...q});
    Future<List<MetaItem>> mv(Map<String, String> q) =>
        Tmdb.instance.list('movie', '/discover/movie', {'with_original_language': code, ...q});
    return _RowsPage(title: title, needsTmdb: true, rows: [
      ('مسلسلات رائجة', 'series', () => tv({'sort_by': 'popularity.desc'})),
      ('أفلام رائجة', 'movie', () => mv({'sort_by': 'popularity.desc'})),
      (
        'مسلسلات جديدة',
        'series',
        () => tv({'sort_by': 'first_air_date.desc', 'first_air_date.lte': today, 'vote_count.gte': '3'})
      ),
      (
        'أفلام جديدة',
        'movie',
        () => mv({'sort_by': 'primary_release_date.desc', 'primary_release_date.lte': today, 'vote_count.gte': '3'})
      ),
      ('الأعلى تقييمًا · مسلسلات', 'series', () => tv({'sort_by': 'vote_average.desc', 'vote_count.gte': '80'})),
      ('الأعلى تقييمًا · أفلام', 'movie', () => mv({'sort_by': 'vote_average.desc', 'vote_count.gte': '80'})),
      ('كوميدي', 'series', () => tv({'with_genres': '35', 'sort_by': 'popularity.desc'})),
      ('دراما', 'series', () => tv({'with_genres': '18', 'sort_by': 'popularity.desc'})),
    ]);
  }
}
