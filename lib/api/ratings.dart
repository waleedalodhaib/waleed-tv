import 'dart:convert';

import 'package:http/http.dart' as http;

import '../data/settings_store.dart';

class Ratings {
  final String? imdb; // e.g. "7.8"
  final int? tomatoes; // critics %, e.g. 93
  const Ratings({this.imdb, this.tomatoes});
}

/// Rotten Tomatoes (and IMDb) scores from MDBList, cached in memory.
/// Only used when the user has added a free MDBList key in settings.
class RatingsService {
  RatingsService._();
  static final RatingsService instance = RatingsService._();

  final _cache = <String, Future<Ratings?>>{};

  Future<Ratings?> get(String imdbId) {
    if (!imdbId.startsWith('tt')) return Future.value(null);
    return _cache.putIfAbsent(imdbId, () => _fetch(imdbId));
  }

  Future<Ratings?> _fetch(String id) async {
    final key = await SettingsStore.instance.mdblistKey();
    if (key == null) return null;
    try {
      final r = await http
          .get(Uri.parse('https://mdblist.com/api/?apikey=${Uri.encodeComponent(key)}&i=$id'))
          .timeout(const Duration(seconds: 12));
      if (r.statusCode != 200) return null;
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      if (j is! Map) return null;
      String? imdb;
      int? rt;
      for (final x in (j['ratings'] as List? ?? const []).whereType<Map>()) {
        final src = '${x['source']}'.toLowerCase();
        final v = x['value'];
        if (src == 'imdb' && v != null) imdb = '$v';
        if (src == 'tomatoes' && v is num && v > 0) rt = v.round();
      }
      return Ratings(imdb: imdb, tomatoes: rt);
    } catch (_) {
      return null;
    }
  }
}
