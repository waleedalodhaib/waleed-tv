import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import 'models.dart';
import 'stremio.dart';
import 'tmdb.dart';

/// Finds a title's trailer and turns it into playable links (video + audio).
class Trailers {
  Trailers._();
  static final Trailers instance = Trailers._();

  final _yt = YoutubeExplode();
  final _ids = <String, Future<List<String>>>{};
  final _links = <String, Future<(String, String?)?>>{};

  Future<List<String>> idsFor(MetaItem m) => _ids.putIfAbsent(m.id, () async {
        if (m.trailers.isNotEmpty) return m.trailers;
        if (m.id.startsWith('tt')) {
          final t = await Tmdb.instance.trailers(m.id, m.type);
          if (t.isNotEmpty) return t;
        }
        final full = await Stremio.instance.meta(m.type, m.id);
        if (full != null && full.trailers.isNotEmpty) return full.trailers;
        // Nothing listed anywhere (e.g. older Arabic series): search YouTube.
        try {
          final year = (m.releaseInfo ?? full?.releaseInfo ?? '').split(RegExp(r'[^0-9]')).first;
          final arabic = RegExp(r'[\u0600-\u06FF]').hasMatch(m.name);
          final q = '${m.name} $year ${arabic ? 'اعلان' : 'trailer'}'.replaceAll(RegExp(r'\s+'), ' ');
          final res = await _yt.search.search(q);
          return res.take(2).map((v) => v.id.value).toList();
        } catch (_) {
          return const [];
        }
      });

  /// (video url, audio url). [muted] picks a light video-only stream.
  Future<(String, String?)?> links(String ytId, {int maxHeight = 1080}) =>
      _links.putIfAbsent('$ytId@$maxHeight', () async {
        try {
          final m = await _yt.videos.streamsClient.getManifest(ytId);
          final videos = m.videoOnly
              .where((s) => s.container == StreamContainer.mp4 && s.videoResolution.height <= maxHeight)
              .toList()
            ..sort((a, b) {
              final h = b.videoResolution.height.compareTo(a.videoResolution.height);
              if (h != 0) return h;
              // Prefer H.264 (hardware decoding everywhere).
              final ac = a.videoCodec.startsWith('avc') ? 0 : 1;
              final bc = b.videoCodec.startsWith('avc') ? 0 : 1;
              return ac.compareTo(bc);
            });
          final audio = m.audioOnly.where((s) => s.container == StreamContainer.mp4).toList()
            ..sort((a, b) => b.bitrate.compareTo(a.bitrate));
          if (videos.isNotEmpty) {
            return (videos.first.url.toString(), audio.isEmpty ? null : audio.first.url.toString());
          }
          final muxed = m.muxed.toList()..sort((a, b) => b.bitrate.compareTo(a.bitrate));
          if (muxed.isNotEmpty) return (muxed.first.url.toString(), null);
        } catch (_) {}
        _links.remove('$ytId@$maxHeight');
        return null;
      });

  /// First trailer of a title that actually resolves.
  Future<(String, String?)?> forTitle(MetaItem m, {int maxHeight = 1080}) async {
    for (final id in (await idsFor(m)).take(3)) {
      final l = await links(id, maxHeight: maxHeight);
      if (l != null) return l;
    }
    return null;
  }
}
