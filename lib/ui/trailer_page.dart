import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/models.dart';
import '../api/trailer.dart';
import 'screensaver.dart';
import 'widgets.dart';

/// Full-screen trailer with sound and a seek bar.
/// Remote: OK pause/play, ←/→ 10 s. Touch: tap to show controls, drag the bar.
/// If it can't start here within a few seconds, it opens in the YouTube app.
class TrailerPage extends StatefulWidget {
  final MetaItem meta;
  const TrailerPage({super.key, required this.meta});

  static Future<void> open(BuildContext context, MetaItem m) => Navigator.of(context, rootNavigator: true)
      .push(MaterialPageRoute(builder: (_) => TrailerPage(meta: m)));

  @override
  State<TrailerPage> createState() => _TrailerPageState();
}

class _TrailerPageState extends State<TrailerPage> {
  final _player = Player();
  late final _video = VideoController(_player);
  String? _error;
  bool _controls = true;
  bool _started = false;
  Timer? _hide, _watchdog;
  String? _ytId;

  @override
  void initState() {
    super.initState();
    Screensaver.hold();
    _start();
    _player.stream.completed.listen((done) {
      if (done && mounted) Navigator.of(context).maybePop();
    });
    _player.stream.playing.listen((p) {
      if (p && !_started) {
        _started = true;
        _watchdog?.cancel();
        _autoHide();
      }
    });
  }

  Future<void> _openYouTube() async {
    final id = _ytId ?? (await Trailers.instance.idsFor(widget.meta)).firstOrNull;
    if (id == null) {
      if (mounted) setState(() => _error = 'ما لقيت إعلان لهذا العمل');
      return;
    }
    final ok = await launchUrl(Uri.parse('https://www.youtube.com/watch?v=$id'),
        mode: LaunchMode.externalApplication);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).maybePop();
    } else {
      setState(() => _error = 'ما قدرت أشغّل الإعلان');
    }
  }

  Future<void> _start() async {
    final ids = await Trailers.instance.idsFor(widget.meta);
    _ytId = ids.firstOrNull;
    // 720p keeps it light on phones and TV boxes.
    final l = await Trailers.instance.forTitle(widget.meta, maxHeight: 720);
    if (!mounted) return;
    if (l == null) {
      await _openYouTube();
      return;
    }
    // Still not playing after 12 s (YouTube slowed the link): use the YouTube app.
    _watchdog = Timer(const Duration(seconds: 12), () {
      if (!_started && mounted) _openYouTube();
    });
    await _player.open(Media(l.$1));
    if (l.$2 != null) await _player.setAudioTrack(AudioTrack.uri(l.$2!));
  }

  void _autoHide() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 3), () {
      if (mounted && _player.state.playing) setState(() => _controls = false);
    });
  }

  void _show() {
    setState(() => _controls = true);
    _autoHide();
  }

  void _seekBy(int s) {
    final d = _player.state.duration;
    var t = _player.state.position + Duration(seconds: s);
    if (t < Duration.zero) t = Duration.zero;
    if (d > Duration.zero && t > d) t = d - const Duration(seconds: 1);
    _player.seek(t);
    _show();
  }

  @override
  void dispose() {
    _hide?.cancel();
    _watchdog?.cancel();
    Screensaver.release();
    _player.dispose();
    super.dispose();
  }

  String _fmt(Duration d) =>
      '${d.inMinutes}:${d.inSeconds.remainder(60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final vp = MediaQuery.viewPaddingOf(context);
    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        autofocus: true,
        onKeyEvent: (_, e) {
          if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
          if (OkGuard.isOk(e.logicalKey)) {
            if (e is KeyDownEvent) _player.playOrPause();
            _show();
            return KeyEventResult.handled;
          }
          if (e.logicalKey == LogicalKeyboardKey.arrowLeft) {
            _seekBy(-10);
            return KeyEventResult.handled;
          }
          if (e.logicalKey == LogicalKeyboardKey.arrowRight) {
            _seekBy(10);
            return KeyEventResult.handled;
          }
          if (e.logicalKey == LogicalKeyboardKey.arrowUp || e.logicalKey == LogicalKeyboardKey.arrowDown) {
            _show();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _controls ? setState(() => _controls = false) : _show(),
          onDoubleTap: () {
            _player.playOrPause();
            _show();
          },
          child: Stack(fit: StackFit.expand, children: [
            Video(controller: _video, controls: NoVideoControls),
            if (!_started && _error == null)
              const Center(child: CircularProgressIndicator(color: kAccent)),
            if (_error != null)
              Center(child: Text(_error!, style: const TextStyle(fontSize: 20))),
            // Controls
            AnimatedOpacity(
              opacity: _controls ? 1 : 0,
              duration: const Duration(milliseconds: 200),
              child: IgnorePointer(
                ignoring: !_controls,
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.black54, Colors.transparent, Colors.transparent, Colors.black87],
                      stops: [0, 0.2, 0.6, 1],
                    ),
                  ),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(24 + vp.left, 18 + vp.top, 24 + vp.right, 18 + vp.bottom),
                    child: Column(children: [
                      Row(children: [
                        if (Platform.isIOS) ...[
                          GestureDetector(
                            onTap: () => Navigator.of(context).maybePop(),
                            child: const BackArrowBody(),
                          ),
                          const SizedBox(width: 12),
                        ],
                        Expanded(
                          child: Text('الإعلان · ${widget.meta.name}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                        ),
                        GestureDetector(
                          onTap: _openYouTube,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(
                              color: Colors.white12,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Text('افتح في يوتيوب', style: TextStyle(fontSize: 13)),
                          ),
                        ),
                      ]),
                      const Spacer(),
                      StreamBuilder<Duration>(
                        stream: _player.stream.position,
                        builder: (context, _) {
                          final pos = _player.state.position;
                          final dur = _player.state.duration;
                          final v = dur.inMilliseconds <= 0
                              ? 0.0
                              : (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0);
                          return Directionality(
                            textDirection: TextDirection.ltr,
                            child: Row(children: [
                              GestureDetector(
                                onTap: () {
                                  _player.playOrPause();
                                  _show();
                                },
                                child: Icon(
                                  _player.state.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                  size: 34,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text(_fmt(pos), style: const TextStyle(fontSize: 13)),
                              Expanded(
                                child: SliderTheme(
                                  data: SliderTheme.of(context).copyWith(
                                    trackHeight: 3,
                                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                                    activeTrackColor: kAccent,
                                    inactiveTrackColor: Colors.white24,
                                    thumbColor: Colors.white,
                                  ),
                                  child: Slider(
                                    value: v,
                                    onChanged: (x) {
                                      _player.seek(Duration(milliseconds: (dur.inMilliseconds * x).round()));
                                      _show();
                                    },
                                  ),
                                ),
                              ),
                              Text(_fmt(dur), style: const TextStyle(fontSize: 13)),
                            ]),
                          );
                        },
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
