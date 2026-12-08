import 'dart:convert';

import 'package:http/http.dart' as http;

import '../data/settings_store.dart';
import 'models.dart';

/// Your own MDBList lists plus the most popular public ones.
class MdbLists {
  MdbLists._();
  static final MdbLists instance = MdbLists._();

  Future<dynamic> _get(String path) async {
    final key = await SettingsStore.instance.mdblistKey();
    if (key == null) return null;
    try {
      final sep = path.contains('?') ? '&' : '?';
      final r = await http
          .get(Uri.parse('https://api.mdblist.com$path${sep}apikey=$key'))
          .timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) return null;
      return jsonDecode(utf8.decode(r.bodyBytes));
    } catch (_) {
      return null;
    }
  }

  /// (id, name, item count, mine?)
  Future<List<(int, String, int, bool)>> lists() async {
    final r = await Future.wait([_get('/lists/user'), _get('/lists/top')]);
    final out = <(int, String, int, bool)>[];
    for (var i = 0; i < 2; i++) {
      final l = r[i];
      if (l is! List) continue;
      for (final e in l.whereType<Map>().take(i == 0 ? 50 : 20)) {
        final id = e['id'];
        if (id is! num) continue;
        out.add((id.toInt(), '${e['name'] ?? ''}', (e['items'] as num?)?.toInt() ?? 0, i == 0));
      }
    }
    return out;
  }

  Future<List<MetaItem>> items(int listId) async {
    final j = await _get('/lists/$listId/items?limit=200');
    final raw = <Map>[];
    if (j is Map) {
      for (final k in const ['movies', 'shows']) {
        raw.addAll(((j[k] as List?) ?? const []).whereType<Map>());
      }
    } else if (j is List) {
      raw.addAll(j.whereType<Map>());
    }
    final out = <MetaItem>[];
    for (final e in raw) {
      final imdb = '${e['imdb_id'] ?? e['ids']?['imdb'] ?? ''}';
      if (!imdb.startsWith('tt')) continue;
      final kind = '${e['mediatype'] ?? e['type'] ?? 'movie'}';
      out.add(MetaItem(
        id: imdb,
        type: kind == 'show' || kind == 'series' ? 'series' : 'movie',
        name: '${e['title'] ?? ''}',
        poster: 'https://images.metahub.space/poster/medium/$imdb/img',
        background: 'https://images.metahub.space/background/medium/$imdb/img',
      ));
    }
    return out;
  }
}
