import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../api/models.dart';
import '../api/stremio.dart';
import '../data/progress_store.dart';
import '../data/favorites_store.dart';
import 'playback.dart';
import 'radial_menu.dart';
import 'rows.dart';
import '../api/translate.dart';
import 'widgets.dart';
import 'trailer_page.dart';
import 'browse_page.dart';
import 'side_menu.dart' show FutureRow;
import '../api/tmdb.dart';
import '../data/downloads.dart';
import 'downloads_page.dart';

class DetailsPage extends StatefulWidget {
  final String type;
  final String id;
  const DetailsPage({super.key, required this.type, required this.id});

  @override
  State<DetailsPage> createState() => _DetailsPageState();
}

class _DetailsPageState extends State<DetailsPage> {
  Timer? _warmTimer;
  late final Future<MetaItem?> _meta = Stremio.instance.meta(widget.type, widget.id);
  int? _season;

  bool _fav = false;
  int _tab = 0;
  Map<String, Progress> _progress = const {};

  Future<void> _loadProgress() async {
    final all = await ProgressStore.instance.all();
    if (mounted) setState(() => _progress = all);
  }

  Future<void> _episodeMenu(MetaItem m, Episode e) async {
    final watched = _progress[e.id]?.finished ?? false;
    await showRadialMenu(
      context,
      title: '${m.name} · ${Playback.label(e) ?? ''}',
      image: e.thumbnail ?? m.poster,
      actions: [
        RadialAction(Icons.play_arrow_rounded, 'شغّل الحلقة', () async => _play(m, video: e)),
        RadialAction(Icons.list_rounded, 'اختيار رابط بنفسي',
            () async => _play(m, video: e, list: true)),
        if (Platform.isIOS)
          RadialAction(Icons.download_rounded, 'تنزيل الحلقة', () async => _download(m, e)),
        RadialAction(
          watched ? Icons.visibility_off_outlined : Icons.visibility_outlined,
          watched ? 'علّمها كغير مُشاهَدة' : 'علّمها كمُشاهَدة',
          () async {
            if (watched) {
              await ProgressStore.instance.markUnwatched(e.id);
            } else {
              await ProgressStore.instance.markWatched(
                videoId: e.id,
                metaId: m.id,
                type: widget.type,
                name: m.name,
                poster: m.poster,
                background: m.background,
                episodeLabel: Playback.label(e),
              );
            }
            _loadProgress();
          },
        ),
      ],
    );
  }

  @override
  void initState() {
    super.initState();
    FavoritesStore.instance.contains(widget.id).then((v) {
      if (mounted) setState(() => _fav = v);
    });
    _loadProgress();
    _meta.then((m) async {
      if (m == null || !mounted) return;
      // Get the play button's link ready while you read the page.
      if (widget.type == 'movie') {
        Playback.warm(m.id);
        return;
      }
      final list = await ProgressStore.instance.continueWatching();
      final p = list.where((e) => e.metaId == m.id).firstOrNull;
      final id = p?.videoId ?? Playback.ordered(m).firstOrNull?.id;
      if (id != null) Playback.warm(id);
    });
  }

  Future<void> _download(MetaItem m, Episode? e) async {
    final msg = ScaffoldMessenger.of(context);
    msg.showSnackBar(const SnackBar(content: Text('أجهّز التنزيل…')));
    final err = await Downloads.instance.start(m, widget.type, e, Playback.label(e));
    msg.hideCurrentSnackBar();
    msg.showSnackBar(SnackBar(
      content: Text(err ?? 'بدأ التنزيل. تابعه من القائمة ← التنزيلات'),
      persist: false,
      action: err == null
          ? SnackBarAction(
              label: 'التنزيلات',
              onPressed: () =>
                  Navigator.of(context).push(MaterialPageRoute(builder: (_) => const DownloadsPage())),
            )
          : null,
    ));
  }

  void _play(MetaItem m, {Episode? video, bool list = false}) =>
      Playback.start(context, m, widget.type, video, showList: list);

