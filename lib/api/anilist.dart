import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Anime score (out of 10) from AniList. Crunchyroll has no public ratings
/// API, so AniList (the largest open anime database) is used instead.
class AniListScore {
  AniListScore._();
  static final AniListScore instance = AniListScore._();
  final _mem = <String, Future<String?>>{};

  Future<Map?> _arm(String url) async {
    try {
      final r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 10));
      if (r.statusCode != 200) return null;
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      return j is Map ? j : (j is List && j.isNotEmpty && j.first is Map ? j.first as Map : null);
    } catch (_) {
      return null;
    }
  }

  Future<String?> get(String id) => _mem.putIfAbsent(id, () async {
        final p = await SharedPreferences.getInstance();
        final key = 'anilist_score_$id';
        final cached = p.getString(key);
        final at = p.getInt('${key}_at') ?? 0;
        if (cached != null && DateTime.now().millisecondsSinceEpoch - at < 7 * 86400000) {
          return cached.isEmpty ? null : cached;
        }
        Map? ids;
        if (id.startsWith('kitsu:')) {
          ids = await _arm('https://arm.haglund.dev/api/v2/ids?source=kitsu&id=${id.split(':')[1]}');
        } else if (id.startsWith('tt')) {
          ids = await _arm('https://arm.haglund.dev/api/v2/imdb?id=$id');
        }
        final ani = ids?['anilist'];
        String? out;
        if (ani is num) {
          try {
            final r = await http
                .post(Uri.parse('https://graphql.anilist.co'),
                    headers: {'Content-Type': 'application/json', 'Accept': 'application/json'},
                    body: jsonEncode({
                      'query': 'query(\$id:Int){Media(id:\$id){averageScore}}',
                      'variables': {'id': ani.toInt()},
                    }))
                .timeout(const Duration(seconds: 10));
            final s = (jsonDecode(r.body) as Map)['data']?['Media']?['averageScore'];
            if (s is num && s > 0) out = (s / 10).toStringAsFixed(1);
          } catch (_) {}
        }
        await p.setString(key, out ?? '');
        await p.setInt('${key}_at', DateTime.now().millisecondsSinceEpoch);
        return out;
      });
}
