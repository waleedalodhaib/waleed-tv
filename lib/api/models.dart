import 'dart:io';

class CatalogDef {
  final String type;
  final String id;
  final String name;
  final bool searchable;
  final bool needsExtra;
  final List<String> genres;

  CatalogDef(this.type, this.id, this.name, this.searchable, this.needsExtra,
      [this.genres = const []]);

  factory CatalogDef.fromJson(Map<String, dynamic> j) {
    final extra = (j['extra'] as List?) ?? const [];
    final required = (j['extraRequired'] as List?) ?? const [];
    var searchable = false;
    var needsExtra = required.isNotEmpty;
    var genres = <String>[];
    for (final e in extra) {
      if (e is Map) {
        if (e['name'] == 'search') searchable = true;
        if (e['isRequired'] == true) needsExtra = true;
        if (e['name'] == 'genre' && e['options'] is List) {
          genres = (e['options'] as List).map((x) => '$x').toList();
        }
      }
    }
    if (genres.isEmpty && j['genres'] is List) {
      genres = (j['genres'] as List).map((x) => '$x').toList();
    }
    if (required.contains('search')) searchable = true;
    return CatalogDef(
      j['type']?.toString() ?? '',
      j['id']?.toString() ?? '',
      j['name']?.toString() ?? '',
      searchable,
      needsExtra,
      genres,
    );
  }
}

class Addon {
  final String manifestUrl;
  final String base;
  final String id;
  final String name;
  final List<String> resources;
  final List<String> types;
  final List<String> idPrefixes;
  final List<CatalogDef> catalogs;
  final String? logo;
  final String? version;
  final String? description;

  Addon({
    this.logo,
    this.version,
    this.description,
    required this.manifestUrl,
    required this.base,
    required this.id,
    required this.name,
    required this.resources,
    required this.types,
    required this.idPrefixes,
    required this.catalogs,
  });

  static String baseOf(String manifestUrl) {
    var u = manifestUrl.trim();
    if (u.startsWith('stremio://')) u = 'https://${u.substring(10)}';
    if (u.endsWith('/manifest.json')) {
      u = u.substring(0, u.length - '/manifest.json'.length);
    }
    return u;
  }

