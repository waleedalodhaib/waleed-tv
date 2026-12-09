import 'package:flutter/material.dart';

import '../api/models.dart';
import '../api/torbox.dart';
import '../api/stremio.dart';
import '../data/settings_store.dart';
import 'player_page.dart';
import 'streams_page.dart';
import 'widgets.dart';

/// One place that decides how to start playing something:
/// auto-pick the best TorBox link for the preferred quality, or show the list.
class Playback {
  static String? label(Episode? v) => v == null
      ? null
      : 'م${v.season} ح${v.episode}${v.title.isNotEmpty ? ' · ${v.title}' : ''}';

  static List<Episode> ordered(MetaItem m) {
    final eps = m.videos.where((v) => v.season > 0).toList()
      ..sort((a, b) => a.season != b.season
          ? a.season.compareTo(b.season)
          : a.episode.compareTo(b.episode));
    return eps;
  }

  static Episode? next(MetaItem m, String videoId) {
    final eps = ordered(m);
    final i = eps.indexWhere((e) => e.id == videoId);
    return (i >= 0 && i + 1 < eps.length) ? eps[i + 1] : null;
  }

  static StreamItem? pick(List<StreamItem> items, int pref) {
    if (items.isEmpty) return null;
    if (pref == 0) return items.first;
    for (final s in items) {
      if (s.rank <= pref && s.rank > 0) return s;
    }
    return items.first;
  }

  /// Finds and prepares the best link without showing anything (used to
  /// get the next episode ready before the current one ends).
  static Future<(StreamItem, String)?> prepare(String videoId) async {
    final pref = await SettingsStore.instance.quality();
    final items = await Stremio.instance.allStreams(videoId.contains(':') ? 'series' : 'movie', videoId);
    final s = pick(items, pref);
    if (s == null) return null;
    try {
      final url = await s.resolveUrl();
      return url == null ? null : (s, url);
    } catch (_) {
      return null;
    }
  }

  /// [replace]: swap the current screen (used for "next episode").
  static Future<void> start(
    BuildContext context,
    MetaItem meta,
    String type,
    Episode? ep, {
    bool replace = false,
    bool showList = false,
    (StreamItem, String)? prepared,
  }) async {
    final nav = Navigator.of(context, rootNavigator: true);
    final videoId = ep?.id ?? meta.id;
    final lbl = label(ep);

    if (prepared != null && !showList) {
      final route = MaterialPageRoute(
        builder: (_) => PlayerPage(
          meta: meta,
          type: type,
          videoId: videoId,
          episodeLabel: lbl,
          stream: prepared.$1,
          url: prepared.$2,
        ),
      );
      replace ? nav.pushReplacement(route) : nav.push(route);
      return;
    }

    void openList() {
      final route = MaterialPageRoute(
        builder: (_) => StreamsPage(meta: meta, type: type, videoId: videoId, episodeLabel: lbl),
      );
      replace ? nav.pushReplacement(route) : nav.push(route);
    }

    if (showList || !await SettingsStore.instance.autoplay()) {
      openList();
      return;
    }

    var cancelled = false;
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (_) => PopScope(
        onPopInvokedWithResult: (didPop, _) => cancelled = true,
        child: const Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            CircularProgressIndicator(color: kAccent),
            SizedBox(height: 16),
            Material(
              type: MaterialType.transparency,
              child: Text('أجهّز أفضل رابط…', style: TextStyle(fontSize: 18)),
            ),
          ]),
        ),
      ),
    );

    final pref = await SettingsStore.instance.quality();
    final items = await Stremio.instance.allStreams(videoId.contains(':') ? 'series' : 'movie', videoId);
    final s = pick(items, pref);
    String? url;
    if (s != null) {
      try {
        url = await s.resolveUrl();
      } catch (_) {}
    }
    if (cancelled) return;
    nav.pop(); // loading dialog

    if (s == null || url == null) {
      openList(); // shows the reason / other links
      return;
    }
    final route = MaterialPageRoute(
      builder: (_) => PlayerPage(
        meta: meta,
        type: type,
        videoId: videoId,
        episodeLabel: lbl,
        stream: s,
        url: url!,
      ),
    );
    replace ? nav.pushReplacement(route) : nav.push(route);
  }
}
