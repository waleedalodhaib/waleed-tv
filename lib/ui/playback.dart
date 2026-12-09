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

  /// Links in the order to try them: built-in TorBox first (fast, cached);
  /// your add-ons only when it has nothing.
  static Future<List<StreamItem>> links(String videoId) async {
    final type = videoId.contains(':') ? 'series' : 'movie';
    try {
      final tb = await TorBox.instance.streams(videoId);
      if (tb.isNotEmpty) return tb;
    } catch (_) {}
    return Stremio.instance.allStreams(type, videoId);
  }

  static List<StreamItem> ordered2(List<StreamItem> items, int pref) {
    final first = pick(items, pref);
    if (first == null) return const [];
    return [first, ...items.where((s) => !identical(s, first))];
  }

  /// Resolves the best two links at the same time and keeps the first good one.
  static Future<(StreamItem, String, List<StreamItem>)?> _race(List<StreamItem> order) async {
    for (var i = 0; i < order.length && i < 6; i += 2) {
      final pair = order.skip(i).take(2).toList();
      final res = await Future.wait(pair.map((s) async {
        try {
          return await s.resolveUrl().timeout(const Duration(seconds: 20));
        } catch (_) {
          return null;
        }
      }));
      for (var k = 0; k < pair.length; k++) {
        final u = res[k];
        if (u != null) {
          final rest = order.skip(i + k + 1).take(5).toList();
          return (pair[k], u, rest);
        }
      }
    }
    return null;
  }

  // Links prepared ahead (opening a title's page warms its play button).
  static final _warm = <String, (DateTime, Future<(StreamItem, String, List<StreamItem>)?>)>{};

  static Future<(StreamItem, String, List<StreamItem>)?> _prepareFull(String videoId) {
    final hit = _warm[videoId];
    if (hit != null && DateTime.now().difference(hit.$1) < const Duration(minutes: 20)) return hit.$2;
    final f = () async {
      final pref = await SettingsStore.instance.quality();
      final r = await _race(ordered2(await links(videoId), pref));
      if (r == null) _warm.remove(videoId); // try again next time
      return r;
    }();
    _warm[videoId] = (DateTime.now(), f);
    if (_warm.length > 30) _warm.remove(_warm.keys.first);
    return f;
  }

  /// Start getting a title's link ready in the background.
  static void warm(String videoId) {
    SettingsStore.instance.autoplay().then((on) {
      if (on) _prepareFull(videoId);
    });
  }

  /// Finds and prepares the best link without showing anything (used to
  /// get the next episode ready before the current one ends).
  static Future<(StreamItem, String)?> prepare(String videoId) async {
    final r = await _prepareFull(videoId);
    return r == null ? null : (r.$1, r.$2);
  }

  /// Next link to try when one doesn't start (same title).
  static Future<(StreamItem, String, List<StreamItem>)?> nextOf(List<StreamItem> rest) => _race(rest);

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

    final r = await _prepareFull(videoId);
    final s = r?.$1;
    final url = r?.$2;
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
        url: url,
        alternates: r!.$3,
      ),
    );
    replace ? nav.pushReplacement(route) : nav.push(route);
  }
}
