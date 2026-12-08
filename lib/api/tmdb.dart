import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../data/settings_store.dart';
import 'models.dart';

/// TMDB lists (platforms, languages, trending, upcoming) turned into
/// IMDb-id titles so they open and play like everything else in the app.
class Tmdb {
  Tmdb._();
  static final Tmdb instance = Tmdb._();

  static const img = 'https://image.tmdb.org/t/p';
  final _listCache = <String, Future<List<MetaItem>>>{};
  Map<String, String>? _imdbMap; // "movie:123" -> "tt..."
  Timer? _saveTimer;

  Future<bool> hasKey() async => (await SettingsStore.instance.tmdbKey()) != null;

  int _running = 0;
  final _waiting = <Completer<void>>[];

  Future<void> _slot() async {
    if (_running < 4) {
      _running++;
      return;
    }
    final c = Completer<void>();
    _waiting.add(c);
    await c.future;
  }

  void _release() {
    if (_waiting.isNotEmpty) {
      _waiting.removeAt(0).complete();
    } else {
      _running--;
    }
  }

  Future<Map?> get(String path, [Map<String, String> q = const {}, String lang = 'ar-SA']) async {
    final key = await SettingsStore.instance.tmdbKey();
    if (key == null) return null;
    await _slot();
    try {
      return await _get(key, path, q, lang);
    } finally {
      _release();
    }
  }

  Future<Map?> _get(String key, String path, Map<String, String> q, String lang) async {
    final bearer = key.length > 40;
    final uri = Uri.parse('https://api.themoviedb.org/3$path').replace(queryParameters: {
      'language': lang,
      if (!bearer) 'api_key': key,
      ...q,
    });
    try {
      final r = await http
          .get(uri, headers: bearer ? {'Authorization': 'Bearer $key'} : null)
          .timeout(const Duration(seconds: 12));
      if (r.statusCode != 200) return null;
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      return j is Map ? j : null;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, String>> _map() async {
    if (_imdbMap != null) return _imdbMap!;
    final p = await SharedPreferences.getInstance();
    try {
      _imdbMap = Map<String, String>.from(jsonDecode(p.getString('tmdb_imdb_map') ?? '{}') as Map);
    } catch (_) {
      _imdbMap = {};
    }
    return _imdbMap!;
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), () async {
      final p = await SharedPreferences.getInstance();
      await p.setString('tmdb_imdb_map', jsonEncode(_imdbMap ?? {}));
    });
  }

  /// IMDb id for a TMDB title (cached forever on the device).
  Future<String?> imdbId(String kind, int id) async {
    final m = await _map();
    final k = '$kind:$id';
    if (m.containsKey(k)) return m[k]!.isEmpty ? null : m[k];
    final j = await get('/$kind/$id/external_ids', const {}, 'en-US');
    if (j == null) return null;
    final v = '${j['imdb_id'] ?? ''}';
    m[k] = v.startsWith('tt') ? v : '';
    _scheduleSave();
    return m[k]!.isEmpty ? null : v;
  }

  /// A TMDB list path ("/discover/tv", "/trending/movie/week", …) as app titles.
  /// [pages]: 1 for a row (light), more for full pages.
  Future<List<MetaItem>> list(String kind, String path, [Map<String, String> q = const {}, int pages = 1]) {
    final key = '$path?${q.entries.map((e) => '${e.key}=${e.value}').join('&')}#$pages';
    return _listCache.putIfAbsent(key, () async {
      final pagesData = await Future.wait([
        for (var n = 1; n <= pages; n++) get(path, {...q, 'page': '$n'}),
      ]);
      final raw = <Map>[
        for (final p in pagesData) ...(((p?['results'] as List?) ?? const []).whereType<Map>()),
      ];
      final out = <MetaItem>[];
      // Resolve IMDb ids a few at a time.
      for (var i = 0; i < raw.length; i += 8) {
        final chunk = raw.skip(i).take(8);
        final ids = await Future.wait(chunk.map((r) => imdbId(kind, (r['id'] as num).toInt())));
        var n = 0;
        for (final r in chunk) {
          final imdb = ids[n++];
          if (imdb == null || r['poster_path'] == null) continue;
          out.add(MetaItem(
            id: imdb,
            type: kind == 'tv' ? 'series' : 'movie',
            name: '${r['title'] ?? r['name'] ?? ''}',
            poster: '$img/w342${r['poster_path']}',
            background: r['backdrop_path'] == null ? null : '$img/w1280${r['backdrop_path']}',
            description: '${r['overview'] ?? ''}',
            imdbRating: r['vote_average'] == null
                ? null
                : (r['vote_average'] as num).toStringAsFixed(1),
          ));
        }
      }
      if (out.isEmpty) _listCache.remove(key);
      return out;
    });
  }

