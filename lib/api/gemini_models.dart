import 'dart:convert';

import 'package:http/http.dart' as http;

/// Finds Gemini models that work with your key right now, newest first.
/// Google retires model names often, so the list is read from Google itself.
class GeminiModels {
  static List<String>? _cache;
  static String? _cacheKey;

  static Future<List<String>> forKey(String key) async {
    if (_cache != null && _cacheKey == key) return _cache!;
    final found = <String>[];
    try {
      final r = await http.get(
        Uri.parse('https://generativelanguage.googleapis.com/v1beta/models?pageSize=200'),
        headers: {'x-goog-api-key': key},
      ).timeout(const Duration(seconds: 15));
      if (r.statusCode == 200) {
        final models = (jsonDecode(utf8.decode(r.bodyBytes))['models'] as List?) ?? const [];
        for (final m in models.whereType<Map>()) {
          final name = '${m['name'] ?? ''}'.replaceFirst('models/', '');
          final methods = (m['supportedGenerationMethods'] as List?) ?? const [];
          if (!methods.contains('generateContent')) continue;
          if (!name.contains('flash')) continue;
          if (RegExp(r'image|tts|audio|live|embedding|vision|thinking').hasMatch(name)) continue;
          found.add(name);
        }
      }
    } catch (_) {}
    double ver(String n) => double.tryParse(RegExp(r'(\d+(?:\.\d+)?)').firstMatch(n)?.group(1) ?? '') ?? 0;
    int stable(String n) => RegExp(r'preview|exp').hasMatch(n) ? 1 : 0;
    found.sort((a, b) {
      final v = ver(b).compareTo(ver(a));
      if (v != 0) return v;
      final s = stable(a).compareTo(stable(b));
      if (s != 0) return s;
      return (a.contains('lite') ? 1 : 0).compareTo(b.contains('lite') ? 1 : 0);
    });
    final out = [
      ...found.take(6),
      'gemini-flash-latest',
      'gemini-flash-lite-latest',
      'gemini-3.5-flash-lite',
      'gemini-3.5-flash',
      'gemini-3.8-flash',
    ].toSet().toList();
    _cache = out;
    _cacheKey = key;
    return out;
  }

  static void drop(String model) => _cache?.remove(model);

  /// When Google answers "use models/X instead", remember X.
  static String? suggested(String errorMessage) =>
      RegExp(r'use models/([a-z0-9.\-]+)').firstMatch(errorMessage)?.group(1);

  static void prefer(String key, String model) {
    final l = [model, ...?_cache?.where((m) => m != model)];
    _cache = l;
    _cacheKey = key;
  }
}
