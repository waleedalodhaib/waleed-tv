import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/models.dart';
import '../api/stremio.dart';
import '../api/torbox.dart';
import '../data/favorites_store.dart';
import '../data/progress_store.dart';
import '../data/updater.dart';
import 'details_page.dart';
import 'playback.dart';
import 'browse_page.dart';
import 'item_menu.dart';
import 'rows.dart';
import 'side_menu.dart';
import '../api/translate.dart';
import 'search_page.dart';
import 'trailer_page.dart';
import '../api/trailer.dart';
import '../api/tmdb.dart';
import '../api/new_episodes.dart';
import '../data/profiles.dart';
import '../data/sync_service.dart';
import 'profiles_page.dart';
import '../data/settings_store.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'settings_page.dart';
import 'widgets.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late Future<List<(Addon, CatalogDef)>> _catalogs;
  List<Progress> _continue = const [];
  List<FavItem> _favs = const [];
  Future<List<MetaItem>>? _featured;
  Future<List<NewEpisode>> _newEps = NewEpisodes.find();

  @override
  void initState() {
    super.initState();
    _catalogs = Stremio.instance.homeCatalogs();
    _featured = _catalogs.then((rows) async {
      if (rows.isEmpty) return <MetaItem>[];
      final items = await Stremio.instance.catalog(rows.first.$1, rows.first.$2);
      return items.where((m) => m.background != null && m.description != null).take(8).toList();
    });
    _loadContinue();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (Profiles.instance.list.length > 1) await ProfilesPage.open(context);
      _firstRunChecks();
    });
    Profiles.instance.current.addListener(_refreshAll);
    SyncService.instance.changed.addListener(_refreshAll);
  }

  void _refreshAll() {
    if (!mounted) return;
    _loadContinue();
    setState(() => _newEps = NewEpisodes.find());
  }

  @override
  void dispose() {
    Profiles.instance.current.removeListener(_refreshAll);
    SyncService.instance.changed.removeListener(_refreshAll);
    super.dispose();
  }

  Future<void> _firstRunChecks() async {
    // Home always opens first; without a TorBox key, a gentle hint instead.
    if (!await TorBox.instance.hasKey()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        duration: const Duration(seconds: 8),
        content: const Text('عشان تطلع الروابط: أضف مفتاح TorBox أو اربط المزامنة'),
        action: SnackBarAction(
          label: 'الإعدادات',
          onPressed: () =>
              Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(builder: (_) => const SettingsPage())),
        ),
      ));
      return;
    }
    final n = await Updater.newerBuild();
    if (n == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 8),
      content: Text('فيه نسخة جديدة ($n)'),
      action: SnackBarAction(
        label: 'حدّث',
        onPressed: () =>
            Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(builder: (_) => const SettingsPage())),
      ),
    ));
  }

  Future<void> _loadContinue() async {
    final c = await ProgressStore.instance.continueWatching();
    final f = await FavoritesStore.instance.all();
    if (mounted) {
      setState(() {
        _continue = c;
        _favs = f;
      });
    }
  }

  Future<void> _open(String type, String id) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => DetailsPage(type: type, id: id),
    ));
    _loadContinue();
  }

  String _typeLabel(String t) => switch (t) {
        'movie' => 'أفلام',
        'series' => 'مسلسلات',
        'anime' => 'أنمي',
        _ => t,
      };

  String _catalogTitle(CatalogDef c) {
    final n = c.name.toLowerCase();
    final what = _typeLabel(c.type);
    if (n == 'popular' || n.contains('top')) return 'الأكثر شهرة · $what';
    if (n.contains('featured')) return 'مختارات · $what';
    if (n.contains('new')) return 'جديد · $what';
    return '${c.name} · $what';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBg,
      extendBody: true,
      body: Focus(
        onKeyEvent: _edgeKey,
        child: AmbientBackground(
        safe: false, // banner art runs edge to edge; content is inset below
        child: FutureBuilder<List<(Addon, CatalogDef)>>(
          future: _catalogs,
          builder: (context, snap) {
            final rows = snap.data ?? const [];
            return ListView(
              padding: EdgeInsets.only(bottom: Platform.isIOS ? 120 : 60),
              children: [
                FutureBuilder<List<MetaItem>>(
                  future: _featured,
                  builder: (_, f) => _Hero(
                    onPage: (page) async {
                      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
                      _loadContinue();
                    },
                    items: f.data ?? const [],
                    autofocus: _continue.isEmpty,
                    onDetails: (m) => _open(m.type, m.id),
                    onSearch: () async {
                      await Navigator.of(context)
                          .push(MaterialPageRoute(builder: (_) => const SearchPage()));
                      _loadContinue();
                    },
                    onSettings: () => Navigator.of(context, rootNavigator: true)
                        .push(MaterialPageRoute(builder: (_) => const SettingsPage())),
                  ),
                ),
                if (_continue.isNotEmpty) ...[
                  const RowTitle('أكمل المشاهدة'),
                  SizedBox(
                    height: 200,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      clipBehavior: Clip.none,
                      padding: rowPadding(context, 14),
                      itemCount: _continue.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 20),
                      itemBuilder: (_, i) {
                        final p = _continue[i];
                        return LandscapeCard(
                          autofocus: i == 0,
                          image: p.background ?? p.poster,
                          title: p.name,
                          subtitle: p.episodeLabel,
                          progress: p.fraction,
                          onTap: () => _open(p.type, p.metaId),
                          onLongPress: () => showItemMenu(
                            context,
                            ItemRef(p.metaId, p.type, p.name,
                                poster: p.poster, background: p.background),
                            onChanged: _loadContinue,
                          ),
                        );
                      },
                    ),
                  ),
                ],
                FutureBuilder<List<NewEpisode>>(
                  future: _newEps,
                  builder: (_, ne) {
                    final list = ne.data ?? const [];
                    if (list.isEmpty) return const SizedBox();
                    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const RowTitle('حلقات جديدة'),
                      SizedBox(
                        height: 200,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          clipBehavior: Clip.none,
                          padding: rowPadding(context, 14),
                          itemCount: list.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 20),
                          itemBuilder: (_, i) {
                            final n = list[i];
                            return LandscapeCard(
                              image: n.episode.thumbnail ?? n.show.background,
                              title: n.show.name,
                              subtitle: 'جديد · ${Playback.label(n.episode) ?? ''}',
                              onTap: () async {
                                await Playback.start(context, n.show, n.show.type, n.episode);
                                _loadContinue();
                                setState(() => _newEps = NewEpisodes.find());
                              },
                            );
                          },
                        ),
                      ),
                    ]);
                  },
                ),
                if (_favs.isNotEmpty) ...[
                  const RowTitle('مفضلتي'),
                  PosterRow(
                    count: _favs.length,
                    builder: (i) {
                      final f = _favs[i];
                      return PosterCard(
                        id: f.id,
                        poster: f.poster,
                        title: f.name,
                        onTap: () => _open(f.type, f.id),
                        onLongPress: () => showItemMenu(
                          context,
                          ItemRef(f.id, f.type, f.name, poster: f.poster),
                          onChanged: _loadContinue,
                        ),
                      );
                    },
                  ),
                ],
                if (snap.connectionState != ConnectionState.done)
                  const Padding(
                    padding: EdgeInsets.all(60),
                    child: Center(child: CircularProgressIndicator(color: kAccent)),
                  ),
                if (!Profiles.instance.current.value.kids) _SmartRows(lastWatched: _continue.firstOrNull),
                if (Profiles.instance.current.value.kids)
                  for (final r in rows)
                    for (final g in const ['Animation', 'Family'])
                      if (r.$2.genres.contains(g) && r.$2.id == 'top')
                        CatalogRow(
                          addon: r.$1,
                          catalog: r.$2,
                          genre: g,
                          title: '${genreLabel(g)} · ${_typeLabel(r.$2.type)}',
                          onChanged: _loadContinue,
                        ),
                if (rows.isNotEmpty && !Profiles.instance.current.value.kids)
                  Top10Row(
                    addon: rows.first.$1,
                    catalog: rows.first.$2,
                    title: 'أفضل 10 اليوم · ${_typeLabel(rows.first.$2.type)}',
                    onChanged: _loadContinue,
                  ),
                for (final r in Profiles.instance.current.value.kids ? const <(Addon, CatalogDef)>[] : rows)
                  CatalogRow(
                    addon: r.$1,
                    catalog: r.$2,
                    title: _catalogTitle(r.$2),
                    onChanged: _loadContinue,
                  ),
              ],
            );
          },
        ),
      ),
      ),
    );
  }

  // Pressing → past the right edge (the start of every row) opens the lists menu.
  KeyEventResult _edgeKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.arrowRight) {
      return KeyEventResult.ignored;
    }
    final f = FocusManager.instance.primaryFocus;
    if (f != null && f.focusInDirection(TraversalDirection.right)) return KeyEventResult.handled;
    showSideMenu(context).then((_) => _loadContinue());
    return KeyEventResult.handled;
  }
}

