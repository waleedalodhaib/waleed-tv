import 'dart:convert';

import 'package:http/http.dart' as http;

class LiveChannel {
  final String name, url, group;
  final String? logo;
  LiveChannel(this.name, this.url, this.group, this.logo);
}

/// Reads an M3U playlist (live channels).
class LiveTv {
  static Future<List<LiveChannel>> load(String playlistUrl) async {
    final r = await http.get(Uri.parse(playlistUrl)).timeout(const Duration(seconds: 25));
    if (r.statusCode != 200) throw 'HTTP ${r.statusCode}';
    final text = utf8.decode(r.bodyBytes, allowMalformed: true);
    final out = <LiveChannel>[];
    String? name, logo, group;
    for (final raw in const LineSplitter().convert(text)) {
      final line = raw.trim();
      if (line.startsWith('#EXTINF')) {
        logo = RegExp(r'tvg-logo="([^"]*)"').firstMatch(line)?.group(1);
        group = RegExp(r'group-title="([^"]*)"').firstMatch(line)?.group(1);
        final comma = line.lastIndexOf(',');
        name = comma >= 0 ? line.substring(comma + 1).trim() : null;
      } else if (line.isNotEmpty && !line.startsWith('#')) {
        out.add(LiveChannel(name ?? line, line, (group == null || group.isEmpty) ? 'قنوات' : group,
            (logo == null || logo.isEmpty) ? null : logo));
        name = logo = group = null;
      }
    }
    return out;
  }
}
