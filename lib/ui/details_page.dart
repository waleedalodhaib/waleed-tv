import 'package:flutter/material.dart';

import '../api/models.dart';
import '../api/stremio.dart';
import '../data/progress_store.dart';
import '../data/favorites_store.dart';
import 'playback.dart';
import 'widgets.dart';

class DetailsPage extends StatefulWidget {
  final String type;
  final String id;
  const DetailsPage({super.key, required this.type, required this.id});

  @override
  State<DetailsPage> createState() => _DetailsPageState();
}

class _DetailsPageState extends State<DetailsPage> {
  late final Future<MetaItem?> _meta = Stremio.instance.meta(widget.type, widget.id);
  int? _season;

  bool _fav = false;

  @override
  void initState() {
    super.initState();
    FavoritesStore.instance.contains(widget.id).then((v) {
      if (mounted) setState(() => _fav = v);
    });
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
                  child: NetImage(m.background ?? m.poster, alignment: Alignment.topCenter),
                ),
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerRight,
                    end: Alignment.centerLeft,
                    colors: [Color(0xF00B0A0F), Color(0x800B0A0F), Colors.transparent],
                    stops: [0, 0.5, 0.85],
                  ),
                ),
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Color(0xCC0B0A0F), kBg],
                    stops: [0.0, 0.6, 0.85],
                  ),
                ),
              ),
              ListView(
                padding: const EdgeInsets.fromLTRB(48, 70, 48, 48),
                children: [
                  if (m.logo != null)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: SizedBox(
                          height: 120,
                          width: 460,
                          child: NetImage(m.logo,
                              fit: BoxFit.contain, alignment: AlignmentDirectional.centerStart.resolve(TextDirection.rtl))),
                    )
                  else
                    Text(m.name,
                        style: const TextStyle(fontSize: 42, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 10),
                  Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: RatingRow(id: m.id, imdb: m.imdbRating, scale: 1.3),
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
                      child: Text(m.description!,
                          maxLines: 5,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 15, height: 1.5)),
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
                  if (isSeries) ...[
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
                              color: selected ? kAccent : Colors.white10,
                              child: Text(s == 0 ? 'إضافات' : 'الموسم $s',
                                  style: TextStyle(
                                      color: selected ? Colors.black : Colors.white,
                                      fontWeight: FontWeight.w600)),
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
                          onTap: () => _play(m, video: e),
                          child: Container(
                            color: Colors.white.withValues(alpha: 0.05),
                            child: Row(children: [
                              SizedBox(
                                width: 200,
                                child: AspectRatio(
                                    aspectRatio: 16 / 9, child: NetImage(e.thumbnail)),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('${e.episode}. ${e.title}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w600, fontSize: 16)),
                                    if (e.overview != null)
                                      Text(e.overview!,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(color: Colors.white60)),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 16),
                            ]),
                          ),
                        ),
                      ),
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
        radius: const BorderRadius.all(Radius.circular(30)),
        focusScale: 1.05,
        onTap: onTap,
        child: Container(
          color: kAccent,
          padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 12),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, color: Colors.black),
            const SizedBox(width: 8),
            Text(label,
                style: const TextStyle(
                    color: Colors.black, fontWeight: FontWeight.bold, fontSize: 16)),
          ]),
        ),
      );
}
