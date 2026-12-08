import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import 'models.dart';

/// Trakt: sign in with a code on trakt.tv/activate, send what you finish
/// watching, and read your watchlist + recommendations.
class Trakt {
  Trakt._();
  static final Trakt instance = Trakt._();
  static const _api = 'https://api.trakt.tv';

  bool get available => AppConfig.traktClientId.isNotEmpty;
  final user = ValueNotifier<String?>(null);

  Map<String, String> _headers([String? token]) => {
        'Content-Type': 'application/json',
        'trakt-api-version': '2',
        'trakt-api-key': AppConfig.traktClientId,
        if (token != null) 'Authorization': 'Bearer $token',
      };

  Future<String?> _token() async {
    final p = await SharedPreferences.getInstance();
    final t = p.getString('trakt_token');
    if (t == null) return null;
    final exp = p.getInt('trakt_expires') ?? 0;
    if (DateTime.now().millisecondsSinceEpoch < exp - 86400000) return t;
    // Refresh.
    final r = await http.post(Uri.parse('$_api/oauth/token'),
        headers: _headers(),
        body: jsonEncode({
          'refresh_token': p.getString('trakt_refresh'),
          'client_id': AppConfig.traktClientId,
          if (AppConfig.traktClientSecret.isNotEmpty) 'client_secret': AppConfig.traktClientSecret,
          'redirect_uri': 'urn:ietf:wg:oauth:2.0:oob',
          'grant_type': 'refresh_token',
        }));
    if (r.statusCode != 200) return t;
    await _saveToken(jsonDecode(r.body) as Map);
    return p.getString('trakt_token');
  }

  Future<void> _saveToken(Map j) async {
    final p = await SharedPreferences.getInstance();
    await p.setString('trakt_token', '${j['access_token']}');
    await p.setString('trakt_refresh', '${j['refresh_token']}');
    final created = (j['created_at'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final life = (j['expires_in'] as num?)?.toInt() ?? 7776000;
    await p.setInt('trakt_expires', (created + life) * 1000);
  }

  Future<bool> signedIn() async => (await SharedPreferences.getInstance()).getString('trakt_token') != null;

  Future<void> loadUser() async {
    final t = await _token();
    if (t == null) return;
    try {
      final r = await http.get(Uri.parse('$_api/users/settings'), headers: _headers(t));
      if (r.statusCode == 200) {
        final j = jsonDecode(r.body) as Map;
        user.value = '${j['user']?['username'] ?? ''}';
      }
    } catch (_) {}
  }

  Future<void> signOut() async {
    final p = await SharedPreferences.getInstance();
    for (final k in ['trakt_token', 'trakt_refresh', 'trakt_expires']) {
      await p.remove(k);
    }
    user.value = null;
  }

  /// Step 1: (user code, url, device code, interval seconds, expires seconds).
  Future<(String, String, String, int, int)?> startDeviceLogin() async {
    final r = await http.post(Uri.parse('$_api/oauth/device/code'),
        headers: _headers(), body: jsonEncode({'client_id': AppConfig.traktClientId}));
    if (r.statusCode != 200) return null;
    final j = jsonDecode(r.body) as Map;
    return (
      '${j['user_code']}',
      '${j['verification_url']}',
      '${j['device_code']}',
      (j['interval'] as num?)?.toInt() ?? 5,
      (j['expires_in'] as num?)?.toInt() ?? 600,
    );
  }

  /// Step 2: call every [interval] seconds; true once the code was entered.
  Future<bool?> pollDeviceLogin(String deviceCode) async {
    final r = await http.post(Uri.parse('$_api/oauth/device/token'),
        headers: _headers(),
        body: jsonEncode({
          'code': deviceCode,
          'client_id': AppConfig.traktClientId,
          if (AppConfig.traktClientSecret.isNotEmpty) 'client_secret': AppConfig.traktClientSecret,
        }));
    if (r.statusCode == 200) {
      await _saveToken(jsonDecode(r.body) as Map);
      await loadUser();
      return true;
    }
    if (r.statusCode == 400 || r.statusCode == 429) return null; // still waiting
    return false; // expired / denied
  }

  /// Marks something as watched on Trakt (movie id "tt…", episode "tt…:S:E").
  Future<void> markWatched(String videoId, String type) async {
    if (!available || !videoId.startsWith('tt')) return;
    final t = await _token();
    if (t == null) return;
    final parts = videoId.split(':');
    final now = DateTime.now().toUtc().toIso8601String();
    final Map body = parts.length >= 3
        ? {
            'shows': [
              {
                'ids': {'imdb': parts[0]},
                'seasons': [
                  {
                    'number': int.tryParse(parts[1]) ?? 1,
                    'episodes': [
                      {'number': int.tryParse(parts[2]) ?? 1, 'watched_at': now}
                    ]
                  }
                ]
              }
            ]
          }
        : {
            'movies': [
              {'ids': {'imdb': parts[0]}, 'watched_at': now}
            ]
          };
    try {
      await http.post(Uri.parse('$_api/sync/history'), headers: _headers(t), body: jsonEncode(body));
    } catch (_) {}
  }

  Future<List<MetaItem>> _items(String path) async {
    final t = await _token();
    if (t == null) return const [];
    try {
      final r = await http.get(Uri.parse('$_api$path'), headers: _headers(t));
      if (r.statusCode != 200) return const [];
      final out = <MetaItem>[];
      for (final e in (jsonDecode(r.body) as List).whereType<Map>()) {
        final m = (e['movie'] ?? e['show'] ?? e) as Map;
        final imdb = '${m['ids']?['imdb'] ?? ''}';
        if (!imdb.startsWith('tt')) continue;
        final isShow = e['show'] != null || e['type'] == 'show' || path.contains('/shows');
        out.add(MetaItem(
          id: imdb,
          type: isShow ? 'series' : 'movie',
          name: '${m['title'] ?? ''}',
          poster: 'https://images.metahub.space/poster/medium/$imdb/img',
          background: 'https://images.metahub.space/background/medium/$imdb/img',
        ));
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<List<MetaItem>> watchlist() => _items('/sync/watchlist?sort_by=added&sort_how=desc');

  Future<List<MetaItem>> recommendations() async {
    final r = await Future.wait([
      _items('/recommendations/movies?limit=40&ignore_collected=true'),
      _items('/recommendations/shows?limit=40&ignore_collected=true'),
    ]);
    return [for (var i = 0; i < 40; i++) ...[if (i < r[0].length) r[0][i], if (i < r[1].length) r[1][i]]];
  }

  /// (movies watched, episodes watched, minutes watched)
  Future<(int, int, int)?> stats() async {
    final t = await _token();
    final u = user.value;
    if (t == null || u == null || u.isEmpty) return null;
    try {
      final r = await http.get(Uri.parse('$_api/users/$u/stats'), headers: _headers(t));
      if (r.statusCode != 200) return null;
      final j = jsonDecode(r.body) as Map;
      return (
        (j['movies']?['watched'] as num?)?.toInt() ?? 0,
        (j['episodes']?['watched'] as num?)?.toInt() ?? 0,
        ((j['movies']?['minutes'] as num?)?.toInt() ?? 0) + ((j['episodes']?['minutes'] as num?)?.toInt() ?? 0),
      );
    } catch (_) {
      return null;
    }
  }
}
