import 'package:flutter/material.dart';

import '../api/models.dart';
import '../api/stremio.dart';
import '../data/favorites_store.dart';
import 'item_menu.dart';
import 'rows.dart';
import 'widgets.dart';

/// Movies / Series pages: popular + one row per genre.
class BrowsePage extends StatelessWidget {
  final String type; // movie | series
  const BrowsePage({super.key, required this.type});

  @override
  Widget build(BuildContext context) {
    final title = type == 'movie' ? 'أفلام' : 'مسلسلات';
    return Scaffold(
      backgroundColor: kBg,
      body: AmbientBackground(
        child: FutureBuilder<List<(Addon, CatalogDef)>>(
          future: Stremio.instance.homeCatalogs(),
          builder: (context, snap) {
            final cats = (snap.data ?? const []).where((r) => r.$2.type == type).toList();
            if (snap.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator(color: kAccent));
            }
            final main = cats.firstOrNull;
            final genres = main?.$2.genres ?? const [];
            return ListView(padding: const EdgeInsets.only(bottom: 60), children: [
              _Header(title: title),
              for (var i = 0; i < cats.length; i++)
                CatalogRow(
                  addon: cats[i].$1,
                  catalog: cats[i].$2,
                  title: i == 0 ? 'الأكثر شهرة' : 'مختارات',
                  autofocusFirst: i == 0,
                ),
              if (main != null)
                for (final g in genres)
                  CatalogRow(
                    addon: main.$1,
                    catalog: main.$2,
                    genre: g,
                    title: genreLabel(g),
                  ),
            ]);
          },
        ),
      ),
    );
  }
}

/// "My List" grid (Netflix-style).
class MyListPage extends StatefulWidget {
  const MyListPage({super.key});
  @override
  State<MyListPage> createState() => _MyListPageState();
}

class _MyListPageState extends State<MyListPage> {
  late Future<List<FavItem>> _items = FavoritesStore.instance.all();

  void _reload() => setState(() => _items = FavoritesStore.instance.all());

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBg,
      body: AmbientBackground(
        child: FutureBuilder<List<FavItem>>(
          future: _items,
          builder: (context, snap) {
            final items = snap.data ?? const [];
            return CustomScrollView(slivers: [
              const SliverToBoxAdapter(child: _Header(title: 'قائمتي')),
              if (snap.connectionState == ConnectionState.done && items.isEmpty)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Text('قائمتك فاضية.\nامسك زر الوسط على أي فيلم واختر "أضف إلى قائمتي".',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 17, color: Colors.white70, height: 1.6)),
                  ),
                ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(40, 10, 40, 60),
                sliver: SliverGrid(
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 176,
                    mainAxisSpacing: 26,
                    crossAxisSpacing: 20,
                    childAspectRatio: 0.5,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, i) {
                      final f = items[i];
                      return PosterCard(
                        autofocus: i == 0,
                        id: f.id,
                        poster: f.poster,
                        title: f.name,
                        onTap: () async {
                          await openDetails(context, f.type, f.id);
                          _reload();
                        },
                        onLongPress: () => showItemMenu(
                          context,
                          ItemRef(f.id, f.type, f.name, poster: f.poster),
                          onChanged: _reload,
                        ),
                      );
                    },
                    childCount: items.length,
                  ),
                ),
              ),
            ]);
          },
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final String title;
  const _Header({required this.title});

  @override
  Widget build(BuildContext context) => SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(40, 24, 40, 4),
          child: Row(children: [
            TvFocusable(
              radius: const BorderRadius.all(Radius.circular(30)),
              onTap: () => Navigator.of(context).maybePop(),
              child: Container(
                color: Colors.white12,
                padding: const EdgeInsets.all(10),
                child: const Icon(Icons.arrow_forward),
              ),
            ),
            const SizedBox(width: 16),
            Text(title, style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900)),
          ]),
        ),
      );
}

/// A full-screen grid for one list from the side menu (an anime list or a genre).
class CollectionPage extends StatefulWidget {
  final String title;
  final String type;
  final Future<List<MetaItem>> Function() load;
  const CollectionPage({super.key, required this.title, required this.type, required this.load});

  @override
  State<CollectionPage> createState() => _CollectionPageState();
}

class _CollectionPageState extends State<CollectionPage> {
  late final Future<List<MetaItem>> _items = widget.load();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBg,
      body: AmbientBackground(
        child: FutureBuilder<List<MetaItem>>(
          future: _items,
          builder: (context, snap) {
            final items = snap.data ?? const [];
            return CustomScrollView(slivers: [
              SliverToBoxAdapter(child: _Header(title: widget.title)),
              if (snap.connectionState != ConnectionState.done)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(child: CircularProgressIndicator(color: kAccent)),
                )
              else if (items.isEmpty)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Text('ما لقيت شيء في هذي القائمة الحين، جرّب بعدين.',
                        style: TextStyle(fontSize: 17, color: Colors.white70)),
                  ),
                ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(40, 10, 40, 60),
                sliver: SliverGrid(
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 176,
                    mainAxisSpacing: 26,
                    crossAxisSpacing: 20,
                    childAspectRatio: 0.5,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, i) => posterFor(context, items[i], widget.type, autofocus: i == 0),
                    childCount: items.length,
                  ),
                ),
              ),
            ]);
          },
        ),
      ),
    );
  }
}
