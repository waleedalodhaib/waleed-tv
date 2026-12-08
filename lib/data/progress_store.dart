import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'profiles.dart';
import 'sync_service.dart';
import '../api/trakt.dart';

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
  static const _base = 'progress_v1';
  String get _key => '$_base${Profiles.instance.suffix}';

  /// Raw maps for sync (any profile).
  Future<Map<String, dynamic>> rawFor(String profileId) async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString('$_base${Profiles.instance.suffixFor(profileId)}');
    return raw == null ? {} : Map<String, dynamic>.from(jsonDecode(raw) as Map);
  }

  /// Keep the newest position of every episode from both devices.
  Future<bool> mergeFor(String profileId, Map other) async {
    final mine = await rawFor(profileId);
    var changed = false;
    other.forEach((k, v) {
      if (v is! Map) return;
      final a = (mine[k] as Map?)?['updatedAt'] as num? ?? 0;
      final b = v['updatedAt'] as num? ?? 0;
      if (b > a) {
        mine['$k'] = v;
        changed = true;
      }
    });
    if (changed) {
      final p = await SharedPreferences.getInstance();
      await p.setString('$_base${Profiles.instance.suffixFor(profileId)}', jsonEncode(mine));
    }
    return changed;
  }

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
    SyncService.instance.pushSoon();
  }

  Future<Progress?> get(String videoId) async => (await _load())[videoId];

  Future<void> put(Progress pr) async {
    final all = await _load();
    final wasDone = all[pr.videoId]?.finished ?? false;
    if (pr.finished && !wasDone) Trakt.instance.markWatched(pr.videoId, pr.type);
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
