import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../data/settings_store.dart';
import 'doh_client.dart';
import 'models.dart';
import 'tmdb.dart';
import '../data/smart_store.dart';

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

  // Answers for the last titles, so asking again (or pressing play after
  // the page prepared it) is instant.
  final _cache = <String, (DateTime, Future<List<StreamItem>>)>{};

  /// [videoId] is "tt123" for a movie or "tt123:1:2" for an episode.
  Future<List<StreamItem>> streams(String videoId) {
    final hit = _cache[videoId];
    if (hit != null && DateTime.now().difference(hit.$1) < const Duration(minutes: 15)) return hit.$2;
    final f = _streams(videoId);
    _cache[videoId] = (DateTime.now(), f);
    f.then((l) {
      if (l.isEmpty) _cache.remove(videoId);
    }, onError: (_) {
      _cache.remove(videoId);
    });
    if (_cache.length > 40) _cache.remove(_cache.keys.first);
    return f;
  }

  Future<List<StreamItem>> _streams(String videoId) async {
    lastMessage = null;
    final imdb = videoId.split(':').first;
    // Runs alongside the search (not before it).
    final origF = Tmdb.instance
        .originalLanguage(imdb, videoId.contains(':') ? 'series' : 'movie')
        .timeout(const Duration(seconds: 4))
        .catchError((_) => null);
    final key = await SettingsStore.instance.torboxKey();
    if (key == null) {
      lastMessage = 'ما فيه مفتاح TorBox محفوظ. روح للإعدادات وأضفه.';
      return const [];
    }
    // tt123 → movie, tt123:1:2 → series; kitsu:123 → movie, kitsu:123:5 → series.
    final parts = videoId.split(':').length;
    final type = videoId.startsWith('kitsu:')
        ? (parts >= 3 ? 'series' : 'movie')
        : (parts > 1 ? 'series' : 'movie');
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

    // Both searches run together. Once one has links, the other gets a short
    // moment to add its own, instead of everyone waiting for the slowest.
    var failed = 0;
    var pending = sources.length;
    final lists = <List<StreamItem>>[];
    final done = Completer<void>();
    Timer? grace;
    for (final e in sources.entries) {
      () async {
        try {
          final r = await _getWithDns(Uri.parse(e.value), timeout: const Duration(seconds: 12));
          if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
          final j = jsonDecode(utf8.decode(r.bodyBytes));
          final raw = (j is Map ? j['streams'] : null) as List? ?? const [];
          lists.add(raw.whereType<Map>().map((m) => _toItem(e.key, m)).whereType<StreamItem>().toList());
        } catch (_) {
          failed++;
        }
        pending--;
        if (done.isCompleted) return;
        if (pending == 0) {
          done.complete();
        } else if (lists.any((l) => l.isNotEmpty)) {
          grace ??= Timer(const Duration(milliseconds: 1500), () {
            if (!done.isCompleted) done.complete();
          });
        }
      }();
    }
    await done.future;
    grace?.cancel();
    final orig = await origF;

    final seen = <String>{};
    final out = <StreamItem>[];
    for (final s in List.of(lists).expand((l) => l)) {
      final k = '${s.rank}|${s.sizeBytes}|${s.title.split('\n').first.toLowerCase()}';
      if (seen.add(k)) out.add(s);
    }
    out.sort((a, b) {
      final r = b.rank.compareTo(a.rank);
      if (r != 0) return r;
      final p = _penalty(a, orig).compareTo(_penalty(b, orig));
      if (p != 0) return p;
      return b.sizeBytes.compareTo(a.sizeBytes);
    });
    if (out.isEmpty) {
      lastMessage = failed == sources.length
          ? 'ما قدرت أوصل لمصادر البحث. تأكد من الإنترنت وجرّب بعد شوي.'
          : 'ما لقيت روابط جاهزة في TorBox لهذا العنوان.';
    }
    return out;
  }

  /// GET that falls back to encrypted DNS when the local DNS can't resolve.
  Future<http.Response> _getWithDns(Uri uri,
      {Map<String, String>? headers, Duration timeout = const Duration(seconds: 30)}) async {
    try {
      return await _client.get(uri, headers: headers).timeout(timeout);
    } catch (e) {
      if (!'$e'.contains('host lookup')) rethrow;
      return DohClient.instance.client.get(uri, headers: headers).timeout(timeout);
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

  /// Lower is better: files that stream smoothly and keep the original audio.
  static const _flags = {
    'tr': ['🇹🇷', 'turkish', 'türkçe', 'turkce'],
    'ar': ['🇸🇦', '🇪🇬', '🇦🇪', '🇱🇧', '🇸🇾', 'arabic'],
    'ko': ['🇰🇷', 'korean'],
    'ja': ['🇯🇵', 'japanese'],
    'hi': ['🇮🇳', 'hindi'],
    'es': ['🇪🇸', '🇲🇽', 'spanish', 'latino', 'castellano'],
    'fr': ['🇫🇷', 'french', 'vff', 'vostfr'],
    'de': ['🇩🇪', 'german'],
    'it': ['🇮🇹', 'italian'],
    'ru': ['🇷🇺', 'russian'],
    'zh': ['🇨🇳', '🇹🇼', 'chinese', 'mandarin'],
    'pt': ['🇵🇹', '🇧🇷', 'portuguese'],
    'en': ['🇬🇧', '🇺🇸', 'english'],
  };

  /// Lower is better: smooth files with the original audio.
  static int _penalty(StreamItem s, [String? orig]) {
    final t = '${s.title} ${s.name}'.toLowerCase();
    var p = 0;
    if (orig != null && orig != 'en') {
      // A non-English title (Turkish, Korean…): the original audio matters most.
      final mine = _flags[orig] ?? const [];
      final hasOrig = mine.any(t.contains);
      final others = _flags.entries
          .where((e) => e.key != orig && e.key != 'en')
          .any((e) => e.value.any(t.contains));
      if (hasOrig) p -= 3;
      if (others && !hasOrig) p += 5; // dubbed into another language
      if (t.contains('dub') && !hasOrig) p += 3;
      p += SmartStore.instance.penalty(s.title);
      if (t.contains('cam') || t.contains('hdts') || t.contains('telesync')) p += 6;
      const gb = 1024 * 1024 * 1024;
      if (s.sizeBytes > (s.rank >= 4 ? 25 : 12) * gb) p += 3;
      return p;
    }
    if (t.contains('remux')) p += 4; // huge bitrate, stutters on TV boxes
    const gb = 1024 * 1024 * 1024;
    final cap = s.rank >= 4 ? 25 * gb : s.rank == 3 ? 12 * gb : 6 * gb;
    if (s.sizeBytes > cap) p += 3;
    if (RegExp(r'\b(hindi|hin|tamil|telugu|ita|multi|dual|dubbed|dub|latino)\b').hasMatch(t)) p += 2;
    if (t.contains('cam') || t.contains('hdts') || t.contains('telesync')) p += 6;
    p += SmartStore.instance.penalty(s.title); // links that stuttered before
    return p;
  }

  static int _parseSize(String s) {
    final m = RegExp(r'(\d+(?:\.\d+)?)\s*(GB|MB|GiB|MiB)', caseSensitive: false).firstMatch(s);
    if (m == null) return 0;
    final v = double.tryParse(m.group(1)!) ?? 0;
    final gb = m.group(2)!.toLowerCase().startsWith('g');
    return (v * (gb ? 1024 * 1024 * 1024 : 1024 * 1024)).round();
  }
}
