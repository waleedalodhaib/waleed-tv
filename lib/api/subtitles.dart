import 'dart:convert';

import 'package:http/http.dart' as http;

class SubtitleItem {
  final String url;
  final String lang; // ISO 639-2, e.g. "ara", "eng"
  final String label;
  SubtitleItem(this.url, this.lang, this.label);
}

/// Built-in subtitles (OpenSubtitles public catalog), Arabic first.
class Subtitles {
  static const _base = 'https://opensubtitles-v3.strem.io';

  static const _names = {
    'ara': 'العربية',
    'eng': 'English',
    'fre': 'Français',
    'spa': 'Español',
    'tur': 'Türkçe',
    'per': 'فارسي',
    'urd': 'اردو',
  };

  static Future<List<SubtitleItem>> find(String type, String videoId) async {
    try {
      final r = await http
          .get(Uri.parse('$_base/subtitles/$type/${Uri.encodeComponent(videoId)}.json'))
          .timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) return const [];
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      final list = (j is Map ? j['subtitles'] : null) as List? ?? const [];
      final out = <SubtitleItem>[];
      final count = <String, int>{};
      for (final s in list.whereType<Map>()) {
        final url = s['url']?.toString();
        final lang = (s['lang'] ?? '').toString();
        if (url == null || !_names.containsKey(lang)) continue;
        final n = (count[lang] = (count[lang] ?? 0) + 1);
        if (n > 6) continue; // a few per language is enough
        out.add(SubtitleItem(url, lang, '${_names[lang]} $n'));
      }
      const order = ['ara', 'eng'];
      int rank(String l) => order.contains(l) ? order.indexOf(l) : order.length;
      out.sort((a, b) => rank(a.lang).compareTo(rank(b.lang)));
      return out;
    } catch (_) {
      return const [];
    }
  }
}
