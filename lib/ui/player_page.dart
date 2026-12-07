import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../api/models.dart';
import '../data/progress_store.dart';
import 'widgets.dart';

class PlayerPage extends StatefulWidget {
  final MetaItem meta;
  final String type;
  final String videoId;
  final String? episodeLabel;
  final StreamItem stream;
  final String url;

  const PlayerPage({
    super.key,
    required this.meta,
    required this.type,
    required this.videoId,
    required this.stream,
    required this.url,
    this.episodeLabel,
  });

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  late final Player _player = Player(
    configuration: const PlayerConfiguration(bufferSize: 64 * 1024 * 1024),
  );
  late final VideoController _video = VideoController(
    _player,
    configuration: const VideoControllerConfiguration(enableHardwareAcceleration: true),
  );
  final _focus = FocusNode();
  final _subs = <StreamSubscription>[];
  Timer? _saveTimer;
  Timer? _hideTimer;
  bool _resumed = false;
  bool _overlay = true;
  Duration _resumeAt = Duration.zero;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _start();
  }

  Future<void> _start() async {
    final saved = await ProgressStore.instance.get(widget.videoId);
    if (saved != null && !saved.finished && saved.positionMs > 30000) {
      _resumeAt = Duration(milliseconds: saved.positionMs - 5000);
    }
    _subs.add(_player.stream.duration.listen((d) {
      if (!_resumed && d > Duration.zero) {
        _resumed = true;
        if (_resumeAt > Duration.zero && _resumeAt < d) _player.seek(_resumeAt);
      }
    }));
    await _player.open(Media(widget.url, httpHeaders: widget.stream.headers));
    _saveTimer = Timer.periodic(const Duration(seconds: 10), (_) => _save());
    _bumpOverlay();
  }

  Future<void> _save() async {
    final pos = _player.state.position;
    final dur = _player.state.duration;
    if (dur <= Duration.zero || pos <= Duration.zero) return;
    await ProgressStore.instance.put(Progress(
      videoId: widget.videoId,
      metaId: widget.meta.id,
      type: widget.type,
      name: widget.meta.name,
      poster: widget.meta.poster,
      episodeLabel: widget.episodeLabel,
      positionMs: pos.inMilliseconds,
      durationMs: dur.inMilliseconds,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    ));
  }

  void _bumpOverlay() {
    if (!mounted) return;
    setState(() => _overlay = true);
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _player.state.playing) setState(() => _overlay = false);
    });
  }

  void _seekBy(int seconds) {
    final d = _player.state.duration;
    var t = _player.state.position + Duration(seconds: seconds);
    if (t < Duration.zero) t = Duration.zero;
    if (d > Duration.zero && t > d) t = d;
    _player.seek(t);
    _bumpOverlay();
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.select ||
        k == LogicalKeyboardKey.enter ||
        k == LogicalKeyboardKey.space ||
        k == LogicalKeyboardKey.mediaPlayPause) {
      if (e is KeyDownEvent) {
        _player.playOrPause();
        _bumpOverlay();
      }
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowRight || k == LogicalKeyboardKey.mediaFastForward) {
      _seekBy(10);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.mediaRewind) {
      _seekBy(-10);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowDown) {
      _bumpOverlay();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  String _fmt(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  @override
  void dispose() {
    _save();
    _saveTimer?.cancel();
    _hideTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _player.dispose();
    _focus.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _onKey,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _bumpOverlay,
          onDoubleTap: () {
            _player.playOrPause();
            _bumpOverlay();
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              Video(controller: _video, controls: NoVideoControls),
              StreamBuilder<bool>(
                stream: _player.stream.buffering,
                builder: (_, s) => (s.data ?? true)
                    ? const Center(child: CircularProgressIndicator(color: kAccent))
                    : const SizedBox.shrink(),
              ),
              AnimatedOpacity(
                opacity: _overlay ? 1 : 0,
                duration: const Duration(milliseconds: 250),
                child: IgnorePointer(
                  ignoring: !_overlay,
                  // Time bar always left-to-right, so remote right = forward.
                  child: Directionality(textDirection: TextDirection.ltr, child: _overlayUi()),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _overlayUi() {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.black54, Colors.transparent, Colors.transparent, Colors.black87],
          stops: [0, 0.25, 0.6, 1],
        ),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(32, 20, 32, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                IconButton(
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.episodeLabel == null
                        ? widget.meta.name
                        : '${widget.meta.name} · ${widget.episodeLabel}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                ),
              ]),
              const Spacer(),
              StreamBuilder<Duration>(
                stream: _player.stream.position,
                builder: (_, __) {
                  final pos = _player.state.position;
                  final dur = _player.state.duration;
                  final v = dur.inMilliseconds <= 0
                      ? 0.0
                      : (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0);
                  return Column(children: [
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 4,
                        activeTrackColor: kAccent,
                        thumbColor: kAccent,
                      ),
                      child: Slider(
                        value: v,
                        onChanged: dur.inMilliseconds <= 0
                            ? null
                            : (x) => _player.seek(Duration(
                                milliseconds: (x * dur.inMilliseconds).round())),
                      ),
                    ),
                    Row(children: [
                      Text(_fmt(pos)),
                      const Spacer(),
                      IconButton(
                        iconSize: 30,
                        icon: const Icon(Icons.replay_10),
                        onPressed: () => _seekBy(-10),
                      ),
                      StreamBuilder<bool>(
                        stream: _player.stream.playing,
                        builder: (_, s) => IconButton(
                          iconSize: 44,
                          icon: Icon((s.data ?? false)
                              ? Icons.pause_circle_filled
                              : Icons.play_circle_fill),
                          onPressed: () {
                            _player.playOrPause();
                            _bumpOverlay();
                          },
                        ),
                      ),
                      IconButton(
                        iconSize: 30,
                        icon: const Icon(Icons.forward_10),
                        onPressed: () => _seekBy(10),
                      ),
                      const Spacer(),
                      Text(_fmt(dur)),
                    ]),
                  ]);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
