import 'dart:convert';

import 'package:http/http.dart' as http;

import 'gemini_models.dart';

import '../data/settings_store.dart';
import 'ratings.dart';

/// Quick live checks so the settings screen can say which keys work.
class KeyCheck {
  static Future<String> tmdb() async {
    final key = await SettingsStore.instance.tmdbKey();
    if (key == null) return 'ما فيه مفتاح';
    final bearer = key.length > 40;
    try {
      final uri = Uri.parse('https://api.themoviedb.org/3/find/tt0816692').replace(queryParameters: {
        'external_source': 'imdb_id',
        'language': 'ar-SA',
        if (!bearer) 'api_key': key,
      });
      final r = await http
          .get(uri, headers: bearer ? {'Authorization': 'Bearer $key'} : null)
          .timeout(const Duration(seconds: 12));
      if (r.statusCode == 200) return 'يشتغل ✓';
      return 'ما اشتغل (HTTP ${r.statusCode})';
    } catch (e) {
      return 'ما قدرت أوصل لـ TMDB';
    }
  }

  static Future<String> gemini() async {
    final key = await SettingsStore.instance.geminiKey();
    if (key == null) return 'ما فيه مفتاح';
    String last = '';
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
                      {'text': 'Reply with the single word: OK'}
                    ]
                  }
                ]
              }),
            )
            .timeout(const Duration(seconds: 20));
        if (r.statusCode == 200) {
          GeminiModels.prefer(key, model);
          return 'يشتغل ✓ ($model)';
        }
        final j = jsonDecode(utf8.decode(r.bodyBytes));
        final msg = '${j['error']?['message'] ?? ''}';
        last = 'HTTP ${r.statusCode}: $msg';
        final s = GeminiModels.suggested(msg);
        if (s != null) {
          models.remove(s);
          models.insert(i + 1, s);
        }
        if (r.statusCode == 404) GeminiModels.drop(model);
      } catch (e) {
        last = 'ما قدرت أوصل لـ Gemini';
      }
    }
    return 'ما اشتغل ($last)';
  }

  static Future<String> mdblist() async {
    final key = await SettingsStore.instance.mdblistKey();
    if (key == null) return 'ما فيه مفتاح';
    RatingsService.instance.reset();
    final r = await RatingsService.instance.get('tt0816692');
    if (r?.tomatoes != null) return 'يشتغل ✓ (Rotten Tomatoes ${r!.tomatoes}%)';
    if (r != null) return 'يرد، بس ما رجّع Rotten Tomatoes';
    return 'ما اشتغل';
  }

  static Future<String> subdl() async {
    final key = await SettingsStore.instance.subdlKey();
    if (key == null) return 'ما فيه مفتاح';
    try {
      final r = await http
          .get(Uri.parse('https://api.subdl.com/api/v1/subtitles').replace(queryParameters: {
            'api_key': key,
            'imdb_id': 'tt0816692',
            'type': 'movie',
            'languages': 'AR',
          }))
          .timeout(const Duration(seconds: 15));
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      if (j is Map && j['status'] == true) return 'يشتغل ✓';
      return 'ما اشتغل (${j is Map ? (j['error'] ?? r.statusCode) : r.statusCode})';
    } catch (_) {
      return 'ما قدرت أوصل لـ SubDL';
    }
  }
}
