import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../api/live_tv.dart';
import '../data/settings_store.dart';
import 'settings_page.dart';
import 'widgets.dart';
import 'screensaver.dart';

/// Live channels from your M3U playlist, grouped by category.
class LivePage extends StatefulWidget {
  const LivePage({super.key});
  @override
  State<LivePage> createState() => _LivePageState();
}

class _LivePageState extends State<LivePage> {
  late Future<List<LiveChannel>?> _data = _load();

  Future<List<LiveChannel>?> _load() async {
    final link = await SettingsStore.instance.m3uLink();
    if (link == null) return null;
    return LiveTv.load(link);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBg,
      body: AmbientBackground(
        child: FutureBuilder<List<LiveChannel>?>(
          future: _data,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator(color: kAccent));
            }
            if (snap.hasError || snap.data == null || snap.data!.isEmpty) {
              return Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(
                    snap.data == null && !snap.hasError
                        ? 'أضف رابط قائمة القنوات (M3U) من الإعدادات ← القنوات المباشرة'
                        : 'ما قدرت أقرأ قائمة القنوات. تأكد من الرابط.',
                    style: const TextStyle(fontSize: 18, color: Colors.white70),
                  ),
                  const SizedBox(height: 18),
                  PillButton(
                    autofocus: true,
                    primary: true,
                    icon: Icons.settings_rounded,
                    label: 'افتح الإعدادات',
                    onTap: () async {
                      await Navigator.of(context, rootNavigator: true)
                          .push(MaterialPageRoute(builder: (_) => const SettingsPage()));
                      setState(() => _data = _load());
                    },
                  ),
                ]),
              );
            }
            final groups = <String, List<LiveChannel>>{};
            for (final c in snap.data!) {
              groups.putIfAbsent(c.group, () => []).add(c);
            }
            var first = true;
            return ListView(padding: EdgeInsets.fromLTRB(sideMargin(context), 30, sideMargin(context), 60), children: [
              const Row(children: [
                BackArrow(),
                Text('قنوات مباشرة', style: TextStyle(fontSize: 34, fontWeight: FontWeight.w900)),
              ]),
              for (final g in groups.entries) ...[
                const SizedBox(height: 22),
                Text(g.key, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                const SizedBox(height: 12),
                Wrap(spacing: 16, runSpacing: 16, children: [
                  for (final c in g.value.take(200))
                    Builder(builder: (_) {
                      final af = first;
                      first = false;
                      return TvFocusable(
                        autofocus: af,
                        radius: const BorderRadius.all(Radius.circular(18)),
                        onTap: () => Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(
                            builder: (_) => LivePlayerPage(channels: g.value, index: g.value.indexOf(c)))),
                        child: Container(
                          width: 180,
                          height: 120,
                          color: Colors.white.withValues(alpha: 0.06),
                          padding: const EdgeInsets.all(12),
                          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                            SizedBox(
                              height: 54,
                              child: c.logo == null
                                  ? const Icon(Icons.live_tv_rounded, size: 40, color: kAccent)
                                  : NetImage(c.logo, fit: BoxFit.contain, cacheWidth: 200),
                            ),
                            const SizedBox(height: 8),
                            Text(c.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                          ]),
                        ),
                      );
                    }),
                ]),
              ],
            ]);
          },
        ),
      ),
    );
  }
}

/// Live channel player: ↑/↓ change channel, Back closes.
class LivePlayerPage extends StatefulWidget {
  final List<LiveChannel> channels;
  final int index;
  const LivePlayerPage({super.key, required this.channels, required this.index});
  @override
  State<LivePlayerPage> createState() => _LivePlayerPageState();
}

class _LivePlayerPageState extends State<LivePlayerPage> {
  final _player = Player();
  late final _video = VideoController(_player);
  late int _i = widget.index;
  bool _showName = true;

  @override
  void initState() {
    super.initState();
    Screensaver.hold();
    _play();
  }

  void _play() {
    _player.open(Media(widget.channels[_i].url));
    setState(() => _showName = true);
    Future.delayed(const Duration(seconds: 4), () {
      if (mounted) setState(() => _showName = false);
    });
  }

  @override
  void dispose() {
    Screensaver.release();
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.channels[_i];
    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        autofocus: true,
        onKeyEvent: (_, e) {
          if (e is! KeyDownEvent) return KeyEventResult.ignored;
          final n = widget.channels.length;
          if (e.logicalKey == LogicalKeyboardKey.arrowUp || e.logicalKey == LogicalKeyboardKey.channelUp) {
            _i = (_i + 1) % n;
            _play();
            return KeyEventResult.handled;
          }
          if (e.logicalKey == LogicalKeyboardKey.arrowDown || e.logicalKey == LogicalKeyboardKey.channelDown) {
            _i = (_i - 1 + n) % n;
            _play();
            return KeyEventResult.handled;
          }
          if (OkGuard.isOk(e.logicalKey)) {
            setState(() => _showName = !_showName);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Stack(fit: StackFit.expand, children: [
          Video(controller: _video, controls: NoVideoControls),
          StreamBuilder<bool>(
            stream: _player.stream.buffering,
            builder: (_, b) => (b.data ?? true)
                ? const Center(child: CircularProgressIndicator(color: kAccent))
                : const SizedBox(),
          ),
          if (Platform.isIOS && _showName)
            Positioned(
              top: 20 + MediaQuery.viewPaddingOf(context).top,
              right: 24 + MediaQuery.viewPaddingOf(context).right,
              child: GestureDetector(
                onTap: () => Navigator.of(context).maybePop(),
                child: const BackArrowBody(),
              ),
            ),
          AnimatedOpacity(
            opacity: _showName ? 1 : 0,
            duration: const Duration(milliseconds: 300),
            child: Align(
              alignment: Alignment.bottomRight,
              child: Container(
                margin: const EdgeInsets.all(40),
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                decoration: BoxDecoration(
                  color: const Color(0xDD0D1422),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.circle, color: Colors.redAccent, size: 12),
                  const SizedBox(width: 8),
                  Text(c.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                  const SizedBox(width: 12),
                  const Text('↑↓ تغيير القناة', style: TextStyle(color: Colors.white54)),
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
