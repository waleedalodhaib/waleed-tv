import 'dart:async';

import 'package:flutter/material.dart';

import '../api/models.dart';
import '../api/stremio.dart';
import '../api/torbox.dart';
import '../data/favorites_store.dart';
import '../data/progress_store.dart';
import '../data/updater.dart';
import 'details_page.dart';
import 'playback.dart';
import 'search_page.dart';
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
    WidgetsBinding.instance.addPostFrameCallback((_) => _firstRunChecks());
  }

  Future<void> _firstRunChecks() async {
    if (!await TorBox.instance.hasKey()) {
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsPage()));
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
            Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsPage())),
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
      body: AmbientBackground(
        child: FutureBuilder<List<(Addon, CatalogDef)>>(
          future: _catalogs,
          builder: (context, snap) {
            final rows = snap.data ?? const [];
            return ListView(
              padding: const EdgeInsets.only(bottom: 60),
              children: [
                FutureBuilder<List<MetaItem>>(
                  future: _featured,
                  builder: (_, f) => _Hero(
                    items: f.data ?? const [],
                    autofocus: _continue.isEmpty,
                    onDetails: (m) => _open(m.type, m.id),
                    onSearch: () async {
                      await Navigator.of(context)
                          .push(MaterialPageRoute(builder: (_) => const SearchPage()));
                      _loadContinue();
                    },
                    onSettings: () => Navigator.of(context)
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
                      padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 14),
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
                        );
                      },
                    ),
                  ),
                ],
                if (_favs.isNotEmpty) ...[
                  const RowTitle('مفضلتي'),
                  _PosterRow(
                    count: _favs.length,
                    builder: (i) {
                      final f = _favs[i];
                      return PosterCard(
                        id: f.id,
                        poster: f.poster,
                        title: f.name,
                        onTap: () => _open(f.type, f.id),
                      );
                    },
                  ),
                ],
                if (snap.connectionState != ConnectionState.done)
                  const Padding(
                    padding: EdgeInsets.all(60),
                    child: Center(child: CircularProgressIndicator(color: kAccent)),
                  ),
                for (final r in rows)
                  _CatalogRow(
                    addon: r.$1,
                    catalog: r.$2,
                    title: _catalogTitle(r.$2),
                    onOpen: _open,
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

// ---------------- hero ----------------

class _Hero extends StatefulWidget {
  final List<MetaItem> items;
  final bool autofocus;
  final void Function(MetaItem) onDetails;
  final VoidCallback onSearch;
  final VoidCallback onSettings;

  const _Hero({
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

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 9), (_) {
      if (!mounted || widget.items.length < 2) return;
      setState(() => _i = (_i + 1) % widget.items.length);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final h = (MediaQuery.of(context).size.height * 0.72).clamp(380.0, 720.0);
    final m = widget.items.isEmpty ? null : widget.items[_i % widget.items.length];
    return SizedBox(
      height: h,
      child: Stack(fit: StackFit.expand, children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 900),
          child: m == null
              ? const SizedBox.expand()
              : SizedBox.expand(
                  key: ValueKey(m.id),
                  child: NetImage(m.background, alignment: Alignment.topCenter),
                ),
        ),
        // Readability gradients.
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.centerRight,
              end: Alignment.centerLeft,
              colors: [Color(0xF20B0A0F), Color(0x660B0A0F), Colors.transparent],
              stops: [0, 0.45, 0.8],
            ),
          ),
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x990B0A0F), Colors.transparent, Colors.transparent, kBg],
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
                const Text('Waleed',
                    style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, letterSpacing: -0.5)),
                const Text(' TV',
                    style: TextStyle(
                        fontSize: 26, fontWeight: FontWeight.w900, color: kAccent, letterSpacing: -0.5)),
                const Spacer(),
                _IconPill(icon: Icons.search, label: 'بحث', onTap: widget.onSearch),
                const SizedBox(width: 12),
                _IconPill(icon: Icons.settings_outlined, label: 'الإعدادات', onTap: widget.onSettings),
              ]),
            ),
          ),
        ),
        // Info
        if (m != null)
          Positioned(
            right: 40,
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
                      child: NetImage(m.logo, fit: BoxFit.contain, alignment: Alignment.centerRight),
                    )
                  else
                    Text(m.name,
                        style: const TextStyle(fontSize: 42, fontWeight: FontWeight.w900, height: 1.1)),
                  const SizedBox(height: 14),
                  Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: RatingRow(id: m.id, imdb: m.imdbRating, scale: 1.25),
                    ),
                    if (m.releaseInfo != null)
                      Text(m.releaseInfo!, style: const TextStyle(color: Colors.white70, fontSize: 15)),
                    if (m.genres.isNotEmpty)
                      Text(m.genres.take(3).join(' · '),
                          style: const TextStyle(color: Colors.white70, fontSize: 15)),
                  ]),
                  const SizedBox(height: 12),
                  Text(m.description ?? '',
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16, height: 1.5, color: Colors.white)),
                  const SizedBox(height: 20),
                  Wrap(spacing: 14, runSpacing: 12, children: [
                    PillButton(
                      autofocus: widget.autofocus,
                      primary: true,
                      icon: Icons.play_arrow_rounded,
                      label: 'شاهد الآن',
                      onTap: () => m.type == 'movie'
                          ? Playback.start(context, m, m.type, null)
                          : widget.onDetails(m),
                    ),
                    PillButton(
                      icon: Icons.info_outline,
                      label: 'التفاصيل',
                      onTap: () => widget.onDetails(m),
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
    );
  }
}

