import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../data/settings_store.dart';
import 'doh_client.dart';
import 'models.dart';

/// Finds ready-to-play links straight from TorBox (no add-ons):
/// 1. Search API by IMDb id (+ season/episode), cached results only.
/// 2. On play: add the torrent to the account (instant, it is cached),
///    pick the right file, and build a permanent streaming link.
class TorBox {
  TorBox._();
  static final TorBox instance = TorBox._();

  static const _search = 'https://search-api.torbox.app';
  static const _api = 'https://api.torbox.app/v1/api';
  static const _videoExt = ['.mkv', '.mp4', '.avi', '.m4v', '.mov', '.ts', '.webm', '.wmv'];

  final _client = http.Client();

  Map<String, String> _auth(String key) => {'Authorization': 'Bearer $key'};

  Future<bool> hasKey() async => (await SettingsStore.instance.torboxKey()) != null;

  /// Why the last search returned nothing (shown on the links screen).
  String? lastMessage;

  /// Reads the account. Returns null if the key is rejected / unreachable.
  Future<Map?> account(String key) async {
    try {
      final r = await _client
          .get(Uri.parse('$_api/user/me'), headers: _auth(key))
          .timeout(const Duration(seconds: 15));
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      if (j is Map && j['success'] == true && j['data'] is Map) return j['data'] as Map;
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<bool> validate(String key) async => (await account(key)) != null;

  /// videoId is "tt123" for a movie or "tt123:1:2" for an episode.
  Future<List<StreamItem>> streams(String videoId) async {
    lastMessage = null;
    final key = await SettingsStore.instance.torboxKey();
    if (key == null) {
      lastMessage = 'ما فيه مفتاح TorBox محفوظ. روح للإعدادات وأضفه.';
      return const [];
    }
    final parts = videoId.split(':');
    final id = parts.first;
    if (!id.startsWith('tt')) {
      lastMessage = 'هذا العنوان ما له رقم IMDb، فما أقدر أدوّر له في TorBox.';
      return const [];
    }
    final season = parts.length >= 3 ? int.tryParse(parts[1]) : null;
    final episode = parts.length >= 3 ? int.tryParse(parts[2]) : null;

    final q = <String, String>{
      'check_cache': 'true',
      'metadata': 'false',
      if (season != null) 'season': '$season',
      if (episode != null) 'episode': '$episode',
    };
    final uri = Uri.parse('$_search/torrents/imdb_id:$id').replace(queryParameters: q);
    List torrents;
    try {
      final headers = {..._auth(key), 'Accept': 'application/json'};
      http.Response r;
      try {
        r = await _client.get(uri, headers: headers).timeout(const Duration(seconds: 30));
      } on SocketException {
        // The network's DNS doesn't know (or blocks) this address: use encrypted DNS.
        r = await DohClient.instance.client
            .get(uri, headers: headers)
            .timeout(const Duration(seconds: 30));
      } on http.ClientException catch (e) {
        if (!'$e'.contains('host lookup') && !'$e'.contains('SocketException')) rethrow;
        r = await DohClient.instance.client
            .get(uri, headers: headers)
            .timeout(const Duration(seconds: 30));
      }
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      if (r.statusCode == 401 || r.statusCode == 403) {
        lastMessage = 'TorBox رفض المفتاح (${r.statusCode}). تأكد من المفتاح والاشتراك.';
        return const [];
      }
      if (j is Map && j['success'] == false) {
        lastMessage = 'TorBox: ${j['detail'] ?? j['error'] ?? j['message'] ?? r.statusCode}';
        return const [];
      }
      final data = j is Map ? j['data'] : null;
      torrents = (data is Map ? data['torrents'] : null) as List? ?? [];
    } catch (e) {
      lastMessage = 'ما قدرت أوصل لـ TorBox: $e';
      return const [];
    }
    if (torrents.isEmpty) {
      lastMessage = 'TorBox ما لقى أي تورنت لهذا العنوان.';
      return const [];
    }

    final results = <_Result>[];
    final seen = <String>{};
    for (final t in torrents.whereType<Map>()) {
      final hash = '${t['hash'] ?? ''}'.toLowerCase();
      final magnet = t['magnet']?.toString();
      if (hash.isEmpty || !seen.add(hash)) continue;
      if (t.containsKey('cached') && t['cached'] != true) continue;
      final parsed = t['title_parsed_data'] is Map ? t['title_parsed_data'] as Map : const {};
      results.add(_Result(
        hash: hash,
        magnet: (magnet == null || magnet.isEmpty) ? 'magnet:?xt=urn:btih:$hash' : magnet,
        title: '${t['raw_title'] ?? t['title'] ?? ''}',
        resolution: '${parsed['resolution'] ?? ''}',
        quality: '${parsed['quality'] ?? ''}',
        codec: '${parsed['codec'] ?? ''}',
        audio: '${parsed['audio'] ?? ''}',
        size: (t['size'] is num) ? (t['size'] as num).toInt() : int.tryParse('${t['size']}') ?? 0,
      ));
    }
    if (results.isEmpty) {
      lastMessage = 'TorBox لقى ${torrents.length} تورنت، بس ولا واحد منها جاهز للتشغيل الفوري.';
      return const [];
    }
    results.sort((a, b) {
      final r = b.resRank.compareTo(a.resRank);
      return r != 0 ? r : b.size.compareTo(a.size);
    });

    return results
        .map((x) => StreamItem(
              rank: x.resRank,
              addonName: 'TorBox',
              name: 'TorBox\n${x.resolution.isEmpty ? '—' : x.resolution}',
              title: [
                x.title,
                [x.quality, x.codec, x.audio, _fmtSize(x.size)]
                    .where((e) => e.isNotEmpty && e != 'null')
                    .join(' · '),
              ].join('\n'),
              resolver: () => _resolve(key, x, season, episode),
            ))
        .toList();
  }

  Future<String?> _resolve(String key, _Result x, int? season, int? episode) async {
    final id = await _torrentId(key, x);
    if (id == null) return null;
    // Cached torrents are ready immediately; allow a few seconds just in case.
    for (var i = 0; i < 6; i++) {
      final files = await _files(key, id);
      if (files.isNotEmpty) {
        final f = _pickFile(files, season, episode);
        if (f == null) return null;
        return '$_api/torrents/requestdl?token=${Uri.encodeComponent(key)}'
            '&torrent_id=$id&file_id=${f['id']}&redirect=true';
      }
      await Future.delayed(const Duration(seconds: 2));
    }
    return null;
  }

  Future<int?> _torrentId(String key, _Result x) async {
    // Already in the account?
    for (final t in await _myList(key)) {
      if ('${t['hash']}'.toLowerCase() == x.hash) return int.tryParse('${t['id']}');
    }
    try {
      final req = http.MultipartRequest('POST', Uri.parse('$_api/torrents/createtorrent'))
        ..headers.addAll(_auth(key))
        ..fields['magnet'] = x.magnet
        ..fields['seed'] = '3'
        ..fields['allow_zip'] = 'false';
      final res = await http.Response.fromStream(
          await _client.send(req).timeout(const Duration(seconds: 30)));
      final j = jsonDecode(utf8.decode(res.bodyBytes));
      final data = j is Map ? j['data'] : null;
      if (data is Map && data['torrent_id'] != null) {
        return int.tryParse('${data['torrent_id']}');
      }
    } catch (_) {}
    // It may have been added by a parallel request; look again.
    for (final t in await _myList(key)) {
      if ('${t['hash']}'.toLowerCase() == x.hash) return int.tryParse('${t['id']}');
    }
    return null;
  }

  Future<List<Map>> _myList(String key) async {
    try {
      final r = await _client
          .get(Uri.parse('$_api/torrents/mylist?bypass_cache=true'), headers: _auth(key))
          .timeout(const Duration(seconds: 20));
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      final data = j is Map ? j['data'] : null;
      return data is List ? data.whereType<Map>().toList() : const [];
    } catch (_) {
      return const [];
    }
  }

  Future<List<Map>> _files(String key, int id) async {
    try {
      final r = await _client
          .get(Uri.parse('$_api/torrents/mylist?id=$id&bypass_cache=true'), headers: _auth(key))
          .timeout(const Duration(seconds: 20));
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      final data = j is Map ? j['data'] : null;
      final files = data is Map ? data['files'] : null;
      return files is List ? files.whereType<Map>().toList() : const [];
    } catch (_) {
      return const [];
    }
  }

  Map? _pickFile(List<Map> files, int? season, int? episode) {
    bool isVideo(Map f) {
      final n = '${f['name'] ?? f['short_name'] ?? ''}'.toLowerCase();
      if (n.contains('sample')) return false;
      return _videoExt.any(n.endsWith);
    }

    int size(Map f) => (f['size'] is num) ? (f['size'] as num).toInt() : 0;
    final videos = files.where(isVideo).toList()..sort((a, b) => size(b).compareTo(size(a)));
    if (videos.isEmpty) return null;
    if (season != null && episode != null) {
      final s = season, e = episode;
      final patterns = [
        RegExp('s0*$s[ ._-]*e0*$e(?!\\d)', caseSensitive: false),
        RegExp('(?<!\\d)0*${s}x0*$e(?!\\d)', caseSensitive: false),
        RegExp('season[ ._-]*0*$s.*episode[ ._-]*0*$e(?!\\d)', caseSensitive: false),
      ];
      for (final p in patterns) {
        final m = videos.where((f) => p.hasMatch('${f['name'] ?? f['short_name'] ?? ''}'));
        if (m.isNotEmpty) return m.first;
      }
      // Anime-style "- 05" naming, only when the pack has one season.
      final ep = RegExp('(?:^|[ ._-])0*$e(?:v\\d)?(?:[ ._\\[\\(-]|\$)');
      final m = videos.where((f) => ep.hasMatch('${f['short_name'] ?? f['name'] ?? ''}'));
      if (m.length == 1) return m.first;
      return videos.length == 1 ? videos.first : null;
    }
    return videos.first;
  }

  static String _fmtSize(int b) {
    if (b <= 0) return '';
    const gb = 1024 * 1024 * 1024;
    return b >= gb ? '${(b / gb).toStringAsFixed(1)} GB' : '${(b / (1024 * 1024)).round()} MB';
  }
}

class _Result {
  final String hash, magnet, title, resolution, quality, codec, audio;
  final int size;
  _Result({
    required this.hash,
    required this.magnet,
    required this.title,
    required this.resolution,
    required this.quality,
    required this.codec,
    required this.audio,
    required this.size,
  });

  int get resRank {
    final r = resolution.toLowerCase();
    if (r.contains('2160') || r.contains('4k')) return 4;
    if (r.contains('1080')) return 3;
    if (r.contains('720')) return 2;
    if (r.contains('480')) return 1;
    return 0;
  }
}