  Future<(String, int)?> _tmdbId(String imdb, String type) async {
    final f = await get('/find/$imdb', {'external_source': 'imdb_id'}, 'en-US');
    final movie = (f?['movie_results'] as List?) ?? const [];
    final tv = (f?['tv_results'] as List?) ?? const [];
    if (type == 'movie' && movie.isNotEmpty) return ('movie', (movie.first['id'] as num).toInt());
    if (tv.isNotEmpty) return ('tv', (tv.first['id'] as num).toInt());
    if (movie.isNotEmpty) return ('movie', (movie.first['id'] as num).toInt());
    return null;
  }

  /// "Because you watched …": TMDB recommendations for a title.
  Future<List<MetaItem>> recommendations(String imdb, String type) async {
    final t = await _tmdbId(imdb, type);
    if (t == null) return const [];
    return list(t.$1, '/${t.$1}/${t.$2}/recommendations');
  }

  /// The film series a movie belongs to (e.g. all Harry Potter films), in order.
  Future<(String, List<MetaItem>)?> collection(String imdb) =>
      _colMem.putIfAbsent(imdb, () => _collection(imdb));

  Future<(String, List<MetaItem>)?> _collection(String imdb) async {
    final t = await _tmdbId(imdb, 'movie');
    if (t == null || t.$1 != 'movie') return null;
    final m = await get('/movie/${t.$2}');
    final c = m?['belongs_to_collection'];
    if (c is! Map) return null;
    final col = await get('/collection/${c['id']}');
    final parts = ((col?['parts'] as List?) ?? const []).whereType<Map>().toList()
      ..sort((a, b) => '${a['release_date'] ?? '9999'}'.compareTo('${b['release_date'] ?? '9999'}'));
    final out = <MetaItem>[];
    for (final p in parts) {
      final tt = await imdbId('movie', (p['id'] as num).toInt());
      if (tt == null) continue;
      out.add(MetaItem(
        id: tt,
        type: 'movie',
        name: '${p['title'] ?? ''}',
        poster: p['poster_path'] == null ? null : '$img/w342${p['poster_path']}',
        background: p['backdrop_path'] == null ? null : '$img/w1280${p['backdrop_path']}',
        releaseInfo: '${p['release_date'] ?? ''}'.split('-').first,
      ));
    }
    return out.length < 2 ? null : ('${col?['name'] ?? c['name'] ?? ''}', out);
  }

  final _origMem = <String, String?>{};

  /// The title's original language (ISO 639-1, e.g. "tr", "ar", "ko"), cached.
  Future<String?> originalLanguage(String imdb, String type) async {
    if (!imdb.startsWith('tt')) return null;
    if (_origMem.containsKey(imdb)) return _origMem[imdb];
    final p = await SharedPreferences.getInstance();
    final saved = p.getString('orig_lang_$imdb');
    if (saved != null) return _origMem[imdb] = saved.isEmpty ? null : saved;
    final t = await _tmdbId(imdb, type);
    if (t == null) return null; // no key / not found: try again next time
    final j = await get('/${t.$1}/${t.$2}', const {}, 'en-US');
    final lang = '${j?['original_language'] ?? ''}';
    await p.setString('orig_lang_$imdb', lang);
    return _origMem[imdb] = lang.isEmpty ? null : lang;
  }