// ---------------- hero ----------------

class _Hero extends StatefulWidget {
  final List<MetaItem> items;
  final bool autofocus;
  final void Function(MetaItem) onDetails;
  final VoidCallback onSearch;
  final VoidCallback onSettings;
  final void Function(Widget page) onPage;

  const _Hero({
    required this.onPage,
    required this.items,
    required this.autofocus,
    required this.onDetails,
    required this.onSearch,
    required this.onSettings,
  });

  @override
  State<_Hero> createState() => _HeroState();
}

class _HeroState extends State<_Hero> {
  int _i = 0;
  Timer? _timer;
  final _playNode = FocusNode();
  final _navNode = FocusNode();

  // Down from the top bar lands on the hero's main button (not the rows below);
  // up from the hero buttons goes back to the top bar.
  KeyEventResult _navKey(KeyEvent e) {
    if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.arrowDown && widget.items.isNotEmpty) {
      _playNode.requestFocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  KeyEventResult _heroKey(KeyEvent e) {
    if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.arrowUp) {
      _navNode.requestFocus();
      return KeyEventResult.handled;
    }
    if (e is KeyDownEvent &&
        (e.logicalKey == LogicalKeyboardKey.arrowLeft || e.logicalKey == LogicalKeyboardKey.arrowRight)) {
      final left = e.logicalKey == LogicalKeyboardKey.arrowLeft;
      final f = FocusManager.instance.primaryFocus;
      if (f != null && f.focusInDirection(left ? TraversalDirection.left : TraversalDirection.right)) {
        return KeyEventResult.handled;
      }
      // Past the last button: flip the banner (← next, → previous).
      if (left) {
        _flip(1);
        return KeyEventResult.handled;
      }
      if (_i > 0) {
        _flip(-1);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored; // → on the first item opens the side menu
    }
    return KeyEventResult.ignored;
  }

  void _flip(int d) {
    if (widget.items.length < 2) return;
    _stopTrailer();
    _ticks = 0;
    setState(() => _i = (_i + d + widget.items.length) % widget.items.length);
  }

  // Muted background trailer (Netflix-style) while the banner is in use.
  Player? _tp;
  VideoController? _tv;
  bool _trailerOn = false;
  int _ticks = 0;
  bool _trailersPref = true;

  bool _heroFocused() {
    final f = FocusManager.instance.primaryFocus;
    if (f == null || f.context == null) return false;
    return f == _playNode || f.context!.findAncestorStateOfType<_HeroState>() == this;
  }

  Future<void> _startTrailer(MetaItem m) async {
    final l = await Trailers.instance.forTitle(m, maxHeight: 720);
    if (!mounted || l == null || !_heroFocused() || widget.items.isEmpty ||
        widget.items[_i % widget.items.length].id != m.id) {
      return;
    }
    _tp ??= Player();
    _tv ??= VideoController(_tp!);
    await _tp!.setVolume(0);
    await _tp!.open(Media(l.$1));
    if (!mounted) return;
    setState(() => _trailerOn = true);
  }

  void _stopTrailer() {
    if (_tp != null) _tp!.stop();
    if (_trailerOn && mounted) setState(() => _trailerOn = false);
  }

  @override
  void initState() {
    super.initState();
    SettingsStore.instance.heroTrailers().then((v) => _trailersPref = v);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      // Only work while the banner is in use, so nothing heavy runs while browsing rows.
      if (!mounted || widget.items.isEmpty) return;
      if (!_heroFocused()) {
        _ticks = 0;
        _stopTrailer();
        return;
      }
      _ticks++;
      final m = widget.items[_i % widget.items.length];
      if (_ticks == 3 && _trailersPref && !_trailerOn) _startTrailer(m);
      if (_trailerOn) {
        if (_tp!.state.completed) {
          _stopTrailer();
          _ticks = 9;
        }
        return;
      }
      if (_ticks >= 12 && widget.items.length > 1) {
        _ticks = 0;
        setState(() => _i = (_i + 1) % widget.items.length);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _tp?.dispose();
    _playNode.dispose();
    _navNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final h = (MediaQuery.of(context).size.height * 0.72).clamp(380.0, 720.0);
    final m = widget.items.isEmpty ? null : widget.items[_i % widget.items.length];
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v.abs() < 250) return;
        _flip(v > 0 ? 1 : -1); // RTL: swipe right shows the next one
      },
      child: SizedBox(
      height: h,
      child: Stack(fit: StackFit.expand, children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 400),
          child: m == null
              ? const SizedBox.expand()
              : SizedBox.expand(
                  key: ValueKey(m.id),
                  child: NetImage(m.background, alignment: Alignment.topCenter, cacheWidth: 1280),
                ),
        ),
        if (_tv != null)
          AnimatedOpacity(
            opacity: _trailerOn ? 1 : 0,
            duration: const Duration(milliseconds: 800),
            child: IgnorePointer(
              child: Video(controller: _tv!, controls: NoVideoControls, fit: BoxFit.cover),
            ),
          ),
        // Readability gradients.
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.centerRight,
              end: Alignment.centerLeft,
              colors: [Color(0xF2080B12), Color(0x66080B12), Colors.transparent],
              stops: [0, 0.45, 0.8],
            ),
          ),
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x99080B12), Colors.transparent, Colors.transparent, kBg],
              stops: [0, 0.2, 0.7, 1],
            ),
          ),
        ),
        // Top bar
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(40, 18, 40, 0),
              child: Row(children: [
                TvFocusable(
                  focusNode: _navNode,
                  onKey: _navKey,
                  radius: const BorderRadius.all(Radius.circular(30)),
                  focusScale: 1.1,
                  onTap: () => showSideMenu(context),
                  child: Container(
                    color: Colors.black.withValues(alpha: 0.35),
                    padding: const EdgeInsets.all(9),
                    child: const Icon(Icons.menu_rounded, size: 26),
                  ),
                ),
                const SizedBox(width: 16),
                ...[
                  const Text('Waleed',
                      style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, letterSpacing: -0.5)),
                  const Text(' TV',
                      style: TextStyle(
                          fontSize: 26, fontWeight: FontWeight.w900, color: kAccent, letterSpacing: -0.5)),
                ],
              ]),
            ),
          ),
        ),
        // iPhone: quick sections under the logo (Netflix / Shahid mobile style)
        if (Platform.isIOS)
          Positioned(
            top: MediaQuery.viewPaddingOf(context).top + 70,
            left: 0,
            right: 0,
            child: SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(horizontal: 20 + MediaQuery.viewPaddingOf(context).right),
                children: [
                  for (final (label, page) in <(String, Widget)>[
                    ('مسلسلات', const BrowsePage(type: 'series')),
                    ('أفلام', const BrowsePage(type: 'movie')),
                    ('عربي', const LanguagePage.arabic()),
                    ('تركي', const LanguagePage.turkish()),
                    ('أنمي', const AnimePage()),
                    ('التصنيفات', const CategoriesPage()),
                  ])
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: GestureDetector(
                        onTap: () => widget.onPage(page),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.35),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
                          ),
                          child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        // Info
        if (m != null)
          Positioned(
            right: 40 + MediaQuery.viewPaddingOf(context).right,
            left: MediaQuery.of(context).size.width * 0.38,
            bottom: 40,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 600),
              child: Column(
                key: ValueKey(m.id),
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (m.logo != null)
                    SizedBox(
                      height: 110,
                      width: 420,
                      child: NetImage(m.logo, fit: BoxFit.contain, alignment: Alignment.centerRight, cacheWidth: 600),
                    )
                  else
                    Text(m.name,
                        style: const TextStyle(fontSize: 42, fontWeight: FontWeight.w900, height: 1.1)),
                  const SizedBox(height: 14),
                  Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: RatingRow(id: m.id, imdb: m.imdbRating, scale: 1.25, anime: m.genres.contains('Animation')),
                    ),
                    if (m.releaseInfo != null)
                      Text(m.releaseInfo!, style: const TextStyle(color: Colors.white70, fontSize: 15)),
                    if (m.genres.isNotEmpty)
                      Text(m.genres.take(3).join(' · '),
                          style: const TextStyle(color: Colors.white70, fontSize: 15)),
                  ]),
                  const SizedBox(height: 12),
                  FutureBuilder<String>(
                    future: Translate.instance.describe(english: m.description, imdbId: m.id, type: m.type),
                    builder: (_, t) => Text(t.data ?? m.description ?? '',
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 16, height: 1.5, color: Colors.white)),
                  ),
                  const SizedBox(height: 20),
                  Wrap(spacing: 14, runSpacing: 12, children: [
                    PillButton(
                      autofocus: widget.autofocus,
                      focusNode: _playNode,
                      onKey: _heroKey,
                      primary: true,
                      icon: Icons.play_arrow_rounded,
                      label: 'شاهد الآن',
                      onTap: () => m.type == 'movie'
                          ? Playback.start(context, m, m.type, null)
                          : widget.onDetails(m),
                    ),
                    PillButton(
                      onKey: _heroKey,
                      icon: Icons.info_outline,
                      label: 'التفاصيل',
                      onTap: () => widget.onDetails(m),
                    ),
                    PillButton(
                      onKey: _heroKey,
                      icon: Icons.movie_outlined,
                      label: 'الإعلان',
                      onTap: () {
                        _stopTrailer();
                        TrailerPage.open(context, m);
                      },
                    ),
                  ]),
                  const SizedBox(height: 18),
                  Row(children: [
                    for (var k = 0; k < widget.items.length; k++)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        margin: const EdgeInsets.only(left: 6),
                        width: k == _i ? 26 : 8,
                        height: 6,
                        decoration: BoxDecoration(
                          color: k == _i ? kAccent : Colors.white30,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                  ]),
                ],
              ),
            ),
          ),
      ]),
      ),
    );
  }
}

