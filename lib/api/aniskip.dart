import 'dart:convert';

import 'package:http/http.dart' as http;

/// Opening / ending times for anime episodes from AniSkip (community data).
class AniSkip {
  AniSkip._();
  static final AniSkip instance = AniSkip._();
  final _mal = <String, Future<int?>>{};

  Future<Map?> _get(String url) async {
    try {
      final r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 10));
      if (r.statusCode != 200) return null;
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      return j is Map ? j : (j is List && j.isNotEmpty && j.first is Map ? j.first as Map : null);
    } catch (_) {
      return null;
    }
  }

  /// MyAnimeList id for a Kitsu id (or a single-season IMDb anime).
  Future<int?> _malId(String metaId) => _mal.putIfAbsent(metaId, () async {
        Map? j;
        if (metaId.startsWith('kitsu:')) {
          j = await _get('https://arm.haglund.dev/api/v2/ids?source=kitsu&id=${metaId.split(':')[1]}');
        } else if (metaId.startsWith('tt')) {
          j = await _get('https://arm.haglund.dev/api/v2/imdb?id=$metaId');
        }
        final v = j?['myanimelist'];
        return v is num ? v.toInt() : null;
      });

  /// Returns {"op": (start, end), "ed": (start, end)} in seconds.
  Future<Map<String, (double, double)>> times(String metaId, String videoId, Duration length) async {
    final parts = videoId.split(':');
    final ep = int.tryParse(parts.last);
    if (parts.length < 2 || ep == null) return const {};
    // For IMDb ids only season 1 maps cleanly to one MAL entry.
    if (metaId.startsWith('tt') && (parts.length < 3 || parts[1] != '1')) return const {};
    final mal = await _malId(metaId);
    if (mal == null) return const {};
    final j = await _get('https://api.aniskip.com/v2/skip-times/$mal/$ep'
        '?types=op&types=ed&episodeLength=${length.inSeconds}');
    final out = <String, (double, double)>{};
    for (final r in ((j?['results'] as List?) ?? const []).whereType<Map>()) {
      final i = r['interval'] as Map?;
      final t = '${r['skipType']}';
      if (i == null || out.containsKey(t)) continue;
      out[t] = ((i['startTime'] as num).toDouble(), (i['endTime'] as num).toDouble());
    }
    return out;
  }
}
