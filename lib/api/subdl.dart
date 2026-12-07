import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:http/http.dart' as http;

import '../data/settings_store.dart';

class SubdlItem {
  final String label;
  final String lang; // "ara" / "eng"
  final String zipUrl;
  SubdlItem(this.label, this.lang, this.zipUrl);
}

/// SubDL subtitles, built in. Needs the user's free SubDL API key.
class Subdl {
  static const _api = 'https://api.subdl.com/api/v1/subtitles';
  static const _dl = 'https://dl.subdl.com';

  /// Words shared between the subtitle's release name and the playing file
  /// (group, source, resolution): a closer match is usually in sync.
  static int matchScore(String release, String? file) {
    if (file == null || file.isEmpty) return 0;
    Set<String> words(String s) => s
        .toLowerCase()
        .split(RegExp(r'[^a-z0-9]+'))
        .where((w) => w.length > 1)
        .toSet();
    final a = words(release), b = words(file);
    var score = a.intersection(b).length;
    for (final key in const ['web-dl', 'webrip', 'bluray', 'hdtv', 'amzn', 'nf', 'dsnp', 'hmax']) {
      final k = key.replaceAll('-', '');
      if (release.toLowerCase().replaceAll('-', '').contains(k) &&
          file.toLowerCase().replaceAll('-', '').contains(k)) {
        score += 3;
      }
    }
    return score;
  }

  static Future<List<SubdlItem>> find(String type, String videoId, {String? filename}) async {
    final key = await SettingsStore.instance.subdlKey();
    if (key == null) return const [];
    final parts = videoId.split(':');
    final q = <String, String>{
      'api_key': key,
      'imdb_id': parts.first,
      'type': type == 'movie' ? 'movie' : 'tv',
      'languages': 'AR,EN',
      'subs_per_page': '30',
      if (parts.length >= 3) 'season_number': parts[1],
      if (parts.length >= 3) 'episode_number': parts[2],
    };
    try {
      final r = await http
          .get(Uri.parse(_api).replace(queryParameters: q))
          .timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) return const [];
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      final list = (j is Map ? j['subtitles'] : null) as List? ?? const [];
      final out = <SubdlItem>[];
      for (final s in list.whereType<Map>()) {
        final url = s['url']?.toString();
        if (url == null) continue;
        final lang = '${s['lang'] ?? s['language'] ?? ''}'.toLowerCase();
        final ar = lang.startsWith('ar');
        final name = '${s['release_name'] ?? s['name'] ?? ''}';
        out.add(SubdlItem('SubDL · ${ar ? 'العربية' : 'English'} · $name', ar ? 'ara' : 'eng',
            url.startsWith('http') ? url : '$_dl$url'));
      }
      out.sort((a, b) {
        final l = (a.lang == 'ara' ? 0 : 1).compareTo(b.lang == 'ara' ? 0 : 1);
        if (l != 0) return l;
        return matchScore(b.label, filename).compareTo(matchScore(a.label, filename));
      });
      return out;
    } catch (_) {
      return const [];
    }
  }

  /// Downloads the zip and returns the subtitle text (SRT/ASS/VTT).
  static Future<String?> fetchText(SubdlItem item, {int? season, int? episode}) async {
    try {
      final r = await http.get(Uri.parse(item.zipUrl)).timeout(const Duration(seconds: 30));
      if (r.statusCode != 200) return null;
      final archive = ZipDecoder().decodeBytes(r.bodyBytes);
      final files = archive.files
          .where((f) => f.isFile && RegExp(r'\.(srt|ass|ssa|vtt)$', caseSensitive: false).hasMatch(f.name))
          .toList();
      if (files.isEmpty) return null;
      var pick = files.first;
      if (season != null && episode != null && files.length > 1) {
        final re = RegExp('s0*${season}e0*${episode}(?!\\d)', caseSensitive: false);
        pick = files.firstWhere((f) => re.hasMatch(f.name), orElse: () => files.first);
      }
      return decodeText(pick.content as List<int>);
    } catch (_) {
      return null;
    }
  }

  /// UTF-8 when valid, otherwise Windows-1256 (common for Arabic subtitles).
  static String decodeText(List<int> bytes) {
    try {
      var s = utf8.decode(bytes);
      if (s.startsWith('﻿')) s = s.substring(1);
      return s;
    } catch (_) {
      final sb = StringBuffer();
      for (final b in bytes) {
        sb.writeCharCode(b < 128 ? b : _cp1256[b - 128]);
      }
      return sb.toString();
    }
  }

  static const _cp1256 = [8364,1662,8218,402,8222,8230,8224,8225,710,8240,1657,8249,338,1670,1688,1672,1711,8216,8217,8220,8221,8226,8211,8212,1705,8482,1681,8250,339,8204,8205,1722,160,1548,162,163,164,165,166,167,168,169,1726,171,172,173,174,175,176,177,178,179,180,181,182,183,184,185,1563,187,188,189,190,1567,1729,1569,1570,1571,1572,1573,1574,1575,1576,1577,1578,1579,1580,1581,1582,1583,1584,1585,1586,1587,1588,1589,1590,215,1591,1592,1593,1594,1600,1601,1602,1603,224,1604,226,1605,1606,1607,1608,231,232,233,234,235,1609,1610,238,239,1611,1612,1613,1614,244,1615,1616,247,1617,249,1618,251,252,8206,8207,1746];
}