class _IconPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final KeyEventResult Function(KeyEvent e)? onKey;
  const _IconPill({required this.icon, required this.label, required this.onTap, this.onKey});

  @override
  Widget build(BuildContext context) => TvFocusable(
        onKey: onKey,
        radius: const BorderRadius.all(Radius.circular(30)),
        focusScale: 1.06,
        onTap: onTap,
        child: Container(
          color: Colors.black.withValues(alpha: 0.35),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 20),
            if (MediaQuery.sizeOf(context).width > 700)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 8),
                child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
          ]),
        ),
      );
}


class _NavText extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  final FocusNode? focusNode;
  final KeyEventResult Function(KeyEvent e)? onKey;
  const _NavText(this.label, this.onTap, {this.focusNode, this.onKey});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: TvFocusable(
          focusNode: focusNode,
          onKey: onKey,
          radius: const BorderRadius.all(Radius.circular(24)),
          focusScale: 1.06,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Text(label, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
          ),
        ),
      );
}


/// iPhone/iPad bottom bar (Netflix / Shahid mobile style).
class _PhoneTabBar extends StatelessWidget {
  final VoidCallback onChanged;
  const _PhoneTabBar({required this.onChanged});

  @override
  Widget build(BuildContext context) {
    Future<void> go(Widget page) async {
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
      onChanged();
    }

    final items = <(IconData, String, VoidCallback)>[
      (Icons.home_rounded, 'الرئيسية', () {}),
      (Icons.local_fire_department_rounded, 'جديد ورائج', () => go(const NewHotPage())),
      (Icons.search_rounded, 'بحث', () => go(const SearchPage())),
      (Icons.bookmark_rounded, 'قائمتي', () => go(const MyListPage())),
      (Icons.menu_rounded, 'المزيد', () => showSideMenu(context).then((_) => onChanged())),
    ];
    return Container(
      padding: EdgeInsets.only(top: 8, bottom: 6 + MediaQuery.viewPaddingOf(context).bottom),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [Color(0xF5080B12), Color(0xE6080B12), Color(0x00080B12)],
          stops: [0, 0.6, 1],
        ),
      ),
      child: Row(children: [
        for (var i = 0; i < items.length; i++)
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: items[i].$3,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(items[i].$1, size: 25, color: i == 0 ? Colors.white : Colors.white60),
                  const SizedBox(height: 3),
                  Text(items[i].$2,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: i == 0 ? FontWeight.w800 : FontWeight.w600,
                        color: i == 0 ? Colors.white : Colors.white60,
                      )),
                ]),
              ),
            ),
          ),
      ]),
    );
  }
}


/// Netflix-style personal rows: "because you watched", platforms, Arabic, Turkish.
class _SmartRows extends StatelessWidget {
  final Progress? lastWatched;
  const _SmartRows({this.lastWatched});

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
        future: Tmdb.instance.hasKey(),
        builder: (context, k) {
          if (k.data != true) return const SizedBox();
          final p = lastWatched;
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (p != null && p.metaId.startsWith('tt'))
              FutureRow('لأنك شاهدت ${p.name}', p.type == 'movie' ? 'movie' : 'series',
                  () => Tmdb.instance.recommendations(p.metaId, p.type),
                  key: ValueKey('byw${p.metaId}')),
            FutureRow('الأشهر على Netflix', 'movie', () => platformTitles('8')),
            FutureRow('الأشهر على شاهد', 'movie', () => platformTitles('1715')),
            FutureRow('عربي', 'series', () => languageTitles('ar')),
            FutureRow('تركي', 'series', () => languageTitles('tr')),
          ]);
        },
      );
}
