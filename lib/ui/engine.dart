import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:media_kit_video/media_kit_video.dart' as mkv;
import 'package:video_player/video_player.dart' as vp;

import '../api/sub_align.dart';
import '../data/crash_log.dart';
import 'ui_scale.dart';

/// An audio or subtitle track inside the file.
class ETrack {
  final String id;
  final String? title;
  final String? language;
  const ETrack(this.id, this.title, this.language);
}

class ETracks {
  final List<ETrack> audio;
  final List<ETrack> subtitle;
  const ETracks(this.audio, this.subtitle);
}

class ETrackNow {
  final ETrack audio;
  const ETrackNow(this.audio);
}

/// What the player screen reads at any moment.
class EState {
  final Engine _e;
  EState(this._e);
  Duration get position => _e._d?.position ?? Duration.zero;
  Duration get duration => _e._d?.duration ?? Duration.zero;
  bool get playing => _e._d?.playing ?? false;
  Duration get buffer => _e._d?.buffer ?? Duration.zero;
  ETracks get tracks => ETracks(_e._d?.audio ?? const [], _e._d?.subtitles ?? const []);
}

/// Live updates for the player screen (survive a switch of engine).
class EStreams {
  final position = StreamController<Duration>.broadcast();
  final duration = StreamController<Duration>.broadcast();
  final playing = StreamController<bool>.broadcast();
  final buffering = StreamController<bool>.broadcast();
  final completed = StreamController<bool>.broadcast();
  final tracks = StreamController<ETracks>.broadcast();
  final track = StreamController<ETrackNow>.broadcast();

  void close() {
    for (final c in [position, duration, playing, buffering, completed, tracks, track]) {
      c.close();
    }
  }
}

class EStreamView {
  final EStreams _s;
  EStreamView(this._s);
  Stream<Duration> get position => _s.position.stream;
  Stream<Duration> get duration => _s.duration.stream;
  Stream<bool> get playing => _s.playing.stream;
  Stream<bool> get buffering => _s.buffering.stream;
  Stream<bool> get completed => _s.completed.stream;
  Stream<ETracks> get tracks => _s.tracks.stream;
  Stream<ETrackNow> get track => _s.track.stream;
}

/// The playback engine.
///
/// On Android it plays with ExoPlayer (Android's own player, the one Netflix,
/// Shahid and VortX use): hardware decoding straight to the screen and the
/// system's own lip-sync for Bluetooth speakers. If ExoPlayer can't play a
/// file (rare codecs, no playable sound track…) it moves to mpv by itself,
/// from the same second. iPhone keeps mpv.
class Engine {
  Engine({this.preferExo = true});

  /// Read when [open] runs (settings may say mpv).
  bool preferExo;
  final _s = EStreams();
  late final state = EState(this);
  late final stream = EStreamView(_s);

  /// Bumps when the picture widget changes (engine switched).
  final changed = ValueNotifier<int>(0);

  /// 'ExoPlayer' or 'mpv'.
  String get name => _d is _Exo ? 'ExoPlayer' : 'mpv';

  _Driver? _d;
  final _props = <String, String>{};
  String? _url;
  Map<String, String>? _headers;
  bool _disposed = false;
  _Sub _sub = const _Sub.none();

  /// [start]: where to begin (resume point), so the file is opened once at
  /// the right place instead of starting at 0 and jumping.
  Future<void> open(String url, Map<String, String>? headers, {Duration start = Duration.zero}) async {
    _url = url;
    _headers = headers;
    if (preferExo && Platform.isAndroid) {
      try {
        final exo = _Exo(_s, _fatal);
        _d = exo;
        await exo.open(url, headers ?? const {}, _props, start);
        changed.value++;
        return;
      } catch (e) {
        CrashLog.add('ExoPlayer → mpv: $e');
        await _d?.dispose();
        _d = null;
      }
    }
    await _useMpv(start);
  }

  Future<void> _useMpv(Duration at) async {
    if (_disposed) return;
    final m = _Mpv(_s);
    _d = m;
    await m.open(_url!, _headers, _props, at);
    await _applySub();
    changed.value++;
  }

  bool _switching = false;
  Future<void> _fatal(Duration at) async {
    if (_switching || _disposed || _d is! _Exo) return;
    _switching = true;
    CrashLog.add('ExoPlayer stopped at $at → mpv');
    final old = _d;
    _d = null;
    changed.value++;
    await old?.dispose();
    await _useMpv(at);
    _switching = false;
  }

  /// Set mpv options (kept for when mpv is used; ExoPlayer reads sub-delay).
  Future<void> setProps(Map<String, String> p) async {
    _props.addAll(p);
    await _d?.setProps(p);
  }