  Future<void> _resume(MetaItem m) async {
    final list = await ProgressStore.instance.continueWatching();
    final p = list.where((e) => e.metaId == m.id).firstOrNull;
    if (!mounted) return;
    if (p == null) {
      final first = Playback.ordered(m).firstOrNull;
      _play(m, video: first);
      return;
    }
    final v = m.videos.where((e) => e.id == p.videoId).firstOrNull;
    _play(m, video: v);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: FutureBuilder<MetaItem?>(
        future: _meta,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final m = snap.data;
          if (m == null) return const Center(child: Text('ما قدرت أجيب التفاصيل'));
          final isSeries = m.videos.isNotEmpty && widget.type != 'movie';
          final seasons = m.videos.map((v) => v.season).toSet().toList()..sort();
          if (seasons.length > 1 && seasons.first == 0) {
            seasons
              ..remove(0)
              ..add(0); // specials last
          }
          final season = _season ?? (seasons.isEmpty ? 0 : seasons.first);
          final episodes = m.videos.where((v) => v.season == season).toList()
            ..sort((a, b) => a.episode.compareTo(b.episode));

          return Stack(
            fit: StackFit.expand,
            children: [
              Container(color: kBg),
              Align(
                alignment: Alignment.topCenter,
                child: SizedBox(
                  height: MediaQuery.of(context).size.height * 0.85,
                  width: double.infinity,
                  child: NetImage(m.background ?? m.poster, alignment: Alignment.topCenter, cacheWidth: 1280),
                ),
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerRight,
                    end: Alignment.centerLeft,
                    colors: [Color(0xF0080B12), Color(0x80080B12), Colors.transparent],
                    stops: [0, 0.5, 0.85],
                  ),
                ),
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Color(0xCC080B12), kBg],
                    stops: [0.0, 0.6, 0.85],
                  ),
                ),
              ),
              ListView(
                padding: EdgeInsets.fromLTRB(
                  (MediaQuery.sizeOf(context).width < 700 ? 16 : 48) + MediaQuery.viewPaddingOf(context).left,
                  (MediaQuery.sizeOf(context).width < 700 ? 64 : 70) + MediaQuery.viewPaddingOf(context).top,
                  (MediaQuery.sizeOf(context).width < 700 ? 16 : 48) + MediaQuery.viewPaddingOf(context).right,
                  48 + MediaQuery.viewPaddingOf(context).bottom,
                ),
                children: [
                  if (m.logo != null)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: SizedBox(
                          height: MediaQuery.sizeOf(context).width < 700 ? 90 : 120,
                          width: MediaQuery.sizeOf(context).width < 700
                              ? MediaQuery.sizeOf(context).width * 0.7
                              : 460,
                          child: NetImage(m.logo,
                              fit: BoxFit.contain, alignment: AlignmentDirectional.centerStart.resolve(TextDirection.rtl))),
                    )
                  else
                    DirText(m.name,
                        style: TextStyle(
                            fontSize: MediaQuery.sizeOf(context).width < 700 ? 30 : 40,
                            fontWeight: FontWeight.w800)),
                  const SizedBox(height: 10),
                  Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: RatingRow(id: m.id, imdb: m.imdbRating, scale: 1.3, anime: m.genres.contains('Animation') || widget.type == 'anime'),
                    ),
                    Text(
                      [
                        if (m.releaseInfo != null) m.releaseInfo!,
                        ...m.genres.take(3),
                      ].join('  ·  '),
                      style: const TextStyle(color: Colors.white70, fontSize: 15),
                    ),
                  ]),
                  const SizedBox(height: 14),
                  if (m.description != null)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 760),
                      child: FutureBuilder<String>(
                        future: Translate.instance.describe(english: m.description, imdbId: m.id, type: widget.type),
                        builder: (_, t) => DirText(t.data ?? m.description!,
                            maxLines: 5,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 16, height: 1.6)),
                      ),
                    ),
                  const SizedBox(height: 22),
                  Wrap(spacing: 14, runSpacing: 14, children: [
                    _Button(
                      autofocus: true,
                      icon: Icons.play_arrow_rounded,
                      label: isSeries ? 'شغّل / أكمل' : 'شغّل',
                      onTap: () => isSeries ? _resume(m) : _play(m),
                    ),
                    if (!isSeries)
                      _Button(
                        icon: Icons.list,
                        label: 'كل الروابط',
                        onTap: () => _play(m, list: true),
                      ),
                    if (Platform.isIOS && !isSeries)
                      _Button(
                        icon: Icons.download_rounded,
                        label: 'تنزيل',
                        onTap: () => _download(m, null),
                      ),
                    _Button(
                      icon: Icons.movie_outlined,
                      label: 'الإعلان',
                      onTap: () => TrailerPage.open(context, m),
                    ),
                    _Button(
                      icon: _fav ? Icons.favorite : Icons.favorite_border,
                      label: _fav ? 'في مفضلتي' : 'أضف للمفضلة',
                      onTap: () async {
                        final now = await FavoritesStore.instance
                            .toggle(FavItem(m.id, widget.type, m.name, m.poster));
                        if (mounted) setState(() => _fav = now);
                      },
                    ),
                  ]),
                  const SizedBox(height: 30),
                  _DetailTabs(
                    tabs: [if (isSeries) 'الحلقات', 'مشابه', 'التفاصيل'],
                    selected: _tab,
                    onSelect: (i) => setState(() => _tab = i),
                  ),
                  if (isSeries && _tab == 0) ...[
                    const SizedBox(height: 28),
                    SizedBox(
                      height: 50,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: seasons.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 10),
                        itemBuilder: (_, i) {
                          final s = seasons[i];
                          final selected = s == season;
                          return TvFocusable(
                            radius: const BorderRadius.all(Radius.circular(24)),
                            focusScale: 1.04,
                            onTap: () => setState(() => _season = s),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                              color: selected
                                  ? Colors.white.withValues(alpha: 0.92)
                                  : Colors.white.withValues(alpha: 0.08),
                              child: Text(s == 0 ? 'إضافات' : 'الموسم $s',
                                  style: TextStyle(
                                      color: selected ? const Color(0xFF0B0F18) : Colors.white,
                                      fontWeight: FontWeight.w700)),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 16),
                    for (final e in episodes)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: TvFocusable(
                          focusScale: 1.02,
                          onTap: () async {
                            _play(m, video: e);
                          },
                          onLongPress: () => _episodeMenu(m, e),
                          // Resting on an episode gets its link ready, so OK starts it at once.
                          onFocus: (f) {
                            _warmTimer?.cancel();
                            if (f) _warmTimer = Timer(const Duration(milliseconds: 700), () => Playback.warm(e.id));
                          },
                          child: Container(
                            color: Colors.white.withValues(alpha: 0.05),
                            child: Row(children: [
                              SizedBox(
                                width: MediaQuery.sizeOf(context).width < 700 ? 140 : 220,
                                child: AspectRatio(
                                  aspectRatio: 16 / 9,
                                  child: Stack(fit: StackFit.expand, children: [
                                    NetImage(e.thumbnail ?? m.background, cacheWidth: 400),
                                    if (_progress[e.id]?.finished ?? false)
                                      const Align(
                                        alignment: Alignment.topLeft,
                                        child: Padding(
                                          padding: EdgeInsets.all(6),
                                          child: Icon(Icons.check_circle, color: kAccent),
                                        ),
                                      ),
                                    if (_progress[e.id] != null)
                                      Align(
                                        alignment: Alignment.bottomCenter,
                                        child: LinearProgressIndicator(
                                          value: _progress[e.id]!.fraction,
                                          minHeight: 4,
                                          color: kAccent,
                                          backgroundColor: Colors.black54,
                                        ),
                                      ),
                                  ]),
                                ),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    DirText('${e.episode}. ${e.title}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w600, fontSize: 16)),
                                    if (e.overview != null)
                                      FutureBuilder<String>(
                                        future: Translate.instance.describe(
                                            english: e.overview,
                                            imdbId: m.id,
                                            type: widget.type,
                                            season: e.season,
                                            episode: e.episode),
                                        builder: (_, t) => DirText(t.data ?? e.overview!,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(color: Colors.white60, height: 1.4)),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 16),
                            ]),
                          ),
                        ),
                      ),
                  ],
                  if (_tab == (isSeries ? 1 : 0)) ...[
                    if (!isSeries && m.id.startsWith('tt')) _CollectionRow(imdb: m.id),
                    if (m.id.startsWith('tt'))
                      FutureRow('مقترح لك', isSeries ? 'series' : 'movie',
                          () => Tmdb.instance.recommendations(m.id, widget.type),
                          key: ValueKey('rec${m.id}')),
                    if (m.genres.isNotEmpty)
                      _MoreLikeThis(type: widget.type, genre: m.genres.first, exclude: m.id),
                  ],
                  if (_tab == (isSeries ? 2 : 1)) ...[
                    _InfoBlock(meta: m),
                    if (m.id.startsWith('tt')) _CastRow(imdb: m.id, type: widget.type),
                  ],
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _MoreLikeThis extends StatelessWidget {
  final String type, genre, exclude;
  const _MoreLikeThis({required this.type, required this.genre, required this.exclude});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<(Addon, CatalogDef)>>(
      future: Stremio.instance.homeCatalogs(),
      builder: (context, snap) {
        final main = (snap.data ?? const []).where((r) => r.$2.type == type).firstOrNull;
        if (main == null) return const SizedBox.shrink();
        return CatalogRow(
          addon: main.$1,
          catalog: main.$2,
          genre: genre,
          title: 'أعمال مشابهة',
        );
      },
    );
  }
}

class _Button extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool autofocus;
  const _Button(
      {required this.icon, required this.label, required this.onTap, this.autofocus = false});

  @override
  Widget build(BuildContext context) => TvFocusable(
        autofocus: autofocus,
        radius: const BorderRadius.all(Radius.circular(10)),
        focusScale: 1.04,
        ring: false,
        scrollTop: true,
        onTap: onTap,
        // The main action (play) is soft white, the rest light glass.
        child: GlassButtonBody(icon: icon, label: label, primary: autofocus),
      );
}