  /// YouTube trailer ids for an IMDb title (Arabic first, then English).
  Future<List<String>> trailers(String imdb, String type) async {
    final f = await get('/find/$imdb', {'external_source': 'imdb_id'}, 'en-US');
    final res = (f?[type == 'movie' ? 'movie_results' : 'tv_results'] as List?) ?? const [];
    if (res.isEmpty) return const [];
    final kind = type == 'movie' ? 'movie' : 'tv';
    // Every language: Turkish, Arabic, Korean… titles often only have a local trailer.
    final v = await get('/$kind/${res.first['id']}/videos',
        {'include_video_language': 'ar,en,tr,ko,ja,hi,es,fr,de,it,zh,ru,pt,null'}, 'en-US');
    const order = {'Trailer': 0, 'Teaser': 1, 'Clip': 2, 'Opening Credits': 3, 'Featurette': 4};
    final list = ((v?['results'] as List?) ?? const [])
        .whereType<Map>()
        .where((e) => e['site'] == 'YouTube' && order.containsKey(e['type']))
        .toList()
      ..sort((a, b) {
        final t = order[a['type']]!.compareTo(order[b['type']]!);
        if (t != 0) return t;
        int lang(Map e) => e['iso_639_1'] == 'ar' ? 0 : e['iso_639_1'] == 'en' ? 1 : 2;
        return lang(a).compareTo(lang(b));
      });
    return list.map((e) => '${e['key']}').toList();
  }

  final _castMem = <String, Future<List<(String, String, String?, int)>>>{};
  final _colMem = <String, Future<(String, List<MetaItem>)?>>{};

  /// Cast for a title: (name, character, photo, tmdb person id).
  Future<List<(String, String, String?, int)>> cast(String imdb, String type) =>
      _castMem.putIfAbsent(imdb, () => _cast(imdb, type));

  Future<List<(String, String, String?, int)>> _cast(String imdb, String type) async {
    final f = await get('/find/$imdb', {'external_source': 'imdb_id'});
    final res = (f?[type == 'movie' ? 'movie_results' : 'tv_results'] as List?) ?? const [];
    if (res.isEmpty) return const [];
    final kind = type == 'movie' ? 'movie' : 'tv';
    final c = await get('/$kind/${res.first['id']}/${kind == 'tv' ? 'aggregate_credits' : 'credits'}');
    return ((c?['cast'] as List?) ?? const []).whereType<Map>().take(20).map((e) {
      final roles = e['roles'] as List?;
      final ch = roles != null && roles.isNotEmpty ? roles.first['character'] : e['character'];
      return (
        '${e['name'] ?? ''}',
        '${ch ?? ''}',
        e['profile_path'] == null ? null : '$img/w185${e['profile_path']}',
        (e['id'] as num).toInt(),
      );
    }).toList();
  }

  /// Everything a person appeared in, most popular first.
  Future<List<MetaItem>> personWorks(int personId) async {
    final c = await get('/person/$personId/combined_credits');
    final raw = ((c?['cast'] as List?) ?? const [])
        .whereType<Map>()
        .where((e) => e['poster_path'] != null && (e['media_type'] == 'movie' || e['media_type'] == 'tv'))
        .toList()
      ..sort((a, b) => ((b['popularity'] ?? 0) as num).compareTo((a['popularity'] ?? 0) as num));
    final seen = <String>{};
    final out = <MetaItem>[];
    for (final r in raw.take(40)) {
      final kind = r['media_type'] as String;
      final imdb = await imdbId(kind, (r['id'] as num).toInt());
      if (imdb == null || !seen.add(imdb)) continue;
      out.add(MetaItem(
        id: imdb,
        type: kind == 'tv' ? 'series' : 'movie',
        name: '${r['title'] ?? r['name'] ?? ''}',
        poster: '$img/w342${r['poster_path']}',
        background: r['backdrop_path'] == null ? null : '$img/w1280${r['backdrop_path']}',
      ));
    }
    return out;
  }
}