  Future<void> seek(Duration t) async => _d?.seek(t);
  Future<void> playOrPause() async => _d?.playOrPause();
  Future<void> pause() async => _d?.pause();
  Future<void> setAudioTrack(ETrack t) async => _d?.setAudio(t);

  Future<void> subtitleText(String body) async {
    _sub = _Sub.text(body);
    await _applySub();
  }

  Future<void> subtitleUrl(String url) async {
    _sub = _Sub.url(url);
    await _applySub();
  }

  Future<void> subtitleOff() async {
    _sub = const _Sub.none();
    await _applySub();
  }

  Future<void> setEmbeddedSubtitle(ETrack t) async {
    _sub = _Sub.embedded(t);
    await _applySub();
  }

  Future<void> _applySub() async => _d?.setSub(_sub);

  Widget view({required TextStyle style, required EdgeInsets padding}) =>
      ValueListenableBuilder<int>(
        valueListenable: changed,
        builder: (_, __, ___) => _d?.view(style, padding) ?? const ColoredBox(color: Colors.black),
      );

  Future<void> dispose() async {
    _disposed = true;
    await _d?.dispose();
    _d = null;
    _s.close();
  }
}

class _Sub {
  final int kind; // 0 none, 1 text, 2 url, 3 embedded
  final String? value;
  final ETrack? track;
  const _Sub.none()
      : kind = 0,
        value = null,
        track = null;
  const _Sub.text(String this.value)
      : kind = 1,
        track = null;
  const _Sub.url(String this.value)
      : kind = 2,
        track = null;
  const _Sub.embedded(ETrack this.track)
      : kind = 3,
        value = null;
}

abstract class _Driver {
  Duration get position;
  Duration get duration;
  bool get playing;
  Duration get buffer;
  List<ETrack> get audio;
  List<ETrack> get subtitles;
  Future<void> setProps(Map<String, String> p);
  Future<void> seek(Duration t);
  Future<void> playOrPause();
  Future<void> pause();
  Future<void> setAudio(ETrack t);
  Future<void> setSub(_Sub s);
  Widget view(TextStyle style, EdgeInsets padding);
  Future<void> dispose();
}

// ---------------------------------------------------------------- mpv

class _Mpv implements _Driver {
  _Mpv(this._s);
  final EStreams _s;
  final mk.Player _p = mk.Player(
    configuration: const mk.PlayerConfiguration(bufferSize: 128 * 1024 * 1024),
  );
  late final mkv.VideoController _v = mkv.VideoController(
    _p,
    configuration: Platform.isAndroid
        ? const mkv.VideoControllerConfiguration(vo: 'mediacodec_embed', hwdec: 'mediacodec')
        : const mkv.VideoControllerConfiguration(enableHardwareAcceleration: true),
  );
  final _subs = <StreamSubscription>[];
  final _audioById = <String, mk.AudioTrack>{};
  final _subById = <String, mk.SubtitleTrack>{};

  ETrack _a(mk.AudioTrack t) {
    _audioById[t.id] = t;
    return ETrack(t.id, t.title, t.language);
  }

  ETrack _st(mk.SubtitleTrack t) {
    _subById[t.id] = t;
    return ETrack(t.id, t.title, t.language);
  }

  Future<void> open(String url, Map<String, String>? headers, Map<String, String> props, Duration at) async {
    await setProps(props);
    void fwd<T>(Stream<T> src, StreamController<T> dst) =>
        _subs.add(src.listen((v) => dst.isClosed ? null : dst.add(v)));
    fwd(_p.stream.position, _s.position);
    fwd(_p.stream.duration, _s.duration);
    fwd(_p.stream.playing, _s.playing);
    fwd(_p.stream.buffering, _s.buffering);
    fwd(_p.stream.completed, _s.completed);
    _subs.add(_p.stream.tracks.listen((t) {
      if (!_s.tracks.isClosed) {
        _s.tracks.add(ETracks(t.audio.map(_a).toList(), t.subtitle.map(_st).toList()));
      }
    }));
    _subs.add(_p.stream.track.listen((t) {
      if (!_s.track.isClosed) _s.track.add(ETrackNow(_a(t.audio)));
    }));
    if (at > Duration.zero) {
      await setProps({'start': (at.inMilliseconds / 1000).toStringAsFixed(1)});
    }
    await _p.open(mk.Media(url, httpHeaders: headers));
  }

  @override
  Future<void> setProps(Map<String, String> p) async {
    final native = _p.platform;
    if (native is mk.NativePlayer) {
      for (final e in p.entries) {
        try {
          await native.setProperty(e.key, e.value);
        } catch (_) {}
      }
    }
  }

