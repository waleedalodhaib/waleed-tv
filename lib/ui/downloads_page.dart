import 'package:flutter/material.dart';

import '../api/models.dart';
import '../data/downloads.dart';
import 'player_page.dart';
import 'widgets.dart';

/// Things saved on the iPhone/iPad to watch without internet.
class DownloadsPage extends StatefulWidget {
  const DownloadsPage({super.key});
  @override
  State<DownloadsPage> createState() => _DownloadsPageState();
}

class _DownloadsPageState extends State<DownloadsPage> {
  @override
  void initState() {
    super.initState();
    Downloads.instance.load();
  }

  String _size(int b) => b <= 0 ? '' : '${(b / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';

  Future<void> _play(DownloadItem d) async {
    final path = await d.path();
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(
      builder: (_) => PlayerPage(
        meta: MetaItem(id: d.metaId, type: d.type, name: d.name, poster: d.poster, background: d.background),
        type: d.type,
        videoId: d.videoId,
        episodeLabel: d.label,
        stream: StreamItem(addonName: 'تنزيل', name: 'تنزيل', title: d.file),
        url: path,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBg,
      body: AmbientBackground(
        child: ValueListenableBuilder<List<DownloadItem>>(
          valueListenable: Downloads.instance.items,
          builder: (context, list, _) => ListView(
            padding: rowPadding(context, 24).copyWith(bottom: 60),
            children: [
              const Row(children: [
                BackArrow(),
                Text('التنزيلات', style: TextStyle(fontSize: 34, fontWeight: FontWeight.w900)),
              ]),
              const SizedBox(height: 8),
              const Text('للمشاهدة بدون إنترنت. التنزيل يكمل حتى لو طلعت من التطبيق.',
                  style: TextStyle(color: Colors.white54)),
              const SizedBox(height: 20),
              if (list.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 60),
                  child: Center(
                    child: Text('ما فيه تنزيلات.\nمن صفحة أي فيلم اضغط «تنزيل»، أو امسك على الحلقة واختر «تنزيل».',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 16, color: Colors.white60, height: 1.7)),
                  ),
                ),
              for (final d in list)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: TvFocusable(
                    focusScale: 1.02,
                    radius: const BorderRadius.all(Radius.circular(18)),
                    onTap: () => d.status == 'done' ? _play(d) : null,
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      color: Colors.white.withValues(alpha: 0.06),
                      child: Row(children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: SizedBox(width: 150, height: 84, child: NetImage(d.background ?? d.poster, cacheWidth: 300)),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(d.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                            if (d.label != null)
                              Text(d.label!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white60)),
                            const SizedBox(height: 8),
                            if (d.status == 'running') ...[
                              ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(
                                    value: d.progress, minHeight: 5, color: kAccent, backgroundColor: Colors.white12),
                              ),
                              const SizedBox(height: 4),
                              Text('${(d.progress * 100).round()}% ${_size(d.size)}',
                                  style: const TextStyle(color: Colors.white54, fontSize: 12)),
                            ] else
                              Text(d.status == 'done' ? 'جاهز · ${_size(d.size)}' : 'تعذّر التنزيل',
                                  style: TextStyle(
                                      color: d.status == 'done' ? Colors.greenAccent : Colors.orangeAccent,
                                      fontSize: 13)),
                          ]),
                        ),
                        if (d.status == 'done')
                          IconButton(
                            onPressed: () => _play(d),
                            icon: const Icon(Icons.play_circle_fill_rounded, size: 38),
                          ),
                        IconButton(
                          onPressed: () => Downloads.instance.remove(d),
                          icon: const Icon(Icons.delete_outline_rounded, color: Colors.white60),
                        ),
                      ]),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
