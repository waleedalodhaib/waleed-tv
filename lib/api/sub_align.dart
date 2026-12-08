import 'dart:convert';

import 'package:http/http.dart' as http;

/// Lines up a subtitle (e.g. from SubDL) with a reference that is already
/// timed to the playing file (Subtitle Sync), like SubSync does: it finds the
/// delay and the frame-rate stretch that make the two agree best, then
/// rewrites the times.
class SubAlign {
  static final _srt = RegExp(r'(\d{1,2}):(\d{2}):(\d{2})[,.](\d{1,3})\s*-->\s*(\d{1,2}):(\d{2}):(\d{2})[,.](\d{1,3})');
  static final _ass = RegExp(r'^(Dialogue:\s*[^,]*,)(\d+):(\d{2}):(\d{2})\.(\d{2}),(\d+):(\d{2}):(\d{2})\.(\d{2})', multiLine: true);

  static double _t(String h, String m, String s, String f) =>
      int.parse(h) * 3600 + int.parse(m) * 60 + int.parse(s) + int.parse(f.padRight(3, '0').substring(0, 3)) / 1000;

  /// Start times (seconds) of every line.
  static List<double> starts(String text) {
    final out = <double>[];
    for (final m in _srt.allMatches(text)) {
      out.add(_t(m[1]!, m[2]!, m[3]!, m[4]!));
    }
    if (out.isEmpty) {
      for (final m in _ass.allMatches(text)) {
        out.add(_t(m[2]!, m[3]!, m[4]!, '${m[5]!}0'));
      }
    }
    out.sort();
    return out;
  }

  static Future<String?> fetch(String url) async {
    try {
      final r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) return null;
      return utf8.decode(r.bodyBytes, allowMalformed: true);
    } catch (_) {
      return null;
    }
  }

  static int _near(List<double> sorted, double x, double tol) {
    var lo = 0, hi = sorted.length - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final v = sorted[mid];
      if ((v - x).abs() <= tol) return 1;
      if (v < x) {
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return 0;
  }

  static int _score(List<double> sub, List<double> ref, double scale, double offset, double tol) {
    var n = 0;
    for (final t in sub) {
      n += _near(ref, t * scale + offset, tol);
    }
    return n;
  }

  /// Best (scale, offset). Null when the two don't match well enough.
  /// Fast: votes on the gap between every nearby pair of lines (a histogram),
  /// instead of trying every possible delay.
  static (double, double)? find(List<double> sub, List<double> ref) {
    if (sub.length < 20 || ref.length < 20) return null;
    var best = (1.0, 0.0, -1);
    for (final scale in const [1.0, 25 / 23.976, 23.976 / 25, 24 / 23.976, 23.976 / 24]) {
      final votes = <int, int>{};
      var j0 = 0;
      for (final t0 in sub) {
        final t = t0 * scale;
        while (j0 < ref.length && ref[j0] < t - 120) {
          j0++;
        }
        for (var j = j0; j < ref.length && ref[j] <= t + 120; j++) {
          final bin = ((ref[j] - t) * 4).round(); // 0.25 s bins
          votes[bin] = (votes[bin] ?? 0) + 1;
        }
      }
      for (final e in votes.entries) {
        if (e.value > best.$3) best = (scale, e.key / 4, e.value);
      }
    }
    // Confirm and fine-tune around the winner.
    var fine = (best.$1, best.$2, _score(sub, ref, best.$1, best.$2, 0.25));
    for (var o = best.$2 - 0.4; o <= best.$2 + 0.4; o += 0.05) {
      final s = _score(sub, ref, best.$1, o, 0.25);
      if (s > fine.$3) fine = (best.$1, o, s);
    }
    final matched = _score(sub, ref, fine.$1, fine.$2, 0.5);
    final need = (sub.length < ref.length ? sub.length : ref.length) * 0.3;
    if (matched < need) return null;
    return (fine.$1, fine.$2);
  }

  static String _fmtSrt(double t) {
    if (t < 0) t = 0;
    final ms = (t * 1000).round();
    final h = ms ~/ 3600000, m = (ms ~/ 60000) % 60, s = (ms ~/ 1000) % 60, f = ms % 1000;
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')},${f.toString().padLeft(3, '0')}';
  }

  static String _fmtAss(double t) {
    if (t < 0) t = 0;
    final cs = (t * 100).round();
    final h = cs ~/ 360000, m = (cs ~/ 6000) % 60, s = (cs ~/ 100) % 60, f = cs % 100;
    return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}.${f.toString().padLeft(2, '0')}';
  }

  /// Rewrites every time: new = old × scale + offset.
  static String apply(String text, double scale, double offset) {
    if (_srt.hasMatch(text)) {
      return text.replaceAllMapped(_srt, (m) {
        final a = _t(m[1]!, m[2]!, m[3]!, m[4]!) * scale + offset;
        final b = _t(m[5]!, m[6]!, m[7]!, m[8]!) * scale + offset;
        return '${_fmtSrt(a)} --> ${_fmtSrt(b)}';
      });
    }
    return text.replaceAllMapped(_ass, (m) {
      final a = _t(m[2]!, m[3]!, m[4]!, '${m[5]!}0') * scale + offset;
      final b = _t(m[6]!, m[7]!, m[8]!, '${m[9]!}0') * scale + offset;
      return '${m[1]}${_fmtAss(a)},${_fmtAss(b)}';
    });
  }
}


/// Entry point for compute(): [sub starts, ref starts] -> (scale, offset)?
(double, double)? alignSubtitles(List<List<double>> args) => SubAlign.find(args[0], args[1]);
