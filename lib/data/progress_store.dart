import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Watch progress saved on the device. (Cross-device sync comes in phase 3.)
class Progress {
  final String videoId;
  final String metaId;
  final String type;
  final String name;
  final String? poster;
  final String? background;
  final String? episodeLabel;
  final int positionMs;
  final int durationMs;
  final int updatedAt;

  Progress({
    required this.videoId,
    required this.metaId,
    required this.type,
    required this.name,
    this.poster,
    this.background,
    this.episodeLabel,
    required this.positionMs,
    required this.durationMs,
    required this.updatedAt,
  });

  double get fraction => durationMs <= 0 ? 0 : (positionMs / durationMs).clamp(0.0, 1.0);
  bool get finished => fraction > 0.92;

  Map<String, dynamic> toJson() => {
        'videoId': videoId,
        'metaId': metaId,
        'type': type,
        'name': name,
        'poster': poster,
        'background': background,
        'episodeLabel': episodeLabel,
        'positionMs': positionMs,
        'durationMs': durationMs,
        'updatedAt': updatedAt,
      };

  factory Progress.fromJson(Map<String, dynamic> j) => Progress(
        videoId: j['videoId'] as String,
        metaId: j['metaId'] as String,
        type: j['type'] as String,
        name: j['name'] as String,
        poster: j['poster'] as String?,
        background: j['background'] as String?,
        episodeLabel: j['episodeLabel'] as String?,
        positionMs: (j['positionMs'] as num).toInt(),
        durationMs: (j['durationMs'] as num).toInt(),
        updatedAt: (j['updatedAt'] as num).toInt(),
      );
}

class ProgressStore {
  ProgressStore._();
  static final ProgressStore instance = ProgressStore._();
  static const _key = 'progress_v1';

  Future<Map<String, Progress>> _load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_key);
    if (raw == null) return {};
    final m = jsonDecode(raw) as Map<String, dynamic>;
    return m.map((k, v) => MapEntry(k, Progress.fromJson(Map<String, dynamic>.from(v as Map))));
  }

  Future<void> _save(Map<String, Progress> all) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode(all.map((k, v) => MapEntry(k, v.toJson()))));
  }

  Future<Progress?> get(String videoId) async => (await _load())[videoId];

  Future<void> put(Progress pr) async {
    final all = await _load();
    all[pr.videoId] = pr;
    await _save(all);
  }

  /// Latest unfinished item per title, newest first.
  Future<List<Progress>> continueWatching() async {
    final all = (await _load()).values.where((p) => !p.finished && p.positionMs > 30000).toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final seen = <String>{};
    return all.where((p) => seen.add(p.metaId)).take(20).toList();
  }

  Future<Map<String, Progress>> all() => _load();

  /// Removes every saved position for a title (hides it from "continue").
  Future<void> removeTitle(String metaId) async {
    final all = await _load();
    all.removeWhere((_, p) => p.metaId == metaId);
    await _save(all);
  }

  Future<void> markWatched({
    required String videoId,
    required String metaId,
    required String type,
    required String name,
    String? poster,
    String? background,
    String? episodeLabel,
  }) async {
    await put(Progress(
      videoId: videoId,
      metaId: metaId,
      type: type,
      name: name,
      poster: poster,
      background: background,
      episodeLabel: episodeLabel,
      positionMs: 1,
      durationMs: 1,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    ));
  }

  Future<void> markUnwatched(String videoId) async {
    final all = await _load();
    all.remove(videoId);
    await _save(all);
  }
}
