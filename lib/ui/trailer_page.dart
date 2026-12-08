import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../api/models.dart';
import '../api/trailer.dart';
import 'widgets.dart';
import 'screensaver.dart';

/// Full-screen trailer with sound. OK pauses, Back closes.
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

  @override
  void initState() {
    super.initState();
    Screensaver.hold();
    _start();
    _player.stream.completed.listen((done) {
      if (done && mounted) Navigator.of(context).maybePop();
    });
  }

  Future<void> _start() async {
    final l = await Trailers.instance.forTitle(widget.meta);
    if (!mounted) return;
    if (l == null) {
      final ids = await Trailers.instance.idsFor(widget.meta);
      if (ids.isNotEmpty) {
        // Couldn't play it here: open it in the YouTube app instead.
        final ok = await launchUrl(Uri.parse('https://www.youtube.com/watch?v=${ids.first}'),
            mode: LaunchMode.externalApplication);
        if (ok && mounted) {
          Navigator.of(context).maybePop();
          return;
        }
      }
      if (mounted) setState(() => _error = 'ما لقيت إعلان لهذا العمل');
      return;
    }
    await _player.open(Media(l.$1));
    if (l.$2 != null) await _player.setAudioTrack(AudioTrack.uri(l.$2!));
  }

  @override
  void dispose() {
    Screensaver.release();
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        autofocus: true,
        onKeyEvent: (_, e) {
          if (e is KeyDownEvent && OkGuard.isOk(e.logicalKey)) {
            _player.playOrPause();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: GestureDetector(
          onTap: _player.playOrPause,
          child: Stack(fit: StackFit.expand, children: [
            Video(controller: _video, controls: NoVideoControls),
            StreamBuilder<bool>(
              stream: _player.stream.buffering,
              builder: (_, b) => (b.data ?? true) && _error == null
                  ? const Center(child: CircularProgressIndicator(color: kAccent))
                  : const SizedBox(),
            ),
            if (_error != null)
              Center(child: Text(_error!, style: const TextStyle(fontSize: 20))),
            if (Platform.isIOS)
              Positioned(
                top: 20 + MediaQuery.viewPaddingOf(context).top,
                left: 24 + MediaQuery.viewPaddingOf(context).left,
                child: GestureDetector(
                  onTap: () => Navigator.of(context).maybePop(),
                  child: const BackArrowBody(),
                ),
              ),
            Positioned(
              top: 24 + MediaQuery.viewPaddingOf(context).top,
              right: 32 + MediaQuery.viewPaddingOf(context).right,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text('الإعلان · ${widget.meta.name}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