/// Cast photos; choosing a person opens everything they appeared in.
class _CastRow extends StatelessWidget {
  final String imdb;
  final String type;
  const _CastRow({required this.imdb, required this.type});

  @override
  Widget build(BuildContext context) => FutureBuilder<List<(String, String, String?, int)>>(
        future: Tmdb.instance.cast(imdb, type),
        builder: (context, snap) {
          final cast = snap.data ?? const [];
          if (cast.isEmpty) return const SizedBox();
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const SizedBox(height: 26),
            const Text('طاقم التمثيل', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            SizedBox(
              height: 190,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                padding: const EdgeInsets.symmetric(vertical: 14),
                itemCount: cast.length,
                separatorBuilder: (_, __) => const SizedBox(width: 18),
                itemBuilder: (_, i) {
                  final (name, role, photo, id) = cast[i];
                  return SizedBox(
                    width: 110,
                    child: Column(children: [
                      TvFocusable(
                        radius: const BorderRadius.all(Radius.circular(60)),
                        focusScale: 1.1,
                        onTap: () => Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => CollectionPage(
                            title: name,
                            type: 'movie',
                            load: () => Tmdb.instance.personWorks(id),
                          ),
                        )),
                        child: SizedBox(
                          width: 96,
                          height: 96,
                          child: photo == null
                              ? Container(
                                  color: Colors.white10,
                                  child: const Icon(Icons.person_rounded, size: 44, color: Colors.white38))
                              : NetImage(photo, cacheWidth: 200),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                      Text(role,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white54, fontSize: 12)),
                    ]),
                  );
                },
              ),
            ),
          ]);
        },
      );
}