class _IconPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _IconPill({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) => TvFocusable(
        radius: const BorderRadius.all(Radius.circular(30)),
        focusScale: 1.06,
        onTap: onTap,
        child: Container(
          color: Colors.black.withValues(alpha: 0.35),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 20),
            const SizedBox(width: 8),
            Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
          ]),
        ),
      );
}

// ---------------- rows ----------------

class _PosterRow extends StatelessWidget {
  final int count;
  final Widget Function(int) builder;
  const _PosterRow({required this.count, required this.builder});

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 312,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 16),
          itemCount: count,
          separatorBuilder: (_, __) => const SizedBox(width: 20),
          itemBuilder: (_, i) => builder(i),
        ),
      );
}

class _CatalogRow extends StatefulWidget {
  final Addon addon;
  final CatalogDef catalog;
  final String title;
  final void Function(String type, String id) onOpen;

  const _CatalogRow({
    required this.addon,
    required this.catalog,
    required this.title,
    required this.onOpen,
  });

  @override
  State<_CatalogRow> createState() => _CatalogRowState();
}

class _CatalogRowState extends State<_CatalogRow> {
  late final Future<List<MetaItem>> _items = Stremio.instance.catalog(widget.addon, widget.catalog);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<MetaItem>>(
      future: _items,
      builder: (context, snap) {
        final items = snap.data ?? const [];
        if (snap.connectionState == ConnectionState.done && items.isEmpty) {
          return const SizedBox.shrink();
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RowTitle(widget.title),
            items.isEmpty
                ? const SizedBox(
                    height: 312, child: Center(child: CircularProgressIndicator(color: kAccent)))
                : _PosterRow(
                    count: items.length,
                    builder: (i) {
                      final m = items[i];
                      return PosterCard(
                        id: m.id,
                        imdbRating: m.imdbRating,
                        backdrop: m.background,
                        poster: m.poster,
                        title: m.name,
                        subtitle: [
                          if (m.releaseInfo != null) m.releaseInfo!,
                          if (m.genres.isNotEmpty) m.genres.first,
                        ].join(' · '),
                        onTap: () =>
                            widget.onOpen(m.type.isEmpty ? widget.catalog.type : m.type, m.id),
                      );
                    },
                  ),
          ],
        );
      },
    );
  }
}