  factory Addon.fromJson(String manifestUrl, Map<String, dynamic> j) {
    final res = <String>[];
    final prefixes = <String>[];
    for (final r in (j['resources'] as List?) ?? const []) {
      if (r is String) {
        res.add(r);
      } else if (r is Map) {
        res.add(r['name']?.toString() ?? '');
        for (final p in (r['idPrefixes'] as List?) ?? const []) {
          prefixes.add(p.toString());
        }
      }
    }
    for (final p in (j['idPrefixes'] as List?) ?? const []) {
      prefixes.add(p.toString());
    }
    return Addon(
      logo: j['logo']?.toString(),
      version: j['version']?.toString(),
      description: j['description']?.toString(),
      manifestUrl: manifestUrl,
      base: baseOf(manifestUrl),
      id: j['id']?.toString() ?? manifestUrl,
      name: j['name']?.toString() ?? 'Add-on',
      resources: res,
      types: ((j['types'] as List?) ?? const []).map((e) => e.toString()).toList(),
      idPrefixes: prefixes,
      catalogs: ((j['catalogs'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => CatalogDef.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }

  bool provides(String resource) => resources.contains(resource);

  bool supportsId(String id) =>
      idPrefixes.isEmpty || idPrefixes.any((p) => id.startsWith(p));
}

class MetaItem {
  final String id;
  final String type;
  final String name;
  final String? poster;
  final String? background;
  final String? logo;
  final String? description;
  final String? releaseInfo;
  final String? imdbRating;
  final List<String> genres;
  final List<Episode> videos;

  /// YouTube ids of trailers (from Cinemeta's trailers / trailerStreams).
  final List<String> trailers;

  MetaItem({
    this.trailers = const [],
    required this.id,
    required this.type,
    required this.name,
    this.poster,
    this.background,
    this.logo,
    this.description,
    this.releaseInfo,
    this.imdbRating,
    this.genres = const [],
    this.videos = const [],
  });

  factory MetaItem.fromJson(Map<String, dynamic> j) => MetaItem(
        id: j['id']?.toString() ?? '',
        type: j['type']?.toString() ?? 'movie',
        name: j['name']?.toString() ?? '',
        poster: j['poster']?.toString(),
        background: j['background']?.toString(),
        logo: j['logo']?.toString(),
        description: j['description']?.toString(),
        releaseInfo: j['releaseInfo']?.toString() ?? j['year']?.toString(),
        imdbRating: j['imdbRating']?.toString(),
        genres: ((j['genres'] as List?) ?? const []).map((e) => e.toString()).toList(),
        trailers: [
          for (final t in ((j['trailerStreams'] as List?) ?? const []).whereType<Map>())
            if (t['ytId'] != null) '${t['ytId']}',
          for (final t in ((j['trailers'] as List?) ?? const []).whereType<Map>())
            if (t['source'] != null) '${t['source']}',
        ].toSet().toList(),
        videos: ((j['videos'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => Episode.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

class Episode {
  final String id;
  final String title;
  final int season;
  final int episode;
  final String? thumbnail;
  final String? overview;
  final DateTime? released;

  Episode({
    this.released,
    required this.id,
    required this.title,
    required this.season,
    required this.episode,
    this.thumbnail,
    this.overview,
  });

  factory Episode.fromJson(Map<String, dynamic> j) => Episode(
        id: j['id']?.toString() ?? '',
        title: (j['name'] ?? j['title'] ?? '').toString(),
        season: int.tryParse('${j['season'] ?? 0}') ?? 0,
        episode: int.tryParse('${j['episode'] ?? j['number'] ?? 0}') ?? 0,
        thumbnail: j['thumbnail']?.toString(),
        overview: (j['overview'] ?? j['description'])?.toString(),
        released: DateTime.tryParse('${j['released'] ?? j['firstAired'] ?? ''}'),
      );
}

class StreamItem {
  final String addonName;
  final String name;
  final String title;
  final String? url;
  final Map<String, String> headers;

  /// For sources that must prepare a link first (TorBox): returns the URL.
  final Future<String?> Function()? resolver;

  /// 4 = 4K, 3 = 1080p, 2 = 720p, 1 = 480p, 0 = unknown.
  final int rank;
  final int sizeBytes;

  StreamItem({
    this.rank = 0,
    this.sizeBytes = 0,
    required this.addonName,
    required this.name,
    required this.title,
    this.url,
    this.headers = const {},
    this.resolver,
  });

  bool get playable => (url != null && url!.startsWith('http')) || resolver != null;

  Future<String?> resolveUrl() async => url ?? await resolver?.call();

  factory StreamItem.fromJson(String addonName, Map<String, dynamic> j) {
    final headers = <String, String>{};
    final hints = j['behaviorHints'];
    if (hints is Map) {
      final proxy = hints['proxyHeaders'];
      if (proxy is Map && proxy['request'] is Map) {
        (proxy['request'] as Map).forEach((k, v) => headers['$k'] = '$v');
      }
    }
    final url = j['url']?.toString();
    // Comet (ElfHosted) / Torrentio give a "playback" link that turns into the
    // real file link on first use, and Comet locks it to the connection that
    // asked. The app resolves it itself (same connection that listed the
    // streams) and hands the player the final file link.
    final viaRedirect = url != null && RegExp(r'/(playback|resolve)/').hasMatch(url);
    final label = '${j['name'] ?? ''} ${j['title'] ?? j['description'] ?? ''}'.toLowerCase();
    final quality = RegExp(r'2160|4k|uhd').hasMatch(label)
        ? 4
        : label.contains('1080')
            ? 3
            : label.contains('720')
                ? 2
                : 1;
    return StreamItem(
      rank: quality,
      addonName: addonName,
      name: (j['name'] ?? addonName).toString(),
      title: (j['title'] ?? j['description'] ?? '').toString(),
      url: viaRedirect ? null : url,
      headers: headers,
      resolver: viaRedirect ? () => followRedirects(url, headers) : null,
    );
  }
}


/// Follows the add-on's playback link to the final file link (up to 5 hops).
/// Falls back to the original link if anything goes wrong.
Future<String?> followRedirects(String url, Map<String, String> headers) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  var current = Uri.parse(url);
  try {
    for (var i = 0; i < 5; i++) {
      final req = await client.getUrl(current).timeout(const Duration(seconds: 20));
      req.followRedirects = false;
      headers.forEach(req.headers.set);
      final res = await req.close().timeout(const Duration(seconds: 60));
      final loc = res.headers.value(HttpHeaders.locationHeader);
      res.listen(null).cancel(); // don't download the video here
      if (res.isRedirect && loc != null) {
        current = current.resolve(loc);
        continue;
      }
      if (res.statusCode >= 400) return url;
      return current.toString();
    }
    return current.toString();
  } catch (_) {
    return url;
  } finally {
    client.close(force: true);
  }
}