  @override
  Duration get position => _p.state.position;
  @override
  Duration get duration => _p.state.duration;
  @override
  bool get playing => _p.state.playing;
  @override
  Duration get buffer => _p.state.buffer;
  @override
  List<ETrack> get audio => _p.state.tracks.audio.map(_a).toList();
  @override
  List<ETrack> get subtitles => _p.state.tracks.subtitle.map(_st).toList();
  @override
  Future<void> seek(Duration t) => _p.seek(t);
  @override
  Future<void> playOrPause() => _p.playOrPause();
  @override
  Future<void> pause() => _p.pause();
  @override
  Future<void> setAudio(ETrack t) async {
    final a = _audioById[t.id];
    if (a != null) await _p.setAudioTrack(a);
  }

  @override
  Future<void> setSub(_Sub s) async {
    switch (s.kind) {
      case 1:
        await _p.setSubtitleTrack(mk.SubtitleTrack.data(s.value!));
      case 2:
        await _p.setSubtitleTrack(mk.SubtitleTrack.uri(s.value!));
      case 3:
        final t = _subById[s.track!.id];
        if (t != null) await _p.setSubtitleTrack(t);
      default:
        await _p.setSubtitleTrack(mk.SubtitleTrack.no());
    }
  }

  @override
  Widget view(TextStyle style, EdgeInsets padding) => mkv.Video(
        controller: _v,
        controls: mkv.NoVideoControls,
        subtitleViewConfiguration: mkv.SubtitleViewConfiguration(
          style: style,
          textAlign: TextAlign.center,
          padding: padding,
        ),
      );

  @override
  Future<void> dispose() async {
    for (final s in _subs) {
      await s.cancel();
    }
    await _p.dispose();
  }
}

// ---------------------------------------------------------------- ExoPlayer

class _Cue {
  final int start, end;
  final String text;
  const _Cue(this.start, this.end, this.text);
}

TextDirection _dir(String t) =>
    RegExp(r'[\u0590-\u08FF\uFB1D-\uFEFC]').hasMatch(t) ? TextDirection.rtl : TextDirection.ltr;

List<_Cue> _parseCues(String body) {
  final out = <_Cue>[];
  final time = RegExp(r'(\d+):(\d{2}):(\d{2})[,.](\d{1,3})');
  final lines = body.replaceAll('\r', '').split('\n');
  int ms(Match m) =>
      int.parse(m[1]!) * 3600000 +
      int.parse(m[2]!) * 60000 +
      int.parse(m[3]!) * 1000 +
      int.parse(m[4]!.padRight(3, '0'));
  for (var i = 0; i < lines.length; i++) {
    if (!lines[i].contains('-->')) continue;
    final t = time.allMatches(lines[i]).toList();
    if (t.length < 2) continue;
    final text = <String>[];
    var j = i + 1;
    while (j < lines.length && lines[j].trim().isNotEmpty) {
      text.add(lines[j].replaceAll(RegExp(r'<[^>]+>|\{[^}]+\}'), '').trim());
      j++;
    }
    out.add(_Cue(ms(t[0]), ms(t[1]), text.join('\n')));
    i = j;
  }
  out.sort((a, b) => a.start.compareTo(b.start));
  return out;
}

class _Exo implements _Driver {
  _Exo(this._s, this._onFatal);
  final EStreams _s;
  final Future<void> Function(Duration at) _onFatal;
  late vp.VideoPlayerController _c;
  List<ETrack> _audio = const [];
  ETrack? _current;

  final _caption = ValueNotifier<String>('');
  List<_Cue> _cues = const [];
  int _subDelayMs = 0;
  int _subGen = 0;

  bool _lastPlaying = false, _lastBuffering = true, _lastDone = false;
  Duration _lastDur = Duration.zero;

  Future<void> open(String url, Map<String, String> headers, Map<String, String> props, Duration at) async {
    await setProps(props);
    _c = vp.VideoPlayerController.networkUrl(
      Uri.parse(url),
      httpHeaders: headers,
      viewType: vp.VideoViewType.platformView,
      videoPlayerOptions: vp.VideoPlayerOptions(mixWithOthers: false),
    );
    if (!_s.buffering.isClosed) _s.buffering.add(true);
    await _c.initialize().timeout(const Duration(seconds: 25));
    if (_c.value.hasError) throw Exception(_c.value.errorDescription);
    await _readTracks();
    // A sound track ExoPlayer can't play (e.g. DTS on some TVs) means silence:
    // let mpv handle that file instead.
    if (_audio.isNotEmpty && !_audio.any((t) => t.id == _current?.id)) {
      throw Exception('no playable audio track');
    }
    if (at > Duration.zero && at < _c.value.duration) await _c.seekTo(at);
    _c.addListener(_tick);
    await _c.play();
    _tick();
  }

