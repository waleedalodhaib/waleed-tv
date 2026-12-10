import 'dart:async';

import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../api/models.dart';
import '../api/stremio.dart';
import 'details_page.dart';
import 'widgets.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({super.key});
  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _ctrl = TextEditingController();
  Future<List<MetaItem>>? _results;

  // Before you type: what's popular now, so the page is never empty.
  late final Future<List<MetaItem>> _popular = () async {
    try {
      final cats = await Stremio.instance.homeCatalogs();
      final lists = await Future.wait(cats.take(2).map((c) => Stremio.instance.catalog(c.$1, c.$2)));
      final out = <MetaItem>[];
      for (var i = 0; i < 12; i++) {
        for (final l in lists) {
          if (i < l.length) out.add(l[i]);
        }
      }
      return out;
    } catch (_) {
      return const <MetaItem>[];
    }
  }();
  Timer? _debounce;

  void _typing(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 600), _run);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  final _speech = SpeechToText();
  bool _listening = false;

  // Voice search (remote mic on Google TV, phone mic on iPhone).
  Future<void> _voice() async {
    if (_listening) {
      await _speech.stop();
      setState(() => _listening = false);
      return;
    }
    final ok = await _speech.initialize(
      onStatus: (s) {
        if ((s == 'done' || s == 'notListening') && mounted) setState(() => _listening = false);
      },
      onError: (_) {
        if (mounted) setState(() => _listening = false);
      },
    );
    if (!ok) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('البحث بالصوت غير متاح في هذا الجهاز')));
      }
      return;
    }
    final locales = await _speech.locales();
    final ar = locales.where((l) => l.localeId.toLowerCase().startsWith('ar')).firstOrNull;
    setState(() => _listening = true);
    await _speech.listen(
      localeId: ar?.localeId,
      onResult: (r) {
        _ctrl.text = r.recognizedWords;
        if (r.finalResult) {
          setState(() => _listening = false);
          _run();
        }
      },
    );
  }

  void _run() {
    final q = _ctrl.text.trim();
    if (q.isEmpty) {
      if (_results != null) setState(() => _results = null);
      return;
    }
    setState(() => _results = Stremio.instance.search(q));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBg,
      appBar: AppBar(
        title: const Text('بحث'),
        backgroundColor: Colors.transparent,
        automaticallyImplyLeading: false,
        leading: const Center(child: BackArrow()),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 18),
            child: Row(children: [
              Expanded(
                child: TvTextField(
                  controller: _ctrl,
                  autofocus: true,
                  icon: Icons.search,
                  hint: _listening ? 'أسمعك… تكلّم الحين' : 'اكتب أو اضغط المايك وقل اسم العمل',
                  onChanged: _typing,
                  onSubmitted: (_) => _run(),
                ),
              ),
              const SizedBox(width: 12),
              TvFocusable(
                radius: const BorderRadius.all(Radius.circular(30)),
                focusScale: 1.1,
                onTap: _voice,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _listening ? Colors.redAccent : Colors.white.withValues(alpha: 0.12),
                  ),
                  child: Icon(_listening ? Icons.graphic_eq_rounded : Icons.mic_rounded, size: 26),
                ),
              ),
            ]),
          ),
          Expanded(
            child: FutureBuilder<List<MetaItem>>(
              key: ValueKey(_results == null),
              future: _results ?? _popular,
              builder: (context, snap) {
                final searching = _results != null;
                if (snap.connectionState != ConnectionState.done) {
                  return searching
                      ? const Center(
                          child: SizedBox(
                              width: 28,
                              height: 28,
                              child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)))
                      : const SizedBox.shrink();
                }
                final items = snap.data ?? const [];
                if (items.isEmpty) {
                  return searching
                      ? const Center(child: Text('ما فيه نتائج', style: TextStyle(color: Colors.white60)))
                      : const SizedBox.shrink();
                }
                return CustomScrollView(slivers: [
                  if (!searching)
                    const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(24, 0, 24, 12),
                        child: Text('الأكثر مشاهدة الآن',
                            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                      ),
                    ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
                    sliver: SliverGrid.builder(
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 170,
                        mainAxisSpacing: 22,
                        crossAxisSpacing: 18,
                        childAspectRatio: 0.5,
                      ),
                      itemCount: items.length,
                      itemBuilder: (_, i) {
                        final m = items[i];
                        return PosterCard(
                          id: m.id,
                          imdbRating: m.imdbRating,
                          poster: m.poster,
                          title: m.name,
                          subtitle: m.releaseInfo,
                          onTap: () => Navigator.of(context)
                              .push(MaterialPageRoute(builder: (_) => DetailsPage(type: m.type, id: m.id))),
                        );
                      },
                    ),
                  ),
                ]);
              },
            ),
          ),
        ],
      ),
    );
  }
}
