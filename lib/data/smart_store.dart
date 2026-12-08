import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Things the app learns while you watch:
///  * per-series choices (audio language, subtitles off, subtitle delay)
///  * links that stuttered, so they are ranked lower next time.
class SmartStore {
  SmartStore._();
  static final SmartStore instance = SmartStore._();

  Map<String, dynamic> _series = {};
  Map<String, dynamic> _health = {};
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    final p = await SharedPreferences.getInstance();
    try {
      _series = Map<String, dynamic>.from(jsonDecode(p.getString('smart_series') ?? '{}') as Map);
      _health = Map<String, dynamic>.from(jsonDecode(p.getString('smart_health') ?? '{}') as Map);
    } catch (_) {}
    _loaded = true;
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('smart_series', jsonEncode(_series));
    await p.setString('smart_health', jsonEncode(_health));
  }

  Map<String, dynamic> get seriesSnapshot => Map.of(_series);
  Map<String, dynamic> get healthSnapshot => Map.of(_health);

  /// Merge data from another device (sync).
  Future<void> merge(Map? series, Map? health) async {
    await load();
    if (series != null) {
      series.forEach((k, v) => _series.putIfAbsent('$k', () => v));
    }
    if (health != null) {
      health.forEach((k, v) {
        final mine = (_health['$k'] as num?) ?? 0;
        final theirs = (v as num?) ?? 0;
        _health['$k'] = theirs.abs() > mine.abs() ? theirs : mine;
      });
    }
    await _save();
  }

  // ---------- per-series choices ----------

  Map<String, dynamic> series(String metaId) =>
      Map<String, dynamic>.from((_series[metaId] as Map?) ?? const {});

  Future<void> setSeries(String metaId, String key, Object? value) async {
    await load();
    final m = series(metaId);
    if (value == null) {
      m.remove(key);
    } else {
      m[key] = value;
    }
    _series[metaId] = m;
    await _save();
  }

  // ---------- link health ----------

  static String _norm(String title) =>
      title.split('\n').first.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  static String? _group(String title) {
    final f = _norm(title).replaceAll(RegExp(r'\.(mkv|mp4|avi|ts)$'), '');
    final m = RegExp(r'-([a-z0-9]{2,15})$').firstMatch(f);
    return m == null ? null : 'grp:${m.group(1)}';
  }

  /// Extra ranking penalty learned from past playback (0 = no history).
  int penalty(String title) {
    if (!_loaded) return 0;
    final exact = ((_health['f:${_norm(title)}'] as num?) ?? 0).toDouble();
    final g = _group(title);
    final grp = g == null ? 0.0 : ((_health[g] as num?) ?? 0).toDouble();
    return (exact * 2 + grp).clamp(-2, 8).round();
  }

  /// [stalls]: how many times playback stopped to buffer; [minutes] watched.
  Future<void> report(String title, {required int stalls, required double minutes}) async {
    await load();
    if (minutes < 2) return;
    final bad = stalls >= 3 || stalls / minutes > 0.3;
    final good = stalls == 0 && minutes >= 10;
    if (!bad && !good) return;
    final delta = bad ? 1.0 : -0.5;
    for (final k in ['f:${_norm(title)}', if (_group(title) != null) _group(title)!]) {
      final v = (((_health[k] as num?) ?? 0).toDouble() + delta).clamp(-2.0, 4.0);
      _health[k] = v;
    }
    await _save();
  }
}
