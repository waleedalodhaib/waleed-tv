import 'dart:convert';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/models.dart';
import '../api/torbox.dart';

class DownloadItem {
  final String videoId, metaId, type, name, file;
  final String? label, poster, background;
  String status; // running | done | failed
  double progress;
  int size;

  DownloadItem({
    required this.videoId,
    required this.metaId,
    required this.type,
    required this.name,
    required this.file,
    this.label,
    this.poster,
    this.background,
    this.status = 'running',
    this.progress = 0,
    this.size = 0,
  });

  Map<String, dynamic> toJson() => {
        'videoId': videoId, 'metaId': metaId, 'type': type, 'name': name, 'file': file,
        'label': label, 'poster': poster, 'background': background,
        'status': status, 'progress': progress, 'size': size,
      };

  factory DownloadItem.fromJson(Map j) => DownloadItem(
        videoId: '${j['videoId']}', metaId: '${j['metaId']}', type: '${j['type']}',
        name: '${j['name']}', file: '${j['file']}', label: j['label'] as String?,
        poster: j['poster'] as String?, background: j['background'] as String?,
        status: '${j['status'] ?? 'failed'}', progress: (j['progress'] as num?)?.toDouble() ?? 0,
        size: (j['size'] as num?)?.toInt() ?? 0,
      );

  DownloadTask get task => DownloadTask(
        taskId: videoId,
        url: 'https://localhost/', // only used to locate the file
        filename: file,
        directory: 'downloads',
        baseDirectory: BaseDirectory.applicationDocuments,
      );

  Future<String> path() => task.filePath();
}

/// Downloads for watching without internet (iPhone/iPad), in the background.
class Downloads {
  Downloads._();
  static final Downloads instance = Downloads._();

  final items = ValueNotifier<List<DownloadItem>>(const []);
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final p = await SharedPreferences.getInstance();
    try {
      final l = (jsonDecode(p.getString('downloads_v1') ?? '[]') as List)
          .whereType<Map>()
          .map(DownloadItem.fromJson)
          .toList();
      // A download that was running when the app closed can't be followed any more.
      for (final d in l) {
        if (d.status == 'running') d.status = 'failed';
      }
      items.value = l;
    } catch (_) {}
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('downloads_v1', jsonEncode(items.value.map((e) => e.toJson()).toList()));
  }

  void _changed() => items.value = List.of(items.value);

  DownloadItem? of(String videoId) => items.value.where((d) => d.videoId == videoId).firstOrNull;

  /// Picks a light 1080p/720p link (smallest that is still good) and downloads it.
  Future<String?> start(MetaItem meta, String type, Episode? ep, String? label) async {
    await load();
    final videoId = ep?.id ?? meta.id;
    final existing = of(videoId);
    if (existing != null && existing.status != 'failed') return 'موجود في التنزيلات';
    final streams = await TorBox.instance.streams(videoId);
    if (streams.isEmpty) return 'ما لقيت رابط جاهز للتنزيل';
    final good = streams.where((s) => s.rank == 3 || s.rank == 2).toList()
      ..sort((a, b) {
        final r = b.rank.compareTo(a.rank);
        if (r != 0) return r;
        if (a.sizeBytes == 0 || b.sizeBytes == 0) return 0;
        return a.sizeBytes.compareTo(b.sizeBytes);
      });
    final s = good.isNotEmpty ? good.first : streams.first;
    final url = await s.resolveUrl();
    if (url == null) return 'ما قدرت أجهّز الرابط';
    final ext = RegExp(r'\.(mkv|mp4|avi|m4v|webm)(\?|$)', caseSensitive: false).firstMatch(url)?.group(1) ?? 'mkv';
    final item = DownloadItem(
      videoId: videoId,
      metaId: meta.id,
      type: type,
      name: meta.name,
      file: '${videoId.replaceAll(':', '_')}.$ext',
      label: label,
      poster: meta.poster,
      background: ep?.thumbnail ?? meta.background,
      size: s.sizeBytes,
    );
    items.value = [item, ...items.value.where((d) => d.videoId != videoId)];
    await _save();
    final task = DownloadTask(
      taskId: videoId,
      url: url,
      filename: item.file,
      directory: 'downloads',
      baseDirectory: BaseDirectory.applicationDocuments,
      updates: Updates.statusAndProgress,
      allowPause: true,
      retries: 3,
    );
    var last = 0.0;
    FileDownloader()
        .download(task, onProgress: (p) {
          if (p < 0) return;
          item.progress = p;
          if (p - last > 0.01) {
            last = p;
            _changed();
          }
        })
        .then((r) async {
      item.status = r.status == TaskStatus.complete ? 'done' : 'failed';
      if (item.status == 'done') {
        item.progress = 1;
        try {
          item.size = await File(await item.path()).length();
        } catch (_) {}
      }
      _changed();
      await _save();
    });
    return null;
  }

  Future<void> remove(DownloadItem d) async {
    try {
      await FileDownloader().cancelTaskWithId(d.videoId);
    } catch (_) {}
    try {
      final f = File(await d.path());
      if (await f.exists()) await f.delete();
    } catch (_) {}
    items.value = items.value.where((e) => e.videoId != d.videoId).toList();
    await _save();
  }
}
