import 'package:flutter/material.dart';

import '../api/models.dart';
import '../api/stremio.dart';
import '../api/torbox.dart';
import 'player_page.dart';
import 'widgets.dart';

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

  Future<void> _open(BuildContext context, StreamItem s) async {
    final nav = Navigator.of(context, rootNavigator: true);
    final messenger = ScaffoldMessenger.of(context);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator(color: kAccent)),
    );
    String? url;
    try {
      url = await s.resolveUrl();
    } catch (_) {}
    nav.pop();
    if (url == null) {
      messenger.showSnackBar(const SnackBar(content: Text('ما قدرت أجهّز هذا الرابط، جرّب غيره')));
      return;
    }
    nav.push(MaterialPageRoute(
      builder: (_) => PlayerPage(
        meta: meta,
        type: type,
        videoId: videoId,
        episodeLabel: episodeLabel,
        stream: s,
        url: url!,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: const Center(child: BackArrow()),
        title: Text(episodeLabel == null ? meta.name : '${meta.name} · $episodeLabel'),
      ),
      body: StreamBuilder<List<StreamItem>>(
        stream: Stremio.instance.streams(type, videoId),
        builder: (context, snap) {
          final items = snap.data ?? const [];
          final loading = snap.connectionState != ConnectionState.done;
          if (items.isEmpty) {
            return Center(
              child: loading
                  ? const Column(mainAxisSize: MainAxisSize.min, children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 14),
                      Text('أدوّر على روابط…'),
                    ])
                  : Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        TorBox.instance.lastMessage ?? 'ما لقيت روابط جاهزة',
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 17, height: 1.5),
                      ),
                    ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(28),
            itemCount: items.length + (loading ? 1 : 0),
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (_, i) {
              if (i >= items.length) {
                return const Center(child: Padding(
                  padding: EdgeInsets.all(12),
                  child: CircularProgressIndicator(),
                ));
              }
              final s = items[i];
              return TvFocusable(
                autofocus: i == 0,
                focusScale: 1.02,
                onTap: () => _open(context, s),
                child: Container(
                  color: Colors.white.withValues(alpha: 0.06),
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 170,
                        child: Text(s.name,
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, color: kAccent, height: 1.3)),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(s.title,
                            maxLines: 4,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(height: 1.35)),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