/// Netflix-style tabs: moving onto a tab shows it.
class _DetailTabs extends StatelessWidget {
  final List<String> tabs;
  final int selected;
  final ValueChanged<int> onSelect;
  const _DetailTabs({required this.tabs, required this.selected, required this.onSelect});

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 6, children: [
          for (var i = 0; i < tabs.length; i++)
            TvFocusable(
              focusScale: 1.0,
              radius: const BorderRadius.all(Radius.circular(12)),
              onFocus: (f) {
                if (f && i != selected) onSelect(i);
              },
              onTap: () => onSelect(i),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(tabs[i],
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: i == selected ? FontWeight.w900 : FontWeight.w600,
                        color: i == selected ? Colors.white : Colors.white54,
                      )),
                  const SizedBox(height: 6),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    height: 3,
                    width: i == selected ? 34 : 0,
                    decoration: BoxDecoration(color: kAccent, borderRadius: BorderRadius.circular(2)),
                  ),
                ]),
              ),
            ),
        ]),
        Container(height: 1, color: Colors.white10, margin: const EdgeInsets.only(bottom: 8)),
      ]);
}

/// The movie's film series, in release order.
class _CollectionRow extends StatelessWidget {
  final String imdb;
  const _CollectionRow({required this.imdb});

  @override
  Widget build(BuildContext context) => FutureBuilder<(String, List<MetaItem>)?>(
        future: Tmdb.instance.collection(imdb),
        builder: (context, snap) {
          final c = snap.data;
          if (c == null) return const SizedBox();
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            RowTitle('السلسلة · ${c.$1}'),
            PosterRow(
              count: c.$2.length,
              builder: (i) {
                final p = posterFor(context, c.$2[i], 'movie');
                return Stack(children: [
                  p,
                  Positioned(
                    top: 6,
                    right: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: c.$2[i].id == imdb ? kAccent : Colors.black87,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text('${i + 1}',
                          style: TextStyle(
                            fontWeight: FontWeight.w900,
                            color: c.$2[i].id == imdb ? Colors.black : Colors.white,
                          )),
                    ),
                  ),
                ]);
              },
            ),
          ]);
        },
      );
}

class _InfoBlock extends StatelessWidget {
  final MetaItem meta;
  const _InfoBlock({required this.meta});

  @override
  Widget build(BuildContext context) {
    final rows = <(String, String)>[
      if (meta.releaseInfo != null && meta.releaseInfo!.isNotEmpty) ('السنة', meta.releaseInfo!),
      if (meta.genres.isNotEmpty) ('النوع', meta.genres.map(genreLabel).join('، ')),
      if (meta.imdbRating != null) ('تقييم IMDb', meta.imdbRating!),
      if (meta.videos.isNotEmpty)
        ('عدد الحلقات', '${meta.videos.where((v) => v.season > 0).length}'),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Wrap(spacing: 34, runSpacing: 14, children: [
        for (final (k, v) in rows)
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(k, style: const TextStyle(color: Colors.white54, fontSize: 13)),
            const SizedBox(height: 4),
            Text(v, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ]),
      ]),
    );
  }
}
