import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../api/models.dart';
import '../api/subtitles.dart';
import '../data/progress_store.dart';
import 'playback.dart';
import 'tv_pointer.dart';
import '../data/settings_store.dart';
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
  List<SubtitleItem> _subs2 = const [];
  late final Episode? _next = Playback.next(widget.meta, widget.videoId);
  bool _goingNext = false;
  String _subLabel = 'بدون';

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    TvPointer.instance.suspend();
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
    _subs.add(_player.stream.completed.listen((done) async {
      if (!done || _next == null || _goingNext) return;
      if (await SettingsStore.instance.autoNext()) _playNext();
    }));
    await _player.open(Media(widget.url, httpHeaders: widget.stream.headers));
    _saveTimer = Timer.periodic(const Duration(seconds: 10), (_) => _save());
    _bumpOverlay();
    _loadSubtitles();
  }

  Future<void> _playNext() async {
    if (_next == null || _goingNext || !mounted) return;
    _goingNext = true;
    await _save();
    await _player.pause();
    if (!mounted) return;
    await Playback.start(context, widget.meta, widget.type, _next, replace: true);
  }

  Future<void> _loadSubtitles() async {
    final list = await Subtitles.find(widget.type, widget.videoId);
    if (!mounted) return;
    setState(() => _subs2 = list);
    // Arabic on by default, unless the file already has an Arabic track.
    await Future.delayed(const Duration(seconds: 2));
    final embeddedAr = _player.state.tracks.subtitle
        .any((t) => (t.language ?? '').toLowerCase().startsWith('ar'));
    if (embeddedAr) {
      final t = _player.state.tracks.subtitle
          .firstWhere((t) => (t.language ?? '').toLowerCase().startsWith('ar'));
      await _player.setSubtitleTrack(t);
      if (mounted) setState(() => _subLabel = 'العربية (من الملف)');
      return;
    }
    final ar = list.where((s) => s.lang == 'ara').firstOrNull;
    if (ar != null) await _useExternal(ar);
  }

  Future<void> _useExternal(SubtitleItem s) async {
    await _player.setSubtitleTrack(SubtitleTrack.uri(s.url, title: s.label, language: s.lang));
    if (mounted) setState(() => _subLabel = s.label);
  }

  Future<void> _pickSubtitle() async {
    final embedded = _player.state.tracks.subtitle
        .where((t) => t.id != 'auto' && t.id != 'no')
        .toList();
    await showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1A1512),
      builder: (ctx) => ListView(
        children: [
          ListTile(
            autofocus: true,
            leading: const Icon(Icons.subtitles_off),
            title: const Text('بدون ترجمة'),
            onTap: () {
              _player.setSubtitleTrack(SubtitleTrack.no());
              setState(() => _subLabel = 'بدون');
              Navigator.pop(ctx);
            },
          ),
          for (final t in embedded)
            ListTile(
              leading: const Icon(Icons.subtitles),
              title: Text('${t.title ?? t.language ?? t.id} (من الملف)'),
              onTap: () {
                _player.setSubtitleTrack(t);
                setState(() => _subLabel = '${t.title ?? t.language ?? t.id}');
                Navigator.pop(ctx);
              },
            ),
          for (final s in _subs2)
            ListTile(
              leading: const Icon(Icons.closed_caption),
              title: Text(s.label),
              onTap: () {
                _useExternal(s);
                Navigator.pop(ctx);
              },
            ),
        ],
      ),
    );
    _focus.requestFocus();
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
    if (k == LogicalKeyboardKey.arrowDown && e is KeyDownEvent) {
      _pickSubtitle();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowUp && e is KeyDownEvent) {
      // Up: skip intro early in an episode, otherwise just show the controls.
      final pos = _player.state.position;
      if (widget.episodeLabel != null && pos < const Duration(minutes: 6)) {
        _seekBy(85);
      } else {
        _bumpOverlay();
      }
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.mediaTrackNext || k == LogicalKeyboardKey.channelUp) {
      if (e is KeyDownEvent) _playNext();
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
    TvPointer.instance.resume();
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
                  final isEpisode = widget.episodeLabel != null;
                  final showSkip = isEpisode && pos > const Duration(seconds: 5) &&
                      pos < const Duration(minutes: 6);
                  final showNext = _next != null &&
                      dur > Duration.zero && dur - pos < const Duration(minutes: 3);
                  if (!showSkip && !showNext) return const SizedBox.shrink();
                  return Align(
                    alignment: Alignment.centerRight,
                    child: Wrap(spacing: 12, children: [
                      if (showSkip)
                        FilledButton.icon(
                          style: FilledButton.styleFrom(backgroundColor: Colors.white24),
                          onPressed: () => _seekBy(85),
                          icon: const Icon(Icons.fast_forward),
                          label: const Text('تخطي المقدمة'),
                        ),
                      if (showNext)
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                              backgroundColor: kAccent, foregroundColor: Colors.black),
                          onPressed: _playNext,
                          icon: const Icon(Icons.skip_next),
                          label: const Text('الحلقة التالية'),
                        ),
                    ]),
                  );
                },
              ),
              const SizedBox(height: 8),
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
                      const SizedBox(width: 12),
                      TextButton.icon(
                        onPressed: _pickSubtitle,
                        icon: const Icon(Icons.closed_caption, color: kAccent),
                        label: Text(_subLabel, style: const TextStyle(color: Colors.white)),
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
