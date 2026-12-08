import 'dart:convert';

import 'package:http/http.dart' as http;

import 'gemini_models.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/settings_store.dart';

/// Arabic descriptions:
/// 1. The official Arabic overview from TMDB (written by people), if it exists.
/// 2. Otherwise an AI translation (Gemini) that keeps the meaning, not word-for-word.
/// 3. Otherwise the original English.
/// Results are cached on the device.
class Translate {
  Translate._();
  static final Translate instance = Translate._();
  static const _prefKey = 'arabic_desc_cache_v2';

  final _mem = <String, Future<String>>{};
  Map<String, String>? _disk;

  /// Forget remembered answers (after a key is added/changed).
  void reset() => _mem.clear();

  static bool _isArabic(String t) => RegExp(r'[؀-ۿ]').hasMatch(t);

  Future<String> describe({
    required String? english,
    String? imdbId,
    String? type,
    int? season,
    int? episode,
  }) {
    final t = (english ?? '').trim();
    final key = '${imdbId ?? ''}|${season ?? ''}|${episode ?? ''}|${_fnv(t)}';
    return _mem.putIfAbsent(key, () => _resolve(key, t, imdbId, type, season, episode));
  }

  static String _fnv(String s) {
    var h = 0x811c9dc5;
    for (final c in s.codeUnits) {
      h ^= c;
      h = (h * 0x01000193) & 0xFFFFFFFF;
    }
    return '${h.toRadixString(16)}_${s.length}';
  }

  Future<String> _resolve(
      String key, String english, String? imdbId, String? type, int? season, int? episode) async {
    if (english.isNotEmpty && _isArabic(english)) return english;
    if (!await SettingsStore.instance.arabicDescriptions()) return english;
    final p = await SharedPreferences.getInstance();
    _disk ??= Map<String, String>.from(jsonDecode(p.getString(_prefKey) ?? '{}') as Map);
    final hit = _disk![key];
    if (hit != null) return hit;

    String? out;
    if (imdbId != null && imdbId.startsWith('tt')) {
      out = await _tmdb(imdbId, type, season, episode);
    }
    if ((out == null || out.isEmpty) && english.isNotEmpty) out = await _gemini(english);
    if (out == null || out.trim().isEmpty) return english;

    _disk![key] = out;
    if (_disk!.length > 2000) _disk!.remove(_disk!.keys.first);
    await p.setString(_prefKey, jsonEncode(_disk));
    return out;
  }

  // ---------- TMDB (official Arabic overview) ----------

  Future<String?> _tmdb(String imdbId, String? type, int? season, int? episode) async {
    final key = await SettingsStore.instance.tmdbKey();
    if (key == null) return null;
    final bearer = key.length > 40; // v4 read token vs v3 api key
    Future<Map?> get(String path, [Map<String, String> q = const {}]) async {
      final uri = Uri.parse('https://api.themoviedb.org/3$path').replace(queryParameters: {
        'language': 'ar-SA',
        if (!bearer) 'api_key': key,
        ...q,
      });
      final r = await http
          .get(uri, headers: bearer ? {'Authorization': 'Bearer $key'} : null)
          .timeout(const Duration(seconds: 12));
      if (r.statusCode != 200) return null;
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      return j is Map ? j : null;
    }

    try {
      final found = await get('/find/$imdbId', {'external_source': 'imdb_id'});
      if (found == null) return null;
      final isTv = type != 'movie';
      final list = (found[isTv ? 'tv_results' : 'movie_results'] as List?) ?? const [];
      if (list.isEmpty) return null;
      final item = list.first as Map;
      if (season != null && episode != null && isTv) {
        final ep = await get('/tv/${item['id']}/season/$season/episode/$episode');
        final o = '${ep?['overview'] ?? ''}'.trim();
        return o.isEmpty ? null : o;
      }
      final o = '${item['overview'] ?? ''}'.trim();
      return o.isEmpty ? null : o;
    } catch (_) {
      return null;
    }
  }

  // ---------- Gemini (meaning-based AI translation) ----------

  Future<String?> _gemini(String english) async {
    final key = await SettingsStore.instance.geminiKey();
    if (key == null) return null;
    final prompt = 'ترجم وصف الفيلم أو المسلسل التالي إلى العربية الفصحى بأسلوب طبيعي وسلس، '
        'كأنه مكتوب بالعربية من الأساس. انقل المعنى لا الكلمات، وتجنّب الترجمة الحرفية، '
        'واترك أسماء الأشخاص والأماكن كما تُنطق بالعربية. اكتب الترجمة فقط بدون أي مقدمة.\n\n$english';
    final models = [...await GeminiModels.forKey(key)];
    for (var i = 0; i < models.length && i < 12; i++) {
      final model = models[i];
      try {
        final r = await http
            .post(
              Uri.parse(
                  'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent'),
              headers: {'Content-Type': 'application/json', 'x-goog-api-key': key},
              body: jsonEncode({
                'contents': [
                  {
                    'parts': [
                      {'text': prompt}
                    ]
                  }
                ],
                'generationConfig': {'temperature': 0.3},
              }),
            )
            .timeout(const Duration(seconds: 20));
        final j = jsonDecode(utf8.decode(r.bodyBytes));
        if (r.statusCode != 200) {
          final s = GeminiModels.suggested('${j['error']?['message'] ?? ''}');
          if (s != null) {
          models.remove(s);
          models.insert(i + 1, s);
        }
        if (r.statusCode == 404) GeminiModels.drop(model);
          continue;
        }
        GeminiModels.prefer(key, model);
        final parts = j['candidates']?[0]?['content']?['parts'] as List?;
        final text = parts?.map((p) => '${p['text'] ?? ''}').join().trim();
        if (text != null && text.isNotEmpty) return text;
      } catch (_) {}
    }
    return null;
  }
}
