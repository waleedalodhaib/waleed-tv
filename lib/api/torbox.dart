import 'dart:convert';

import 'package:http/http.dart' as http;

import '../data/settings_store.dart';
import 'doh_client.dart';
import 'models.dart';

/// TorBox links, built into the app.
///
/// TorBox retired its public search API, so the search for a title runs on
/// two well-known indexers (Comet and Torrentio), set up inside the app with
/// the user's TorBox key. Only links TorBox already has ready (cached) are
/// kept; playing one goes straight to TorBox.
class TorBox {
  TorBox._();
  static final TorBox instance = TorBox._();

  static const _api = 'https://api.torbox.app/v1/api';

  final _client = http.Client();

  Map<String, String> _auth(String key) => {'Authorization': 'Bearer $key'};

  Future<bool> hasKey() async => (await SettingsStore.instance.torboxKey()) != null;

  /// Why the last search returned nothing (shown on the links screen).
  String? lastMessage;

  /// Reads the account. Returns null if the key is rejected / unreachable.
  Future<Map?> account(String key) async {
    try {
      final r = await _getWithDns(Uri.parse('$_api/user/me'), headers: _auth(key));
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      if (j is Map && j['success'] == true && j['data'] is Map) return j['data'] as Map;
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<bool> validate(String key) async => (await account(key)) != null;

  /// [videoId] is "tt123" for a movie or "tt123:1:2" for an episode.
  Future<List<StreamItem>> streams(String videoId) async {
    lastMessage = null;
    final key = await SettingsStore.instance.torboxKey();
    if (key == null) {
      lastMessage = 'ما فيه مفتاح TorBox محفوظ. روح للإعدادات وأضفه.';
      return const [];
    }
    final type = videoId.contains(':') ? 'series' : 'movie';
    final id = Uri.encodeComponent(videoId);

    final cometCfg = base64.encode(utf8.encode(jsonEncode({
      'debridService': 'torbox',
      'debridApiKey': key,
      'cachedOnly': true,
      'removeTrash': true,
      'maxResultsPerResolution': 0,
      'resultFormat': ['all'],
    })));
    final sources = <String, String>{
      'Comet': 'https://comet.elfhosted.com/$cometCfg/stream/$type/$id.json',
      'Torrentio':
          'https://torrentio.strem.fun/sort=qualitysize%7Ctorbox=$key/stream/$type/$id.json',
    };

    var failed = 0;
    final lists = await Future.wait(sources.entries.map((e) async {
      try {
        final r = await _getWithDns(Uri.parse(e.value));
        if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
        final j = jsonDecode(utf8.decode(r.bodyBytes));
        final raw = (j is Map ? j['streams'] : null) as List? ?? const [];
        return raw
            .whereType<Map>()
            .map((m) => _toItem(e.key, m))
            .whereType<StreamItem>()
            .toList();
      } catch (_) {
        failed++;
        return <StreamItem>[];
      }
    }));

    final seen = <String>{};
    final out = <StreamItem>[];
    for (final s in lists.expand((l) => l)) {
      final k = '${s.rank}|${s.sizeBytes}|${s.title.split('\n').first.toLowerCase()}';
      if (seen.add(k)) out.add(s);
    }
    out.sort((a, b) {
      final r = b.rank.compareTo(a.rank);
      return r != 0 ? r : b.sizeBytes.compareTo(a.sizeBytes);
    });
    if (out.isEmpty) {
      lastMessage = failed == sources.length
          ? 'ما قدرت أوصل لمصادر البحث. تأكد من الإنترنت وجرّب بعد شوي.'
          : 'ما لقيت روابط جاهزة في TorBox لهذا العنوان.';
    }
    return out;
  }

  /// GET that falls back to encrypted DNS when the local DNS can't resolve.
  Future<http.Response> _getWithDns(Uri uri, {Map<String, String>? headers}) async {
    try {
      return await _client.get(uri, headers: headers).timeout(const Duration(seconds: 30));
    } catch (e) {
      if (!'$e'.contains('host lookup')) rethrow;
      return DohClient.instance.client
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 30));
    }
  }

  StreamItem? _toItem(String source, Map m) {
    final url = m['url']?.toString();
    if (url == null || !url.startsWith('http')) return null;
    final name = '${m['name'] ?? ''}';
    final desc = '${m['description'] ?? m['title'] ?? ''}';
    // Torrentio marks TorBox-ready results with "+" (e.g. [TB+]); skip the rest.
    if (source == 'Torrentio' && !name.contains('+')) return null;
    final text = '$name $desc'.toLowerCase();
    final rank = text.contains('2160') || text.contains('4k')
        ? 4
        : text.contains('1080')
            ? 3
            : text.contains('720')
                ? 2
                : text.contains('480')
                    ? 1
                    : 0;
    final res = const {4: '4K', 3: '1080p', 2: '720p', 1: '480p'}[rank] ?? '—';
    final lines = desc.split('\n').where((l) => l.trim().isNotEmpty).take(3).toList();
    return StreamItem(
      rank: rank,
      sizeBytes: _parseSize(desc),
      addonName: 'TorBox',
      name: 'TorBox ⚡\n$res',
      title: lines.join('\n'),
      url: url,
    );
  }

  static int _parseSize(String s) {
    final m = RegExp(r'(\d+(?:\.\d+)?)\s*(GB|MB|GiB|MiB)', caseSensitive: false).firstMatch(s);
    if (m == null) return 0;
    final v = double.tryParse(m.group(1)!) ?? 0;
    final gb = m.group(2)!.toLowerCase().startsWith('g');
    return (v * (gb ? 1024 * 1024 * 1024 : 1024 * 1024)).round();
  }
}
