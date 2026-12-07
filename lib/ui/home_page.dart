import 'package:flutter/material.dart';

import '../api/models.dart';
import '../api/stremio.dart';
import '../data/progress_store.dart';
import '../data/favorites_store.dart';
import 'details_page.dart';
import 'search_page.dart';
import 'settings_page.dart';
import '../api/torbox.dart';
import '../data/updater.dart';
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

  @override
  void initState() {
    super.initState();
    _catalogs = Stremio.instance.homeCatalogs();
    _loadContinue();
    WidgetsBinding.instance.addPostFrameCallback((_) => _firstRunChecks());
  }

  Future<void> _firstRunChecks() async {
    if (!await TorBox.instance.hasKey()) {
      if (!mounted) return;
      await Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const SettingsPage()));
      return;
    }
    final n = await Updater.newerBuild();
    if (n == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      duration: const Duration(seconds: 8),
      content: Text('فيه نسخة جديدة ($n)'),
      action: SnackBarAction(
        label: 'الإعدادات',
        onPressed: () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const SettingsPage())),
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

  void _open(String type, String id) async {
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: FutureBuilder<List<(Addon, CatalogDef)>>(
          future: _catalogs,
          builder: (context, snap) {
            final rows = snap.data ?? const [];
            return ListView(
              padding: const EdgeInsets.only(bottom: 40),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(32, 20, 32, 0),
                  child: Row(
                    children: [
                      const Text('Waleed TV',
                          style: TextStyle(
                              fontSize: 28, fontWeight: FontWeight.w800, color: kAccent)),
                      const Spacer(),
                      TvFocusable(
                        radius: const BorderRadius.all(Radius.circular(30)),
                        onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(builder: (_) => const SettingsPage())),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                          child: Row(children: [
                            Icon(Icons.settings),
                            SizedBox(width: 8),
                            Text('الإعدادات'),
                          ]),
                        ),
                      ),
                      const SizedBox(width: 12),
                      TvFocusable(
                        radius: const BorderRadius.all(Radius.circular(30)),
                        onTap: () async {
                          await Navigator.of(context).push(
                              MaterialPageRoute(builder: (_) => const SearchPage()));
                          _loadContinue();
                        },
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                          child: Row(children: [
                            Icon(Icons.search),
                            SizedBox(width: 8),
                            Text('بحث'),
                          ]),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_continue.isNotEmpty) ...[
                  const RowTitle('أكمل المشاهدة'),
                  SizedBox(
                    height: 290,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 12),
                      itemCount: _continue.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 18),
                      itemBuilder: (_, i) {
                        final p = _continue[i];
                        return PosterCard(
                          autofocus: i == 0,
                          poster: p.poster,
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
                  SizedBox(
                    height: 290,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 12),
                      itemCount: _favs.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 18),
                      itemBuilder: (_, i) {
                        final f = _favs[i];
                        return PosterCard(
                          poster: f.poster,
                          title: f.name,
                          onTap: () => _open(f.type, f.id),
                        );
                      },
                    ),
                  ),
                ],
                if (snap.connectionState != ConnectionState.done)
                  const Padding(
                    padding: EdgeInsets.all(60),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                for (var i = 0; i < rows.length; i++)
                  _CatalogRow(
                    addon: rows[i].$1,
                    catalog: rows[i].$2,
                    title: '${rows[i].$2.name} · ${_typeLabel(rows[i].$2.type)}',
                    autofocusFirst: i == 0 && _continue.isEmpty,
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

class _CatalogRow extends StatefulWidget {
  final Addon addon;
  final CatalogDef catalog;
  final String title;
  final bool autofocusFirst;
  final void Function(String type, String id) onOpen;

  const _CatalogRow({
    required this.addon,
    required this.catalog,
    required this.title,
    required this.autofocusFirst,
    required this.onOpen,
  });

  @override
  State<_CatalogRow> createState() => _CatalogRowState();
}

class _CatalogRowState extends State<_CatalogRow> {
  late final Future<List<MetaItem>> _items =
      Stremio.instance.catalog(widget.addon, widget.catalog);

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
            SizedBox(
              height: 290,
              child: items.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 12),
                      itemCount: items.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 18),
                      itemBuilder: (_, i) {
                        final m = items[i];
                        return PosterCard(
                          autofocus: widget.autofocusFirst && i == 0,
                          poster: m.poster,
                          title: m.name,
                          subtitle: m.releaseInfo,
                          onTap: () => widget.onOpen(
                              m.type.isEmpty ? widget.catalog.type : m.type, m.id),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}
