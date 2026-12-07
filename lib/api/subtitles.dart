import 'dart:convert';

import 'package:http/http.dart' as http;

import '../data/settings_store.dart';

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

/// Subtitle Sync (subtitlesync.stream): subtitles timed to the exact file.
/// Uses the user's own add-on link (it holds their sources/keys), called
/// internally with the file name of what is playing.
class SubtitleSync {
  static Future<List<SubtitleItem>> find(
      String type, String videoId, String? filename, int? sizeBytes) async {
    final link = await SettingsStore.instance.subSyncLink();
    if (link == null) return const [];
    var base = link.trim();
    if (base.startsWith('stremio://')) base = 'https://${base.substring(10)}';
    if (base.endsWith('/manifest.json')) base = base.substring(0, base.length - 14);
    final extra = <String>[
      if (filename != null && filename.isNotEmpty) 'filename=${Uri.encodeComponent(filename)}',
      if (sizeBytes != null && sizeBytes > 0) 'videoSize=$sizeBytes',
    ].join('&');
    final url =
        '$base/subtitles/$type/${Uri.encodeComponent(videoId)}${extra.isEmpty ? '' : '/$extra'}.json';
    try {
      final r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 25));
      if (r.statusCode != 200) return const [];
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      final list = (j is Map ? j['subtitles'] : null) as List? ?? const [];
      final out = <SubtitleItem>[];
      var n = 0;
      for (final s in list.whereType<Map>()) {
        final u = s['url']?.toString();
        if (u == null) continue;
        final raw = '${s['lang'] ?? ''}'.toLowerCase();
        final lang = raw.startsWith('ar') ? 'ara' : raw.startsWith('en') ? 'eng' : raw;
        n++;
        final name = lang == 'ara' ? 'العربية' : lang == 'eng' ? 'English' : raw;
        out.add(SubtitleItem(u, lang, 'Subtitle Sync · $name $n'));
      }
      out.sort((a, b) => (a.lang == 'ara' ? 0 : 1).compareTo(b.lang == 'ara' ? 0 : 1));
      return out;
    } catch (_) {
      return const [];
    }
  }
}
