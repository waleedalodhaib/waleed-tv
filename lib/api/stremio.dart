import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config.dart';
import 'torbox.dart';
import '../data/settings_store.dart';
import 'models.dart';

/// Client for the Stremio add-on protocol (manifest / catalog / meta / stream).
class Stremio {
  Stremio._();
  static final Stremio instance = Stremio._();

  final _client = http.Client();
  List<Addon>? _addons;
  final _catalogCache = <String, Future<Map<String, dynamic>?>>{};

  Future<Map<String, dynamic>?> _get(String url, {Duration timeout = const Duration(seconds: 15)}) async {
    try {
      final r = await _client.get(Uri.parse(url)).timeout(timeout);
      if (r.statusCode != 200) return null;
      final body = jsonDecode(utf8.decode(r.bodyBytes));
      return body is Map<String, dynamic> ? body : null;
    } catch (_) {
      return null;
    }
  }

  void resetAddons() {
    _addons = null;
    _homeF = null;
    _animeF = null;
  }

  // Same answer every time: screens that rebuild don't reload their rows.
  Future<List<(Addon, CatalogDef)>>? _homeF, _animeF;
  Future<List<(Addon, CatalogDef)>> homeCatalogs() => _homeF ??= _homeCatalogs().then((l) {
        if (l.isEmpty) _homeF = null; // offline: try again next time
        return l;
      });
  Future<List<(Addon, CatalogDef)>> animeCatalogs() => _animeF ??= _animeCatalogs().then((l) {
        if (l.isEmpty) _animeF = null;
        return l;
      });

  Future<List<Addon>> addons() async {
    if (_addons != null) return _addons!;
    final urls = [...AppConfig.addonUrls, ...await SettingsStore.instance.userAddons()];
    final results = await Future.wait(urls.map((u) async {
      final j = await _get(u);
      return j == null ? null : Addon.fromJson(u, j);
    }));
    _addons = results.whereType<Addon>().toList();
    return _addons!;
  }

  String _enc(String s) => Uri.encodeComponent(s);

  /// Normalises a pasted link (stremio://, missing /manifest.json).
  static String manifestUrl(String input) {
    var u = input.trim();
    if (u.startsWith('stremio://')) u = 'https://${u.substring(10)}';
    if (!u.startsWith('http')) u = 'https://$u';
    if (!u.endsWith('/manifest.json')) u = '${u.replaceAll(RegExp(r'/+$'), '')}/manifest.json';
    return u;
  }

  /// Loads an add-on's manifest (null = the link doesn't answer).
  Future<Addon?> check(String url) async {
    final j = await _get(manifestUrl(url), timeout: const Duration(seconds: 12));
    return j == null ? null : Addon.fromJson(manifestUrl(url), j);
  }

  /// Catalog rows for the home screen (catalogs that need no extra input).
  Future<List<(Addon, CatalogDef)>> _homeCatalogs() async {
    final list = <(Addon, CatalogDef)>[];
    for (final a in await addons()) {
      if (a.base.contains('kitsu')) continue; // anime lives in the side menu
      for (final c in a.catalogs) {
        if (!c.needsExtra && (c.type == 'movie' || c.type == 'series' || c.type == 'anime')) {
          list.add((a, c));
        }
      }
    }
    return list;
  }

  /// Anime lists (trending, airing, popular, top rated) from Kitsu.
  Future<List<(Addon, CatalogDef)>> _animeCatalogs() async {
    final list = <(Addon, CatalogDef)>[];
    for (final a in await addons()) {
      if (!a.base.contains('kitsu')) continue;
      for (final c in a.catalogs) {
        if (!c.needsExtra) list.add((a, c));
      }
    }
    return list;
  }

  Future<List<MetaItem>> catalog(Addon a, CatalogDef c, {String? search, String? genre}) async {
    final extra = search != null
        ? '/search=${_enc(search)}'
        : genre != null
            ? '/genre=${_enc(genre)}'
            : '';
    final url = '${a.base}/catalog/${c.type}/${_enc(c.id)}$extra.json';
    final j = await _catalogCache.putIfAbsent(url, () => _get(url));
    final metas = (j?['metas'] as List?) ?? const [];
    return metas
        .whereType<Map>()
        .map((e) => MetaItem.fromJson(Map<String, dynamic>.from(e)))
        .where((m) => m.id.isNotEmpty)
        .toList();
  }

  Future<List<MetaItem>> search(String query) async {
    final tasks = <Future<List<MetaItem>>>[];
    for (final a in await addons()) {
      for (final c in a.catalogs) {
        if (c.searchable && (c.type == 'movie' || c.type == 'series' || c.type == 'anime')) {
          tasks.add(catalog(a, c, search: query));
        }
      }
    }
    final results = await Future.wait(tasks);
    final seen = <String>{};
    final out = <MetaItem>[];
    for (final r in results) {
      for (final m in r) {
        if (seen.add(m.id)) out.add(m);
      }
    }
    return out;
  }

  Future<MetaItem?> meta(String type, String id) async {
    for (final a in await addons()) {
      if (!a.provides('meta') || !a.supportsId(id)) continue;
      final j = await _get('${a.base}/meta/$type/${_enc(id)}.json');
      final m = j?['meta'];
      if (m is Map) return MetaItem.fromJson(Map<String, dynamic>.from(m));
    }
    return null;
  }

  /// All links for autoplay: the built-in TorBox ones first (already ranked),
  /// then links from the add-ons you added.
  Future<List<StreamItem>> allStreams(String type, String videoId) async {
    final items = <StreamItem>[];
    await for (final l in streams(type, videoId).timeout(const Duration(seconds: 35), onTimeout: (s) => s.close())) {
      items
        ..clear()
        ..addAll(l);
    }
    // Same link from two places: keep the first.
    final seen = <String>{};
    return items.where((s) => seen.add('${s.title}|${s.sizeBytes}')).toList();
  }

  /// Streams from every add-on that provides them, as each one answers.
  Stream<List<StreamItem>> streams(String type, String videoId) {
    final controller = StreamController<List<StreamItem>>();
    final all = <StreamItem>[];
    () async {
      final providers = (await addons())
          .where((a) => a.provides('stream') && a.supportsId(videoId))
          .toList();
      final torbox = TorBox.instance.streams(videoId).then((items) {
        all.insertAll(0, items);
        if (!controller.isClosed && items.isNotEmpty) controller.add(List.of(all));
      });
      await Future.wait([torbox, ...providers.map((a) async {
        final j = await _get('${a.base}/stream/$type/${_enc(videoId)}.json',
            timeout: const Duration(seconds: 30));
        final items = ((j?['streams'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => StreamItem.fromJson(a.name, Map<String, dynamic>.from(e)))
            .where((s) => s.playable)
            .toList();
        all.addAll(items);
        if (!controller.isClosed) controller.add(List.of(all));
      })]);
      if (!controller.isClosed) {
        if (all.isEmpty) controller.add(const []);
        await controller.close();
      }
    }();
    return controller.stream;
  }
}
