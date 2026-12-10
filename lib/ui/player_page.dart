import 'dart:async';
import 'dart:math' as math;
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show FontFeature;

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../api/models.dart';
import '../api/subtitles.dart';
import '../api/subdl.dart';
import '../api/sub_align.dart';
import '../data/progress_store.dart';
import '../data/settings_store.dart';
import 'playback.dart';
import '../data/smart_store.dart';
import '../data/sync_service.dart';
import '../data/crash_log.dart';
import '../api/aniskip.dart';
import '../api/tmdb.dart';
import 'tv_pointer.dart';
import 'widgets.dart';
import 'engine.dart';
import 'screensaver.dart';

/// TV-first player.
/// Hidden controls: OK = play/pause, ←/→ = scrub (accelerates while held),
/// ↓ = open the controls row, ↑ = skip intro (early in an episode).
/// Controls row: ←/→ move between buttons, OK presses, ↑ back to the bar.
/// Back hides the controls, then leaves the player.
class PlayerPage extends StatefulWidget {
  final MetaItem meta;
  final String type;
  final String videoId;
  final String? episodeLabel;
  final StreamItem stream;
  final String url;

  /// Other links for the same title, tried automatically if this one won't start.
  final List<StreamItem> alternates;

  const PlayerPage({
    this.alternates = const [],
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

enum _Zone { hidden, bar, buttons }

class _Btn {
  final String id;
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  _Btn(this.id, this.icon, this.label, this.onTap);
}

class _PlayerPageState extends State<PlayerPage> {
  // ExoPlayer on Android (falls back to mpv by itself), mpv on iPhone.
  final Engine _player = Engine();

  final _focus = FocusNode();
  final _subscriptions = <StreamSubscription>[];
  Timer? _saveTimer, _hideTimer, _commitTimer, _previewTimer;

  _Zone _zone = _Zone.hidden; // the picture starts clean; any key brings the controls
  int _btnIndex = 1;
  int _repeat = 0;
  Duration? _scrubTarget;

  bool _resumed = false;
  Duration _resumeAt = Duration.zero;
  late final Episode? _next = Playback.next(widget.meta, widget.videoId);
  bool _goingNext = false;
  Future<(StreamItem, String)?>? _nextReady; // next episode's link, prepared early
  int? _countdown; // seconds left before the next episode starts
  bool _countdownCancelled = false;
  bool _autoNextPref = true;

  // Link health: how often playback stopped to buffer.
  int _stalls = 0;
  DateTime? _bufferingSince;
  bool _startedPlaying = false;
  final _watch = Stopwatch();

  // Subtitle look (from settings).
  double _subSize = 44;
  int _subColor = 0xFFFFFFFF;
  bool _subBg = false;

  Map<String, dynamic> get _seriesPrefs => SmartStore.instance.series(widget.meta.id);

  List<SubtitleItem> _extSubs = const [];
  List<SubdlItem> _subdl = const [];
  double _subDelay = 0;
  String _subLabel = 'بدون';
  String _audioLabel = '—';

  bool _firstFrame = false; // until then the title's art covers the black screen
  double _tapX = 0;
  int? _flash; // -1 / 1: the "10 seconds" hint after a double tap
  Timer? _flashTimer;

  // Thumbnail preview while scrubbing (a second, silent player).
  Player? _preview;
  VideoController? _previewVideo;
  Uint8List? _thumb;
  Duration? _thumbAt;

  @override
  void initState() {
    super.initState();
    Screensaver.hold();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    TvPointer.instance.suspend();
    // Phone: the player is always wide, like every video app.
    if (Platform.isIOS) {
      SystemChrome.setPreferredOrientations(
          const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    }
    _start();
  }

  Future<void> _mpv(Player p, Map<String, String> props) async {
    final native = p.platform;
    if (native is NativePlayer) {
      for (final e in props.entries) {
        try {
          await native.setProperty(e.key, e.value);
        } catch (_) {}
      }
    }
  }

  Future<void> _start() async {
    _player.preferExo = await SettingsStore.instance.engine() != 'mpv';
    await _player.setProps({
      'cache': 'yes',
      'cache-secs': '120',
      'demuxer-max-bytes': '256MiB',
      'demuxer-max-back-bytes': '64MiB',
      'demuxer-readahead-secs': '60',
      'cache-pause-initial': 'no',
      'cache-pause-wait': '2',
      'network-timeout': '30',
      'hr-seek': 'no', // keyframe seeks: much faster on streamed files
      'vd-lavc-threads': '0',
      'video-sync': 'audio', // keep picture locked to the sound
      'audio-delay': (await SettingsStore.instance.audioDelay()).toStringAsFixed(3),
    });
    final saved = await ProgressStore.instance.get(widget.videoId);
    if (saved != null && !saved.finished && saved.positionMs > 30000) {
      _resumeAt = Duration(milliseconds: saved.positionMs - 5000);
    }
    _subscriptions.add(_player.stream.duration.listen((d) {
      if (!_resumed && d > Duration.zero) {
        _resumed = true;
        if (_isAnime && _isEpisode) {
          AniSkip.instance.times(widget.meta.id, widget.videoId, d).then((t) {
            if (mounted && t.isNotEmpty) setState(() => _aniSkip = t);
          });
        }
      }
    }));
    _subscriptions.add(_player.stream.completed.listen((done) async {
      if (!done || _next == null || _goingNext) return;
      if (await SettingsStore.instance.autoNext()) _playNext();
    }));
    var audioChosen = false;
    _subscriptions.add(_player.stream.tracks.listen((t) {
      if (!audioChosen && t.audio.where(_realAudio).isNotEmpty) {
        audioChosen = true;
        _chooseAudio();
      }
    }));
    _subscriptions.add(_player.stream.track.listen((t) {
      if (mounted) setState(() => _audioLabel = _audioName(t.audio));
    }));
    _autoNextPref = await SettingsStore.instance.autoNext();
    final ss = await SettingsStore.instance.subSize();
    final sc = await SettingsStore.instance.subColor();
    final sb = await SettingsStore.instance.subBackground();
    if (mounted) {
      setState(() {
        _subSize = ss;
        _subColor = sc;
        _subBg = sb;
      });
    }
    _subscriptions.add(_player.stream.buffering.listen((b) {
      if (!b && !_firstFrame && mounted && _player.state.duration > Duration.zero) {
        setState(() => _firstFrame = true);
      }
      if (!_startedPlaying) return;
      if (b) {
        _bufferingSince = DateTime.now();
      } else if (_bufferingSince != null) {
        if (DateTime.now().difference(_bufferingSince!) > const Duration(milliseconds: 1200)) {
          _stalls++;
        }
        _bufferingSince = null;
      }
    }));
    _subscriptions.add(_player.stream.playing.listen((p) {
      if (p) {
        _startedPlaying = true;
        _watch.start();
      } else {
        _watch.stop();
        if (_startedPlaying) {
          _save().then((_) => SyncService.instance.pushSoon(after: const Duration(seconds: 3)));
        }
      }
    }));
    _subscriptions.add(_player.stream.position.listen(_onPosition));
    await _player.open(widget.url, widget.stream.headers, start: _resumeAt);
    _watchStart();
    _saveTimer = Timer.periodic(const Duration(seconds: 10), (_) => _save());
    _loadSubtitles();
  }

  // A link that doesn't start within a few seconds: move to the next one
  // by itself (the way the big apps do) instead of spinning forever.
  Timer? _startTimer;
  void _watchStart() {
    if (widget.alternates.isEmpty) return;
    _startTimer = Timer(const Duration(seconds: 20), () async {
      if (!mounted || _player.state.position > const Duration(seconds: 1)) return;
      final msg = ScaffoldMessenger.of(context);
      final nav = Navigator.of(context);
      msg.showSnackBar(const SnackBar(content: Text('الرابط ما اشتغل، أجرّب رابط ثاني…')));
      final n = await Playback.nextOf(widget.alternates);
      if (!mounted || n == null || _player.state.position > const Duration(seconds: 1)) return;
      nav.pushReplacement(MaterialPageRoute(
        builder: (_) => PlayerPage(
          meta: widget.meta,
          type: widget.type,
          videoId: widget.videoId,
          episodeLabel: widget.episodeLabel,
          stream: n.$1,
          url: n.$2,
          alternates: n.$3,
        ),
      ));
    });
  }

  // ---------- audio ----------

  bool _realAudio(ETrack t) => t.id != 'auto' && t.id != 'no';

  static const _langNames = {
    'ara': 'العربية', 'ar': 'العربية', 'eng': 'English', 'en': 'English',
    'jpn': '日本語', 'ja': '日本語', 'kor': '한국어', 'ko': '한국어',
    'hin': 'Hindi', 'hi': 'Hindi', 'spa': 'Español', 'es': 'Español',
    'fre': 'Français', 'fra': 'Français', 'fr': 'Français', 'ita': 'Italiano',
    'ger': 'Deutsch', 'deu': 'Deutsch', 'rus': 'Русский', 'tur': 'Türkçe',
  };

  String _audioName(ETrack t) {
    final l = (t.language ?? '').toLowerCase();
    final name = _langNames[l] ?? (l.isEmpty ? null : l.toUpperCase());
    final title = t.title;
    if (name != null && title != null && title.isNotEmpty) return '$name · $title';
    return name ?? title ?? 'صوت ${t.id}';
  }

  Future<void> _chooseAudio() async {
    final tracks = _player.state.tracks.audio.where(_realAudio).toList();
    // Remembered for this series: the language you picked last time.
    final remembered = _seriesPrefs['audio'] as String?;
    if (remembered != null) {
      final m = tracks.where((t) => (t.language ?? '').toLowerCase() == remembered).toList();
      if (m.isNotEmpty) {
        await _player.setAudioTrack(m.first);
        return;
      }
    }
    var pref = await SettingsStore.instance.audioLang(); // e.g. "eng" or "orig"
    if (pref == 'orig') {
      // The title's own language: Turkish for a Turkish series, Korean for a K-drama…
      final o = await Tmdb.instance.originalLanguage(
          widget.meta.id, widget.type == 'movie' ? 'movie' : 'series');
      pref = const {
            'tr': 'tur', 'ar': 'ara', 'en': 'eng', 'ko': 'kor', 'ja': 'jpn', 'hi': 'hin',
            'es': 'spa', 'fr': 'fre', 'de': 'ger', 'it': 'ita', 'ru': 'rus', 'zh': 'chi', 'pt': 'por',
          }[o] ??
          'eng';
    }
    if (tracks.length < 2 || pref == 'file') return;
    bool isDub(ETrack t) => '${t.title ?? ''}'.toLowerCase().contains('dub');
    final codes = {
      'eng': ['eng', 'en', 'english'],
      'ara': ['ara', 'ar', 'arabic'],
      'jpn': ['jpn', 'ja', 'japanese'],
      'kor': ['kor', 'ko', 'korean'],
      'tur': ['tur', 'tr', 'turkish'],
      'hin': ['hin', 'hi', 'hindi'],
      'spa': ['spa', 'es', 'spanish'],
      'fre': ['fre', 'fra', 'fr', 'french'],
      'ger': ['ger', 'deu', 'de', 'german'],
      'ita': ['ita', 'it', 'italian'],
      'rus': ['rus', 'ru', 'russian'],
      'chi': ['chi', 'zho', 'zh', 'chinese'],
      'por': ['por', 'pt', 'portuguese'],
    }[pref] ?? [pref];
    bool langMatch(ETrack t) =>
        codes.contains((t.language ?? '').toLowerCase()) ||
        codes.any((c) => c.length > 3 && '${t.title ?? ''}'.toLowerCase().contains(c));
    final match = tracks.where(langMatch).toList()
      ..sort((a, b) => (isDub(a) ? 1 : 0).compareTo(isDub(b) ? 1 : 0));
    if (match.isNotEmpty) await _player.setAudioTrack(match.first);
  }

  Future<void> _pickAudio() async {
    final tracks = _player.state.tracks.audio.where(_realAudio).toList();
    await _sheet('الصوت والدبلجة', [
      if (tracks.isEmpty) (Icons.info_outline, 'ما فيه إلا صوت واحد في هذا الملف', () {}),
      for (final t in tracks)
        (
          Icons.graphic_eq,
          _audioName(t),
          () {
            _player.setAudioTrack(t);
            final l = (t.language ?? '').toLowerCase();
            if (l.isNotEmpty) SmartStore.instance.setSeries(widget.meta.id, 'audio', l);
          },
        ),
    ]);
  }

  // ---------- subtitles ----------

  (int?, int?) get _se {
    final p = widget.videoId.split(':');
    return p.length >= 3 ? (int.tryParse(p[1]), int.tryParse(p[2])) : (null, null);
  }

  // Timing reference from Subtitle Sync (already matched to this exact file).
  Future<List<double>?>? _refStarts;
  Future<List<double>?> _reference() => _refStarts ??= () async {
        final refs = [
          ..._extSubs.where((x) => x.label.startsWith('Subtitle Sync') && x.lang == 'eng'),
          ..._extSubs.where((x) => x.label.startsWith('Subtitle Sync') && x.lang != 'eng'),
        ];
        for (final r in refs.take(3)) {
          final t = await SubAlign.fetch(r.url);
          if (t == null) continue;
          final st = SubAlign.starts(t);
          if (st.length >= 20) return st;
        }
        return null;
      }();

  /// Loads a SubDL subtitle and lines it up with the playing file
  /// (delay + frame-rate) using Subtitle Sync as the reference.
  /// Returns true when it could be auto-synced.
  Future<bool> _useSubdl(SubdlItem s, {bool quiet = false}) async {
    if (_seriesPrefs['subOff'] == true) SmartStore.instance.setSeries(widget.meta.id, 'subOff', null);
    final (season, episode) = _se;
    final text = await Subdl.fetchText(s, season: season, episode: episode);
    if (text == null) {
      if (mounted && !quiet) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('ما قدرت أحمّل هذي الترجمة')));
      }
      return false;
    }
    var synced = false;
    String body = text;
    final ref = await _reference();
    if (ref != null) {
      try {
        // Off the UI thread so playback stays smooth.
        final fit = await compute(alignSubtitles, [SubAlign.starts(body), ref]);
        if (fit != null) {
          body = SubAlign.apply(body, fit.$1, fit.$2);
          synced = true;
        }
      } catch (_) {
        // If syncing fails, still show the subtitle as it is.
      }
    }
    await _player.subtitleText(body);
    if (mounted) {
      setState(() => _subLabel =
          '${s.label.replaceFirst('SubDL · ', '')}${synced ? ' · مضبوطة تلقائيًا' : ''}');
    }
    return synced;
  }

  Future<void> _setSubDelay(double v, {bool remember = true}) async {
    _subDelay = v;
    if (remember) SmartStore.instance.setSeries(widget.meta.id, 'subDelay', v == 0 ? null : v);
    await _player.setProps({'sub-delay': v.toStringAsFixed(2)});
    if (mounted) setState(() {});
  }

  // Sound ahead/behind the picture: fix once, remembered for this device
  // (TVs and sound bars each add their own delay).
  double _audioDelay = 0;
  Future<void> _setAudioDelay(double v) async {
    _audioDelay = double.parse(v.toStringAsFixed(3));
    await _player.setProps({'audio-delay': _audioDelay.toStringAsFixed(3)});
    await SettingsStore.instance.setAudioDelay(_audioDelay);
    if (mounted) setState(() {});
  }

  Future<void> _pickAudioDelay() async {
    _audioDelay = await SettingsStore.instance.audioDelay();
    String fmt(double v) => '${v > 0 ? '+' : ''}${(v * 1000).round()} ms';
    await _sheet('مزامنة الصوت مع الصورة (الحالي: ${fmt(_audioDelay)})', [
      (Icons.bluetooth_audio_rounded, 'سماعة بلوتوث: قدّم الصوت 150 ms', () => _setAudioDelay(-0.15)),
      (Icons.bluetooth_audio_rounded, 'سماعة بلوتوث: قدّم الصوت 250 ms', () => _setAudioDelay(-0.25)),
      (Icons.bluetooth_audio_rounded, 'سماعة بلوتوث: قدّم الصوت 350 ms', () => _setAudioDelay(-0.35)),
      (Icons.fast_rewind, 'الصوت متأخر: قدّمه 50 ms', () => _setAudioDelay(_audioDelay - 0.05)),
      (Icons.fast_forward, 'الصوت سابق: أخّره 50 ms', () => _setAudioDelay(_audioDelay + 0.05)),
      (Icons.fast_rewind, 'قدّمه 200 ms', () => _setAudioDelay(_audioDelay - 0.2)),
      (Icons.fast_forward, 'أخّره 200 ms', () => _setAudioDelay(_audioDelay + 0.2)),
      (Icons.restart_alt, 'رجّعه مثل ما كان', () => _setAudioDelay(0)),
    ]);
  }

  Future<void> _pickSubDelay() async {
    String fmt(double v) => '${v > 0 ? '+' : ''}${v.toStringAsFixed(1)} ث';
    await _sheet('مزامنة الترجمة (الحالي: ${fmt(_subDelay)})', [
      (Icons.fast_rewind, 'الترجمة متأخرة: قدّمها 0.5 ث', () => _setSubDelay(_subDelay - 0.5)),
      (Icons.fast_forward, 'الترجمة سابقة: أخّرها 0.5 ث', () => _setSubDelay(_subDelay + 0.5)),
      (Icons.fast_rewind, 'قدّمها 2 ث', () => _setSubDelay(_subDelay - 2)),
      (Icons.fast_forward, 'أخّرها 2 ث', () => _setSubDelay(_subDelay + 2)),
      (Icons.restart_alt, 'رجّعها مثل ما كانت', () => _setSubDelay(0)),
    ]);
  }

  Future<void> _loadSubtitles() async {
    if (widget.videoId == 'test') return;
    final filename = widget.stream.title.split('\n').first.trim();
    final results = await Future.wait([
      Subtitles.find(widget.type, widget.videoId),
      Subdl.find(widget.type, widget.videoId, filename: filename),
      SubtitleSync.find(widget.type, widget.videoId, filename, widget.stream.sizeBytes),
    ]);
    final list = results[0] as List<SubtitleItem>;
    final subdl = results[1] as List<SubdlItem>;
    final synced = results[2] as List<SubtitleItem>;
    if (!mounted) return;
    setState(() {
      _extSubs = [...synced, ...list];
      _subdl = subdl;
    });
    final delay = (_seriesPrefs['subDelay'] as num?)?.toDouble();
    if (delay != null) await _setSubDelay(delay, remember: false);
    if (_seriesPrefs['subOff'] == true) {
      if (mounted) setState(() => _subLabel = 'بدون');
      return; // you turned subtitles off for this series
    }
    // 1) SubDL Arabic first, auto-synced to this file with Subtitle Sync.
    //    Tries the best-matching releases until one lines up.
    final sdAr = subdl.where((s) => s.lang == 'ara').toList();
    for (final s in sdAr.take(4)) {
      try {
        if (await _useSubdl(s, quiet: true)) return;
      } catch (e, st) {
        CrashLog.add('subdl: $e\n$st');
      }
    }
    if (sdAr.isNotEmpty) {
      try {
        await _useSubdl(sdAr.first, quiet: true); // not synced, still the best match
        if (_subLabel != 'بدون') return;
      } catch (e, st) {
        CrashLog.add('subdl: $e\n$st');
      }
    }
    // 2) No SubDL Arabic: Subtitle Sync Arabic, then the file's own, then OpenSubtitles.
    final syncedAr = synced.where((s) => s.lang == 'ara').firstOrNull;
    if (syncedAr != null) {
      await _useExternal(syncedAr);
      return;
    }
    await Future.delayed(const Duration(seconds: 2));
    final embeddedAr = _player.state.tracks.subtitle
        .where((t) => (t.language ?? '').toLowerCase().startsWith('ar'))
        .firstOrNull;
    if (embeddedAr != null) {
      await _player.setEmbeddedSubtitle(embeddedAr);
      if (mounted) setState(() => _subLabel = 'العربية (من الملف)');
      return;
    }
    final ar = list.where((s) => s.lang == 'ara').firstOrNull;
    if (ar != null) {
      await _useExternal(ar);
      return;
    }
    // 3) No Arabic anywhere: English (same order), and say so.
    var english = false;
    final sdEn = subdl.where((s) => s.lang == 'eng').toList();
    for (final s in sdEn.take(3)) {
      if (await _useSubdl(s, quiet: true)) {
        english = true;
        break;
      }
    }
    if (!english && sdEn.isNotEmpty) english = (await _useSubdl(sdEn.first, quiet: true)) || true;
    if (!english) {
      final syncedEn = synced.where((s) => s.lang == 'eng').firstOrNull;
      final embeddedEn = _player.state.tracks.subtitle
          .where((t) => (t.language ?? '').toLowerCase().startsWith('en'))
          .firstOrNull;
      final osEn = list.where((s) => s.lang == 'eng').firstOrNull;
      if (syncedEn != null) {
        await _useExternal(syncedEn);
        english = true;
      } else if (embeddedEn != null) {
        await _player.setEmbeddedSubtitle(embeddedEn);
        if (mounted) setState(() => _subLabel = 'English (من الملف)');
        english = true;
      } else if (osEn != null) {
        await _useExternal(osEn);
        english = true;
      }
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(english
            ? 'ما فيه ترجمة عربية لهذي الحلقة، شغّلت الإنجليزية'
            : 'ما لقيت ترجمة لهذي الحلقة'),
      ));
    }
  }

  Future<void> _useExternal(SubtitleItem s) async {
    if (_seriesPrefs['subOff'] == true) SmartStore.instance.setSeries(widget.meta.id, 'subOff', null);
    await _player.subtitleUrl(s.url);
    if (mounted) setState(() => _subLabel = s.label);
  }

  Future<void> _pickSubtitle() async {
    final embedded =
        _player.state.tracks.subtitle.where((t) => t.id != 'auto' && t.id != 'no').toList();
    await _sheet('الترجمة', [
      (
        Icons.subtitles_off,
        'بدون ترجمة',
        () {
          _player.subtitleOff();
          setState(() => _subLabel = 'بدون');
          SmartStore.instance.setSeries(widget.meta.id, 'subOff', true);
        }
      ),
      for (final t in embedded)
        (
          Icons.subtitles,
          '${t.title ?? t.language ?? t.id} (من الملف)',
          () {
            _player.setEmbeddedSubtitle(t);
            setState(() => _subLabel = '${t.title ?? t.language ?? t.id}');
          }
        ),
      for (final s in _subdl) (Icons.closed_caption, s.label, () => _useSubdl(s)),
      for (final s in _extSubs)
        (
          s.label.startsWith('Subtitle Sync') ? Icons.verified : Icons.closed_caption,
          s.label.startsWith('Subtitle Sync') ? s.label : 'OpenSubtitles · ${s.label}',
          () => _useExternal(s)
        ),
      (Icons.sync, 'مزامنة الترجمة (تقديم/تأخير)', _pickSubDelay),
    ]);
  }

  Future<void> _sheet(String title, List<(IconData, String, VoidCallback)> items) async {
    _hideTimer?.cancel();
    // A glass side panel (right side) with rounded option cards.
    final picked = await showGeneralDialog<int>(
      context: context,
      barrierDismissible: true,
      barrierLabel: title,
      barrierColor: Colors.black45,
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (ctx, _, __) => Align(
        alignment: Alignment.centerRight,
        child: Container(
          width: math.min(400, MediaQuery.of(ctx).size.width * 0.86),
          height: double.infinity,
          padding: EdgeInsets.fromLTRB(
              20,
              30 + MediaQuery.viewPaddingOf(ctx).top,
              20 + MediaQuery.viewPaddingOf(ctx).right,
              20 + MediaQuery.viewPaddingOf(ctx).bottom),
          color: const Color(0xF20C0E13),
          child: Material(
            type: MaterialType.transparency,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Text(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
              ),
              const SizedBox(height: 14),
              Expanded(
                child: ListView.builder(
                  itemCount: items.length,
                  itemBuilder: (_, i) => Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: TvFocusable(
                      autofocus: i == 0,
                      focusScale: 1,
                      ring: false,
                      radius: const BorderRadius.all(Radius.circular(10)),
                      onTap: () => Navigator.pop(ctx, i),
                      child: _SheetRow(items[i].$1, items[i].$2),
                    ),
                  ),
                ),
              ),
            ]),
          ),
        ),
      ),
      transitionBuilder: (ctx, a, _, child) => SlideTransition(
        position: Tween(begin: const Offset(0.25, 0), end: Offset.zero)
            .animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
        child: FadeTransition(opacity: a, child: child),
      ),
    );
    if (picked != null) items[picked].$3();
    await Future.delayed(const Duration(milliseconds: 50));
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
    _focus.requestFocus();
    _show(_Zone.buttons);
  }

  // ---------- next episode / progress ----------

  Future<void> _playNext() async {
    if (_next == null || _goingNext || !mounted) return;
    _goingNext = true;
    await _save();
    await _player.pause();
    if (!mounted) return;
    setState(() => _countdown = null);
    final ready = _nextReady == null
        ? null
        : await _nextReady!.timeout(const Duration(seconds: 20), onTimeout: () => null);
    if (!mounted) return;
    await Playback.start(context, widget.meta, widget.type, _next,
        replace: true, prepared: ready);
  }

  // Netflix-style: get the next episode ready near the end, then count down.
  void _onPosition(Duration pos) {
    if (!_firstFrame && mounted && pos > _resumeAt + const Duration(milliseconds: 600)) {
      setState(() => _firstFrame = true);
    }
    if (_next == null || _goingNext || !mounted) return;
    final dur = _player.state.duration;
    if (dur < const Duration(minutes: 5)) return;
    final left = dur - pos;
    if (left < const Duration(minutes: 2) && _nextReady == null) {
      _nextReady = Playback.prepare(_next!.id);
    }
    if (!_autoNextPref || _countdownCancelled) return;
    if (left <= const Duration(seconds: 30) && left > Duration.zero) {
      final secs = (left.inMilliseconds / 1000).ceil();
      if (secs != _countdown) setState(() => _countdown = secs);
      if (secs <= 1) _playNext();
    } else if (_countdown != null) {
      setState(() => _countdown = null); // seeked back
    }
  }

  Future<void> _save() async {
    if (widget.videoId == 'test') return; // the settings test clip
    final pos = _player.state.position;
    final dur = _player.state.duration;
    if (dur <= Duration.zero || pos <= Duration.zero) return;
    await ProgressStore.instance.put(Progress(
      videoId: widget.videoId,
      metaId: widget.meta.id,
      type: widget.type,
      name: widget.meta.name,
      poster: widget.meta.poster,
      background: widget.meta.background,
      episodeLabel: widget.episodeLabel,
      positionMs: pos.inMilliseconds,
      durationMs: dur.inMilliseconds,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    ));
  }

  // ---------- overlay / zones ----------

  void _show(_Zone z) {
    if (!mounted) return;
    setState(() => _zone = z);
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 5), () {
      if (mounted && _player.state.playing && _scrubTarget == null) {
        setState(() => _zone = _Zone.hidden);
      }
    });
  }

  bool get _isEpisode => widget.episodeLabel != null;
  // Exact opening/ending times for anime (AniSkip), when known.
  Map<String, (double, double)> _aniSkip = const {};

  bool _in(String k) {
    final t = _aniSkip[k];
    if (t == null) return false;
    final p = _player.state.position.inMilliseconds / 1000;
    return p >= t.$1 - 1 && p < t.$2 - 1;
  }

  bool get _skipAvailable {
    if (_aniSkip.containsKey('op')) return _in('op');
    final p = _player.state.position;
    return _isEpisode && p > const Duration(seconds: 5) && p < const Duration(minutes: 6);
  }

  void _skipIntro() {
    final op = _aniSkip['op'];
    if (op != null) {
      _player.seek(Duration(milliseconds: (op.$2 * 1000).round()));
    } else {
      _seekBy(85);
    }
  }

  bool get _isAnime =>
      widget.meta.id.startsWith('kitsu:') ||
      widget.type == 'anime' ||
      widget.meta.genres.any((g) => g == 'Animation' || g == 'Anime');

  List<_Btn> get _buttons => [
        _Btn('rew', Icons.replay_10_rounded, 'رجوع 10 ثوانٍ', () => _seekBy(-10)),
        _Btn('play', _player.state.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
            _player.state.playing ? 'إيقاف مؤقت' : 'تشغيل', _player.playOrPause),
        _Btn('fwd', Icons.forward_10_rounded, 'تقديم 10 ثوانٍ', () => _seekBy(10)),
        _Btn('sub', Icons.subtitles_rounded, 'الترجمة: $_subLabel', _pickSubtitle),
        _Btn('aud', Icons.graphic_eq_rounded, 'الصوت: $_audioLabel', _pickAudio),
        // ExoPlayer keeps sound and picture together by itself.
        if (_player.name == 'mpv') _Btn('avsync', Icons.tune_rounded, 'مزامنة الصوت', _pickAudioDelay),
        if (_skipAvailable) _Btn('skip', Icons.fast_forward_rounded, 'تخطي المقدمة', _skipIntro),
        if (_next != null) _Btn('next', Icons.skip_next_rounded, 'الحلقة التالية', _playNext),
      ];

  void _seekBy(int seconds) {
    final d = _player.state.duration;
    var t = _player.state.position + Duration(seconds: seconds);
    if (t < Duration.zero) t = Duration.zero;
    if (d > Duration.zero && t > d - const Duration(seconds: 3)) t = d - const Duration(seconds: 3);
    _player.seek(t);
  }

  // ---------- scrubbing ----------

  void _scrub(int direction) {
    final d = _player.state.duration;
    if (d <= Duration.zero) return;
    final step = _repeat < 6
        ? 10
        : _repeat < 16
            ? 30
            : _repeat < 30
                ? 60
                : 180;
    var t = (_scrubTarget ?? _player.state.position) + Duration(seconds: step * direction);
    if (t < Duration.zero) t = Duration.zero;
    final maxT = d - const Duration(seconds: 3);
    if (t > maxT) t = maxT;
    setState(() => _scrubTarget = t);
    _show(_Zone.bar);
    _commitTimer?.cancel();
    _commitTimer = Timer(const Duration(milliseconds: 700), _commitScrub);
    _previewTimer?.cancel();
    _previewTimer = Timer(const Duration(milliseconds: 350), () => _loadThumb(t));
  }

  Future<void> _commitScrub() async {
    final t = _scrubTarget;
    if (t == null) return;
    await _player.seek(t);
    if (mounted) setState(() => _scrubTarget = null);
    _show(_Zone.bar);
  }

  Future<void> _loadThumb(Duration t) async {
    // Decoding 4K in software for a tiny picture is too heavy for TV boxes:
    // those show the time only.
    if (Platform.isAndroid && widget.stream.rank >= 4) return;
    try {
      if (_preview == null) {
        final p = Player();
        _preview = p;
        _previewVideo = VideoController(
          p,
          configuration: const VideoControllerConfiguration(
              width: 320, height: 180, enableHardwareAcceleration: false),
        );
        await p.setVolume(0);
        await _mpv(p, {
          'aid': 'no',
          'sid': 'no',
          'hr-seek': 'no',
          'cache': 'yes',
          'hwdec': 'no', // hardware frames can't be captured
          'vd-lavc-skiploopfilter': 'all',
          'vd-lavc-fast': 'yes',
        });
        await p.open(Media(widget.url, httpHeaders: widget.stream.headers), play: false);
        await p.stream.duration.firstWhere((d) => d > Duration.zero).timeout(
              const Duration(seconds: 20),
            );
      }
      final p = _preview!;
      await p.seek(t);
      await Future.delayed(const Duration(milliseconds: 700));
      if (_scrubTarget == null && _thumbAt != null) return;
      final img = await p.screenshot(format: 'image/jpeg');
      if (img != null && mounted) {
        setState(() {
          _thumb = img;
          _thumbAt = t;
        });
      }
    } catch (_) {
      // Preview is a nice-to-have; ignore failures.
    }
  }

  // ---------- keys ----------

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    final k = e.logicalKey;
    final down = e is KeyDownEvent;
    final repeat = e is KeyRepeatEvent;

    if (e is KeyUpEvent) {
      if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight) _repeat = 0;
      return KeyEventResult.ignored;
    }

    final back = k == LogicalKeyboardKey.goBack ||
        k == LogicalKeyboardKey.escape ||
        k == LogicalKeyboardKey.browserBack;
    if (_countdown != null && _zone == _Zone.hidden) {
      if (back) {
        setState(() {
          _countdown = null;
          _countdownCancelled = true;
        });
        return KeyEventResult.handled;
      }
      if (OkGuard.isOk(k)) {
        if (down) _playNext();
        return KeyEventResult.handled;
      }
    }
    if (back) {
      if (_zone != _Zone.hidden) {
        setState(() {
          _zone = _Zone.hidden;
          _scrubTarget = null;
        });
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored; // leave the player
    }

    final ok = k == LogicalKeyboardKey.select ||
        k == LogicalKeyboardKey.enter ||
        k == LogicalKeyboardKey.numpadEnter ||
        k == LogicalKeyboardKey.gameButtonA;

    if (k == LogicalKeyboardKey.mediaPlayPause || k == LogicalKeyboardKey.space) {
      if (down) _player.playOrPause();
      _show(_zone == _Zone.hidden ? _Zone.bar : _zone);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.mediaTrackNext || k == LogicalKeyboardKey.channelUp) {
      if (down) _playNext();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.mediaFastForward) {
      _scrub(1);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.mediaRewind) {
      _scrub(-1);
      return KeyEventResult.handled;
    }

    final left = k == LogicalKeyboardKey.arrowLeft;
    final right = k == LogicalKeyboardKey.arrowRight;
    final up = k == LogicalKeyboardKey.arrowUp;
    final dn = k == LogicalKeyboardKey.arrowDown;

    switch (_zone) {
      case _Zone.hidden:
      case _Zone.bar:
        if (left || right) {
          _repeat = repeat ? _repeat + 1 : 0;
          _scrub(right ? 1 : -1);
          return KeyEventResult.handled;
        }
        if (ok && down) {
          if (_scrubTarget != null) {
            _commitTimer?.cancel();
            _commitScrub();
          } else {
            _player.playOrPause();
            _show(_Zone.bar);
          }
          return KeyEventResult.handled;
        }
        if (dn && down) {
          _btnIndex = 1; // play/pause
          _show(_Zone.buttons);
          return KeyEventResult.handled;
        }
        if (up && down) {
          if (_zone == _Zone.hidden && _in('ed') && _next != null) {
            _playNext();
          } else if (_zone == _Zone.hidden && _skipAvailable) {
            _skipIntro();
            _show(_Zone.bar);
          } else {
            _show(_Zone.bar);
          }
          return KeyEventResult.handled;
        }
        return KeyEventResult.handled;
      case _Zone.buttons:
        final n = _buttons.length;
        if (left && (down || repeat)) {
          // Row is laid out left-to-right.
          setState(() => _btnIndex = (_btnIndex - 1).clamp(0, n - 1));
          _show(_Zone.buttons);
          return KeyEventResult.handled;
        }
        if (right && (down || repeat)) {
          setState(() => _btnIndex = (_btnIndex + 1).clamp(0, n - 1));
          _show(_Zone.buttons);
          return KeyEventResult.handled;
        }
        if (up && down) {
          _show(_Zone.bar);
          return KeyEventResult.handled;
        }
        if (ok && down) {
          _buttons[_btnIndex.clamp(0, n - 1)].onTap();
          _show(_Zone.buttons);
          return KeyEventResult.handled;
        }
        return KeyEventResult.handled;
    }
    // ignore: dead_code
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
    Screensaver.release();
    _save();
    Future.delayed(const Duration(milliseconds: 800), SyncService.instance.pushNow);
    SmartStore.instance.report(widget.stream.title,
        stalls: _stalls, minutes: _watch.elapsed.inSeconds / 60);
    for (final t in [_saveTimer, _hideTimer, _commitTimer, _previewTimer]) {
      t?.cancel();
    }
    for (final s in _subscriptions) {
      s.cancel();
    }
    _startTimer?.cancel();
    _flashTimer?.cancel();
    _player.dispose();
    _preview?.dispose();
    _focus.dispose();
    TvPointer.instance.resume();
    if (Platform.isIOS) SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    SystemChrome.setEnabledSystemUIMode(Platform.isAndroid ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
    super.dispose();
  }

  // ---------- UI ----------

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
          onTap: () => _show(_zone == _Zone.hidden ? _Zone.bar : _Zone.hidden),
          onDoubleTapDown: (d) => _tapX = d.localPosition.dx,
          // Phone: double-tap a side to jump 10 seconds, the middle to pause.
          onDoubleTap: () {
            final w = context.size?.width ?? 0;
            final side = !_touch || w <= 0
                ? 0
                : _tapX < w * 0.36
                    ? -1
                    : _tapX > w * 0.64
                        ? 1
                        : 0;
            if (side == 0) {
              _player.playOrPause();
              _show(_Zone.bar);
              return;
            }
            _seekBy(10 * side);
            setState(() => _flash = side);
            _flashTimer?.cancel();
            _flashTimer = Timer(const Duration(milliseconds: 450), () {
              if (mounted) setState(() => _flash = null);
            });
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              _player.view(
                style: TextStyle(
                  fontSize: _subSize,
                  height: 1.4,
                  fontWeight: FontWeight.w600,
                  color: Color(_subColor),
                  backgroundColor: _subBg ? const Color(0xAA000000) : Colors.transparent,
                  shadows: _subBg
                      ? null
                      : const [
                          Shadow(color: Colors.black, blurRadius: 6),
                          Shadow(color: Colors.black, offset: Offset(1.5, 1.5), blurRadius: 2),
                        ],
                ),
                // Lift the words clear of the controls while they show.
                padding: EdgeInsets.fromLTRB(24, 0, 24, _zone == _Zone.hidden ? 48 : (_touch ? 100 : 132)),
              ),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 350),
                child: _firstFrame
                    ? const SizedBox.shrink(key: ValueKey('video'))
                    : PlaySplash(key: const ValueKey('art'), meta: widget.meta, label: widget.episodeLabel),
              ),
              StreamBuilder<bool>(
                stream: _player.stream.buffering,
                builder: (_, s) => _firstFrame && (s.data ?? true)
                    ? const Center(
                        child: SizedBox(
                          width: 46,
                          height: 46,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 3),
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
              if (_flash != null)
                Align(
                  alignment: _flash! < 0 ? const Alignment(-0.7, 0) : const Alignment(0.7, 0),
                  child: IgnorePointer(
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(_flash! < 0 ? Icons.replay_10_rounded : Icons.forward_10_rounded,
                          size: 44, color: Colors.white, shadows: _shadow),
                    ]),
                  ),
                ),
              if (_aniSkip.isNotEmpty && _zone == _Zone.hidden)
                Positioned(
                  left: 40 + MediaQuery.viewPaddingOf(context).left,
                  bottom: 60 + MediaQuery.viewPaddingOf(context).bottom,
                  child: StreamBuilder<Duration>(
                    stream: _player.stream.position,
                    builder: (_, __) {
                      final ed = _in('ed') && _next != null && _countdown == null;
                      if (!_in('op') && !ed) return const SizedBox();
                      return GestureDetector(
                        onTap: ed ? _playNext : _skipIntro,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.94),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(ed ? 'الحلقة التالية' : 'تخطي المقدمة',
                              style: const TextStyle(
                                  color: Colors.black, fontWeight: FontWeight.w700, fontSize: 14.5)),
                        ),
                      );
                    },
                  ),
                ),
              if (_countdown != null && _next != null)
                Positioned(
                  left: 40 + MediaQuery.viewPaddingOf(context).left,
                  bottom: (_zone == _Zone.hidden ? 60 : 136) + MediaQuery.viewPaddingOf(context).bottom,
                  child: _NextCard(
                    seconds: _countdown!,
                    label: Playback.label(_next) ?? '',
                    image: _next!.thumbnail ?? widget.meta.background,
                    onPlay: _playNext,
                  ),
                ),
              if (_previewVideo != null)
                // Keeps the preview player rendering (needed for thumbnails); invisible.
                Positioned(
                  left: 0,
                  top: 0,
                  width: 2,
                  height: 2,
                  child: Opacity(
                    opacity: 0.01,
                    child: Video(controller: _previewVideo!, controls: NoVideoControls),
                  ),
                ),
              AnimatedOpacity(
                opacity: _zone == _Zone.hidden ? 0 : 1,
                duration: const Duration(milliseconds: 220),
                child: IgnorePointer(
                  ignoring: _zone == _Zone.hidden,
                  child: SafeArea(
                    child: Directionality(textDirection: TextDirection.ltr, child: _overlay()),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------- controls: compact, no boxes or outlines ----------

  bool get _touch => Platform.isIOS;

  static const _shadow = [Shadow(color: Color(0x99000000), blurRadius: 8)];

  Widget _overlay() {
    final pad =
        _touch ? const EdgeInsets.fromLTRB(18, 10, 18, 6) : const EdgeInsets.fromLTRB(56, 34, 56, 30);
    return Stack(fit: StackFit.expand, children: [
      const IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xB3000000), Color(0x00000000), Color(0x00000000), Color(0xD9000000)],
              stops: [0, 0.22, 0.6, 1],
            ),
          ),
        ),
      ),
      SafeArea(
        child: Padding(
          padding: pad,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _topRow(),
            Expanded(
              child: _touch
                  ? StreamBuilder<bool>(
                      stream: _player.stream.playing,
                      builder: (_, __) => Center(child: _centerCluster()),
                    )
                  : const SizedBox(),
            ),
            StreamBuilder<Duration>(stream: _player.stream.position, builder: (_, __) => _bar()),
            SizedBox(height: _touch ? 2 : 10),
            StreamBuilder<bool>(
              stream: _player.stream.playing,
              builder: (_, __) => _touch ? _touchRow() : _buttonsRow(),
            ),
          ]),
        ),
      ),
    ]);
  }

  Widget _plainIcon(IconData icon, double size, VoidCallback onTap) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Icon(icon, size: size, color: Colors.white, shadows: _shadow),
        ),
      );

  Widget _topRow() => Directionality(
        textDirection: TextDirection.rtl,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (_touch) ...[
            _plainIcon(Icons.arrow_forward_ios_rounded, 20, () => Navigator.of(context).maybePop()),
            const SizedBox(width: 6),
          ],
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(top: _touch ? 6 : 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  DirText(widget.meta.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: _touch ? 16 : 20, fontWeight: FontWeight.w700, shadows: _shadow)),
                  if (widget.episodeLabel != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: DirText(widget.episodeLabel!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: _touch ? 12.5 : 14.5, color: Colors.white70, shadows: _shadow)),
                    ),
                ],
              ),
            ),
          ),
        ]),
      );

  // Phone: the three main actions sit in the middle of the picture.
  Widget _centerCluster() {
    void tap(VoidCallback f) {
      f();
      _show(_Zone.bar);
    }

    return Row(mainAxisSize: MainAxisSize.min, children: [
      _plainIcon(Icons.replay_10_rounded, 38, () => tap(() => _seekBy(-10))),
      const SizedBox(width: 52),
      _plainIcon(_player.state.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, 62,
          () => tap(_player.playOrPause)),
      const SizedBox(width: 52),
      _plainIcon(Icons.forward_10_rounded, 38, () => tap(() => _seekBy(10))),
    ]);
  }

  // Finger on the bar: follow it, show the time (and picture), jump on release.
  void _dragTo(double dx, double width) {
    final d = _player.state.duration;
    if (d <= Duration.zero || width <= 0) return;
    final t = Duration(milliseconds: (d.inMilliseconds * (dx / width).clamp(0.0, 1.0)).round());
    setState(() => _scrubTarget = t);
    _hideTimer?.cancel();
    _commitTimer?.cancel();
    _previewTimer?.cancel();
    _previewTimer = Timer(const Duration(milliseconds: 250), () => _loadThumb(t));
  }

  Widget _bar() {
    final dur = _player.state.duration;
    final pos = _scrubTarget ?? _player.state.position;
    final buffered = _player.state.buffer;
    double frac(Duration x) =>
        dur.inMilliseconds <= 0 ? 0 : (x.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0);
    final scrubbing = _scrubTarget != null;
    final active = _zone == _Zone.bar || scrubbing;
    final h = active ? 5.0 : 3.0;
    final knob = scrubbing ? 16.0 : (active ? 12.0 : 0.0);
    final timeW = _touch ? 50.0 : 64.0;
    final timeStyle = TextStyle(
      fontSize: _touch ? 12 : 14,
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
      shadows: _shadow,
    );
    final left = dur - pos < Duration.zero ? Duration.zero : dur - pos;
    final bw = _thumb == null ? 70.0 : 176.0;

    return LayoutBuilder(builder: (context, c) {
      final w = math.max(1.0, c.maxWidth - (timeW + 10) * 2);
      final x = frac(pos) * w;
      Widget seg(double f, Color col) => FractionallySizedBox(
            widthFactor: f,
            child: Container(
              height: h,
              decoration: BoxDecoration(color: col, borderRadius: BorderRadius.circular(h)),
            ),
          );
      final track = SizedBox(
        height: _touch ? 30 : 18,
        child: Stack(alignment: Alignment.centerLeft, clipBehavior: Clip.none, children: [
          seg(1, Colors.white24),
          seg(frac(buffered), Colors.white38),
          seg(frac(pos), kAccent),
          if (knob > 0)
            Positioned(
              left: (x - knob / 2).clamp(0.0, math.max(0.0, w - knob)),
              child: Container(
                width: knob,
                height: knob,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: [BoxShadow(color: Color(0x66000000), blurRadius: 6)],
                ),
              ),
            ),
        ]),
      );
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (scrubbing)
            Padding(
              padding: EdgeInsets.only(left: timeW + 10, right: timeW + 10, bottom: 6),
              child: SizedBox(
                height: _thumb == null ? 26 : 132,
                child: Stack(clipBehavior: Clip.none, children: [
                  Positioned(
                    left: (x - bw / 2).clamp(0.0, math.max(0.0, w - bw)),
                    bottom: 0,
                    width: bw,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      if (_thumb != null)
                        Container(
                          width: 176,
                          height: 99,
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 12)],
                          ),
                          child: Image.memory(_thumb!, fit: BoxFit.cover, gaplessPlayback: true),
                        ),
                      if (_thumb != null) const SizedBox(height: 6),
                      Text(_fmt(pos),
                          style: const TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w700, shadows: _shadow)),
                    ]),
                  ),
                ]),
              ),
            ),
          Row(children: [
            SizedBox(width: timeW, child: Text(_fmt(pos), style: timeStyle)),
            const SizedBox(width: 10),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragStart: (d) => _dragTo(d.localPosition.dx, w),
                onHorizontalDragUpdate: (d) => _dragTo(d.localPosition.dx, w),
                onHorizontalDragEnd: (_) => _commitScrub(),
                onTapUp: (d) {
                  _dragTo(d.localPosition.dx, w);
                  _commitScrub();
                },
                child: track,
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: timeW,
              child: Text('-${_fmt(left)}', textAlign: TextAlign.right, style: timeStyle),
            ),
          ]),
        ],
      );
    });
  }

  // TV: one row of small icons. The focused one turns white and its name
  // shows in the middle; nothing else is drawn.
  Widget _buttonsRow() {
    final btns = _buttons;
    final focusIdx = _btnIndex.clamp(0, btns.length - 1);
    final inZone = _zone == _Zone.buttons;
    Widget b(int i) {
      final on = inZone && i == focusIdx;
      return GestureDetector(
        onTap: () {
          setState(() => _btnIndex = i);
          btns[i].onTap();
          _show(_Zone.buttons);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          width: 42,
          height: 42,
          margin: const EdgeInsets.symmetric(horizontal: 3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: on ? Colors.white : Colors.transparent,
          ),
          child: Icon(btns[i].icon,
              size: btns[i].id == 'play' ? 30 : 24,
              color: on ? Colors.black : Colors.white,
              shadows: on ? null : _shadow),
        ),
      );
    }

    return SizedBox(
      height: 42,
      child: Row(children: [
        for (var i = 0; i < 3 && i < btns.length; i++) b(i),
        Expanded(
          child: Center(
            child: AnimatedOpacity(
              opacity: inZone ? 1 : 0,
              duration: const Duration(milliseconds: 120),
              child: Text(btns[focusIdx].label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textDirection: TextDirection.rtl,
                  style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, shadows: _shadow)),
            ),
          ),
        ),
        for (var i = 3; i < btns.length; i++) b(i),
      ]),
    );
  }

  // Phone: the secondary actions as small icon + word, no boxes.
  Widget _touchRow() {
    final extra = _buttons.where((b) => !const {'rew', 'play', 'fwd'}.contains(b.id)).toList();
    return SizedBox(
      height: 40,
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
          for (final b in extra)
            Flexible(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  b.onTap();
                  _show(_Zone.bar);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(b.icon, size: 19, color: Colors.white, shadows: _shadow),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(b.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 12.5, fontWeight: FontWeight.w600, shadows: _shadow)),
                    ),
                  ]),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

