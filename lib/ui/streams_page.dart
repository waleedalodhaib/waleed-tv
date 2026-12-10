import 'package:flutter/material.dart';

import '../api/models.dart';
import '../api/stremio.dart';
import '../api/torbox.dart';
import 'playback.dart';
import 'widgets.dart';

/// All the links for a title: quality first, then what matters about the
/// file (HDR, sound, size), with the raw file name small underneath.
class StreamsPage extends StatelessWidget {
  final MetaItem meta;
  final String type;
  final String videoId;
  final String? episodeLabel;

  const StreamsPage({
    super.key,
    required this.meta,
    required this.type,
    required this.videoId,
    this.episodeLabel,
  });

  static const _quality = {4: '4K', 3: '1080p', 2: '720p', 1: '480p'};

  static List<String> _tags(StreamItem s) {
    final t = '${s.name} ${s.title}'.toLowerCase();
    bool has(String re) => RegExp(re).hasMatch(t);
    return [
      if (has(r'dolby.?vision|\bdv\b|dovi')) 'Dolby Vision',
      if (has(r'hdr')) 'HDR',
      if (has(r'atmos')) 'Atmos',
      if (has(r'\b(7\.1)\b')) '7.1' else if (has(r'\b(5\.1|ddp|dd\+|eac3|ac3|dts)\b')) '5.1',
      if (has(r'remux')) 'Remux' else if (has(r'blu-?ray|bdrip')) 'BluRay' else if (has(r'web-?dl|webrip|\bweb\b')) 'WEB',
      if (s.sizeBytes > 0) '${(s.sizeBytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB',
    ];
  }

  @override
  Widget build(BuildContext context) {
    final side = sideMargin(context);
    return Scaffold(
      body: AmbientBackground(
        child: StreamBuilder<List<StreamItem>>(
          stream: Stremio.instance.streams(type, videoId),
          builder: (context, snap) {
            final items = snap.data ?? const [];
            final loading = snap.connectionState != ConnectionState.done;
            return CustomScrollView(slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(side, 22, side, 14),
                  child: Row(children: [
                    const BackArrow(),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('الروابط', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                        DirText(episodeLabel == null ? meta.name : '${meta.name} · $episodeLabel',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white60, fontSize: 13.5)),
                      ]),
                    ),
                    if (loading && items.isNotEmpty)
                      const SizedBox(
                          width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
                  ]),
                ),
              ),
              if (items.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: loading
                        ? const Column(mainAxisSize: MainAxisSize.min, children: [
                            SizedBox(
                                width: 28,
                                height: 28,
                                child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)),
                            SizedBox(height: 14),
                            Text('أدوّر على روابط…', style: TextStyle(color: Colors.white70)),
                          ])
                        : Padding(
                            padding: const EdgeInsets.all(32),
                            child: Text(
                              TorBox.instance.lastMessage ?? 'ما لقيت روابط جاهزة',
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 16, height: 1.6, color: Colors.white70),
                            ),
                          ),
                  ),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(side, 0, side, 28),
                  sliver: SliverList.builder(
                    itemCount: items.length,
                    itemBuilder: (_, i) => Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: TvFocusable(
                        autofocus: i == 0,
                        focusScale: 1,
                        ring: false,
                        radius: const BorderRadius.all(Radius.circular(10)),
                        onTap: () => Playback.playLink(context, meta, type, videoId, episodeLabel, items[i]),
                        child: _LinkRow(items[i]),
                      ),
                    ),
                  ),
                ),
            ]);
          },
        ),
      ),
    );
  }
}

class _LinkRow extends StatelessWidget {
  final StreamItem s;
  const _LinkRow(this.s);

  @override
  Widget build(BuildContext context) {
    final on = FocusedScope.of(context);
    final fg = on ? Colors.black : Colors.white;
    final dim = on ? Colors.black54 : Colors.white54;
    final file = s.title.split('\n').first.trim();
    return Container(
      color: on ? Colors.white : Colors.white.withValues(alpha: 0.05),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(children: [
        SizedBox(
          width: 64,
          child: Text(StreamsPage._quality[s.rank] ?? '—',
              textDirection: TextDirection.ltr,
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: fg)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(StreamsPage._tags(s).join('  ·  '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textDirection: TextDirection.ltr,
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: fg)),
            if (file.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(file,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textDirection: TextDirection.ltr,
                    style: TextStyle(fontSize: 12, color: dim)),
              ),
          ]),
        ),
        const SizedBox(width: 12),
        Text(s.addonName, style: TextStyle(fontSize: 12.5, color: dim)),
      ]),
    );
  }
}
