import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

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
  Map<String, String>? _disk;
  static const _diskKey = 'ratings_cache_v1';
  int _running = 0;
  final _waiting = <void Function()>[];

  void reset() => _cache.clear();

  Future<Ratings?> get(String imdbId) {
    if (!imdbId.startsWith('tt')) return Future.value(null);
    return _cache.putIfAbsent(imdbId, () => _cachedOrFetch(imdbId));
  }

  Future<Ratings?> _cachedOrFetch(String id) async {
    final key = await SettingsStore.instance.mdblistKey();
    if (key == null) return null;
    final p = await SharedPreferences.getInstance();
    _disk ??= Map<String, String>.from(jsonDecode(p.getString(_diskKey) ?? '{}') as Map);
    final hit = _disk![id];
    if (hit != null) {
      final parts = hit.split('|');
      final age = DateTime.now().millisecondsSinceEpoch - (int.tryParse(parts[2]) ?? 0);
      if (age < const Duration(days: 7).inMilliseconds) {
        return Ratings(
            imdb: parts[0].isEmpty ? null : parts[0], tomatoes: int.tryParse(parts[1]));
      }
    }
    // At most 2 requests at a time, so scrolling stays smooth.
    if (_running >= 2) {
      final c = Completer<void>();
      _waiting.add(c.complete);
      await c.future;
    }
    _running++;
    try {
      final r = await _fetch(id, key);
      if (r != null) {
        _disk![id] = '${r.imdb ?? ''}|${r.tomatoes ?? ''}|${DateTime.now().millisecondsSinceEpoch}';
        if (_disk!.length > 3000) _disk!.remove(_disk!.keys.first);
        _saveSoon(p);
      }
      return r;
    } finally {
      _running--;
      if (_waiting.isNotEmpty) _waiting.removeAt(0)();
    }
  }

  Timer? _saveTimer;
  void _saveSoon(SharedPreferences p) {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 3), () => p.setString(_diskKey, jsonEncode(_disk)));
  }

  Future<Ratings?> _fetch(String id, String key) async {
    final urls = [
      'https://api.mdblist.com/imdb/$id?apikey=${Uri.encodeComponent(key)}',
      'https://mdblist.com/api/?apikey=${Uri.encodeComponent(key)}&i=$id',
    ];
    for (final u in urls) {
      try {
        final r = await http.get(Uri.parse(u)).timeout(const Duration(seconds: 12));
        if (r.statusCode != 200) continue;
        final j = jsonDecode(utf8.decode(r.bodyBytes));
        final parsed = parse(j);
        if (parsed != null) return parsed;
      } catch (_) {}
    }
    return null;
  }

  static Ratings? parse(dynamic j) {
    if (j is! Map) return null;
    String? imdb;
    int? rt;
    for (final x in (j['ratings'] as List? ?? const []).whereType<Map>()) {
      final src = '${x['source']}'.toLowerCase();
      final v = x['value'];
      if (src == 'imdb' && v != null) imdb = '$v';
      if ((src == 'tomatoes' || src == 'rottentomatoes') && v is num && v > 0) rt = v.round();
    }
    if (imdb == null && rt == null) return null;
    return Ratings(imdb: imdb, tomatoes: rt);
  }
}