/// One line in the player's side list (subtitles, audio…).
class _SheetRow extends StatelessWidget {
  final IconData icon;
  final String label;
  const _SheetRow(this.icon, this.label);

  @override
  Widget build(BuildContext context) {
    final on = FocusedScope.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      color: on ? Colors.white : Colors.transparent,
      child: Row(children: [
        Icon(icon, size: 20, color: on ? Colors.black : Colors.white70),
        const SizedBox(width: 12),
        Expanded(
          child: Text(label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 15, fontWeight: FontWeight.w600, color: on ? Colors.black : Colors.white)),
        ),
      ]),
    );
  }
}

class _NextCard extends StatelessWidget {
  final int seconds;
  final String label;
  final String? image;
  final VoidCallback onPlay;
  const _NextCard({required this.seconds, required this.label, this.image, required this.onPlay});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onPlay,
        child: Container(
          width: 380,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xE612141A),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(width: 132, height: 74, child: NetImage(image, cacheWidth: 300)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('الحلقة التالية خلال $seconds',
                    style: const TextStyle(color: Colors.white70, fontSize: 12.5, fontWeight: FontWeight.w600)),
                const SizedBox(height: 3),
                Text(label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
              ]),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8)),
              child: const Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.play_arrow_rounded, color: Colors.black, size: 20),
                SizedBox(width: 4),
                Text('شغّل', style: TextStyle(color: Colors.black, fontWeight: FontWeight.w700, fontSize: 13.5)),
              ]),
            ),
          ]),
        ),
      );
}