  Future<void> _readTracks() async {
    try {
      if (!_c.isAudioTrackSupportAvailable()) return;
      final t = await _c.getAudioTracks();
      _audio = [for (final a in t) ETrack(a.id, a.label, a.language)];
      final sel = t.where((a) => a.isSelected).toList();
      _current = sel.isEmpty ? null : ETrack(sel.first.id, sel.first.label, sel.first.language);
      if (!_s.tracks.isClosed) _s.tracks.add(ETracks(_audio, const []));
      if (_current != null && !_s.track.isClosed) _s.track.add(ETrackNow(_current!));
    } catch (_) {}
  }

  void _tick() {
    final v = _c.value;
    if (v.hasError) {
      _c.removeListener(_tick);
      _onFatal(v.position);
      return;
    }
    if (!_s.position.isClosed) _s.position.add(v.position);
    if (v.duration != _lastDur && v.duration > Duration.zero) {
      _lastDur = v.duration;
      _s.duration.add(v.duration);
    }
    if (v.isPlaying != _lastPlaying) {
      _lastPlaying = v.isPlaying;
      _s.playing.add(v.isPlaying);
    }
    final buffering = v.isBuffering && !v.isCompleted;
    if (buffering != _lastBuffering) {
      _lastBuffering = buffering;
      _s.buffering.add(buffering);
    }
    if (v.isCompleted != _lastDone) {
      _lastDone = v.isCompleted;
      _s.completed.add(v.isCompleted);
    }
    _updateCaption(v.position);
  }

  void _updateCaption(Duration pos) {
    if (_cues.isEmpty) {
      if (_caption.value.isNotEmpty) _caption.value = '';
      return;
    }
    final t = pos.inMilliseconds - _subDelayMs;
    var lo = 0, hi = _cues.length - 1, found = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (_cues[mid].start <= t) {
        found = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    var text = '';
    for (var i = found; i >= 0 && i > found - 3; i--) {
      if (_cues[i].end > t) {
        text = _cues[i].text;
        break;
      }
    }
    if (_caption.value != text) _caption.value = text;
  }

  @override
  Future<void> setProps(Map<String, String> p) async {
    final d = double.tryParse(p['sub-delay'] ?? '');
    if (d != null) _subDelayMs = (d * 1000).round();
  }

  @override
  Duration get position => _c.value.position;
  @override
  Duration get duration => _c.value.duration;
  @override
  bool get playing => _c.value.isPlaying;
  @override
  Duration get buffer {
    final b = _c.value.buffered;
    return b.isEmpty ? Duration.zero : b.last.end;
  }

  @override
  List<ETrack> get audio => _audio;
  @override
  List<ETrack> get subtitles => const [];
  @override
  Future<void> seek(Duration t) => _c.seekTo(t);
  @override
  Future<void> playOrPause() => _c.value.isPlaying ? _c.pause() : _c.play();
  @override
  Future<void> pause() => _c.pause();

  @override
  Future<void> setAudio(ETrack t) async {
    try {
      await _c.selectAudioTrack(t.id);
      await _readTracks();
    } catch (_) {}
  }

  @override
  Future<void> setSub(_Sub s) async {
    final gen = ++_subGen;
    String? body;
    if (s.kind == 1) body = s.value;
    if (s.kind == 2) body = await SubAlign.fetch(s.value!);
    if (gen != _subGen) return;
    _cues = body == null ? const [] : _parseCues(body);
    _updateCaption(_c.value.position);
  }

  @override
  Widget view(TextStyle style, EdgeInsets padding) => LayoutBuilder(builder: (context, c) {
        Widget video = Center(
          child: AspectRatio(
            aspectRatio: _c.value.isInitialized && _c.value.aspectRatio > 0 ? _c.value.aspectRatio : 16 / 9,
            child: vp.VideoPlayer(_c),
          ),
        );
        // The app is drawn smaller on TV (see UiScale). The video is a real
        // Android surface, so it is laid out at its true size and scaled back.
        final s = UiScale.value;
        if (s != 1) {
          video = OverflowBox(
            minWidth: c.maxWidth * s,
            maxWidth: c.maxWidth * s,
            minHeight: c.maxHeight * s,
            maxHeight: c.maxHeight * s,
            child: Transform.scale(scale: 1 / s, child: video),
          );
        }
        return Stack(fit: StackFit.expand, children: [
          const ColoredBox(color: Colors.black),
          video,
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Padding(
              padding: padding,
              child: ValueListenableBuilder<String>(
                valueListenable: _caption,
                builder: (_, text, __) => text.isEmpty
                    ? const SizedBox.shrink()
                    : Text(text, textAlign: TextAlign.center, textDirection: _dir(text), style: style),
              ),
            ),
          ),
        ]);
      });

  @override
  Future<void> dispose() async {
    _c.removeListener(_tick);
    await _c.dispose();
  }
}
