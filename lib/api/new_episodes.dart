import '../data/favorites_store.dart';
import '../data/progress_store.dart';
import 'models.dart';
import 'stremio.dart';

class NewEpisode {
  final MetaItem show;
  final Episode episode;
  NewEpisode(this.show, this.episode);
}

/// Episodes released in the last 2 weeks for series you follow (My List or
/// anything you've watched), that you haven't finished yet.
class NewEpisodes {
  static Future<List<NewEpisode>> find() async {
    final progress = await ProgressStore.instance.all();
    final favs = await FavoritesStore.instance.all();
    final ids = <String, String>{}; // id -> type
    for (final p in progress.values.toList()..sort((a, b) => b.updatedAt.compareTo(a.updatedAt))) {
      if (p.type != 'movie') ids.putIfAbsent(p.metaId, () => p.type);
    }
    for (final f in favs) {
      if (f.type != 'movie') ids.putIfAbsent(f.id, () => f.type);
    }
    final now = DateTime.now();
    final metas = await Future.wait(ids.entries.take(20).map((e) => Stremio.instance.meta(e.value, e.key)));
    final out = <NewEpisode>[];
    for (final m in metas) {
      if (m == null) continue;
      final fresh = m.videos.where((v) {
        final r = v.released;
        return r != null &&
            r.isBefore(now) &&
            now.difference(r).inDays <= 14 &&
            !(progress[v.id]?.finished ?? false);
      }).toList()
        ..sort((a, b) => b.released!.compareTo(a.released!));
      if (fresh.isNotEmpty) out.add(NewEpisode(m, fresh.first));
    }
    out.sort((a, b) => b.episode.released!.compareTo(a.episode.released!));
    return out;
  }
}
