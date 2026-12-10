import 'dart:async';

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

  /// Opens the best two links at the same time. The first choice wins as
  /// soon as it answers; if the second answers first, the first gets a short
  /// moment and then the second is used. Nothing waits for a slow link.
  static Future<(StreamItem, String, List<StreamItem>)?> _race(List<StreamItem> order) async {
    for (var i = 0; i < order.length && i < 6; i += 2) {
      final pair = order.skip(i).take(2).toList();
      final urls = List<String?>.filled(pair.length, null);
      var finished = 0;
      final done = Completer<int?>();
      Timer? grace;
      void check() {
        if (done.isCompleted) return;
        if (urls[0] != null) {
          done.complete(0);
        } else if (finished == pair.length) {
          done.complete(pair.length > 1 && urls[1] != null ? 1 : null);
        } else if (pair.length > 1 && urls[1] != null) {
          grace ??= Timer(const Duration(milliseconds: 1500), () {
            if (!done.isCompleted) done.complete(1);
          });
        }
      }

      for (var k = 0; k < pair.length; k++) {
        () async {
          try {
            urls[k] = await pair[k].resolveUrl().timeout(const Duration(seconds: 15));
          } catch (_) {}
          finished++;
          check();
        }();
      }
      final win = await done.future;
      grace?.cancel();
      if (win != null) {
        final rest = order.skip(i).where((s) => !identical(s, pair[win])).take(5).toList();
        return (pair[win], urls[win]!, rest);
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

    _playVia(nav, meta, type, videoId, lbl, _prepareFull(videoId),
        replace: replace,
        onFail: (n) => n.pushReplacement(MaterialPageRoute(
              builder: (_) => StreamsPage(meta: meta, type: type, videoId: videoId, episodeLabel: lbl),
            )));
  }

  /// Play one link you picked from the list.
  static void playLink(
      BuildContext context, MetaItem meta, String type, String videoId, String? lbl, StreamItem s) {
    final nav = Navigator.of(context, rootNavigator: true);
    final messenger = ScaffoldMessenger.of(context);
    Future<(StreamItem, String, List<StreamItem>)?> get() async {
      try {
        final u = await s.resolveUrl().timeout(const Duration(seconds: 20));
        return u == null ? null : (s, u, const <StreamItem>[]);
      } catch (_) {
        return null;
      }
    }

    _playVia(nav, meta, type, videoId, lbl, get(), onFail: (n) {
      n.pop();
      messenger.showSnackBar(const SnackBar(content: Text('ما قدرت أجهّز هذا الرابط، جرّب غيره')));
    });
  }

  // The player's loading screen opens the instant you press, with the
  // title's art, and playback takes over from it without a jump.
  static void _playVia(
    NavigatorState nav,
    MetaItem meta,
    String type,
    String videoId,
    String? lbl,
    Future<(StreamItem, String, List<StreamItem>)?> future, {
    required void Function(NavigatorState n) onFail,
    bool replace = false,
  }) {
    final loading = PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 160),
      reverseTransitionDuration: const Duration(milliseconds: 120),
      transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
      pageBuilder: (_, __, ___) => _Loading(
        meta: meta,
        label: lbl,
        future: future,
        onDone: (n, r) {
          if (r == null) {
            onFail(n);
            return;
          }
          n.pushReplacement(PageRouteBuilder<void>(
            transitionDuration: Duration.zero,
            reverseTransitionDuration: const Duration(milliseconds: 150),
            transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
            pageBuilder: (_, __, ___) => PlayerPage(
              meta: meta,
              type: type,
              videoId: videoId,
              episodeLabel: lbl,
              stream: r.$1,
              url: r.$2,
              alternates: r.$3,
            ),
          ));
        },
      ),
    );
    replace ? nav.pushReplacement(loading) : nav.push(loading);
  }
}

class _Loading extends StatefulWidget {
  final MetaItem meta;
  final String? label;
  final Future<(StreamItem, String, List<StreamItem>)?> future;
  final void Function(NavigatorState nav, (StreamItem, String, List<StreamItem>)? r) onDone;
  const _Loading({required this.meta, required this.label, required this.future, required this.onDone});
  @override
  State<_Loading> createState() => _LoadingState();
}

class _LoadingState extends State<_Loading> {
  @override
  void initState() {
    super.initState();
    widget.future.then((r) {
      if (mounted) widget.onDone(Navigator.of(context), r);
    });
  }

  @override
  Widget build(BuildContext context) =>
      Scaffold(backgroundColor: Colors.black, body: PlaySplash(meta: widget.meta, label: widget.label));
}

/// The title's art, dimmed, with its name and a thin spinner: what you see
/// from pressing play until the first frame.
class PlaySplash extends StatelessWidget {
  final MetaItem meta;
  final String? label;
  const PlaySplash({super.key, required this.meta, this.label});

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        const ColoredBox(color: Colors.black),
        if (meta.background != null)
          Opacity(opacity: 0.32, child: NetImage(meta.background, cacheWidth: 1280)),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              radius: 1.1,
              colors: [Color(0x00000000), Color(0xB3000000)],
            ),
          ),
        ),
        Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (meta.logo != null)
              SizedBox(height: 86, width: 340, child: NetImage(meta.logo, fit: BoxFit.contain))
            else
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 40),
                child: DirText(meta.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
              ),
            if (label != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: DirText(label!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 15, color: Colors.white70)),
              ),
            const SizedBox(height: 26),
            const SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
            ),
          ]),
        ),
      ]);
}
