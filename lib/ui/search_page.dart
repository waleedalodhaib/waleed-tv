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
    if (q.isEmpty) return;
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
            padding: const EdgeInsets.all(24),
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
                    color: _listening ? Colors.redAccent : Colors.white.withValues(alpha: 0.1),
                    border: Border.all(color: Colors.white24),
                  ),
                  child: Icon(_listening ? Icons.graphic_eq_rounded : Icons.mic_rounded, size: 26),
                ),
              ),
            ]),
          ),
          Expanded(
            child: _results == null
                ? const SizedBox.shrink()
                : FutureBuilder<List<MetaItem>>(
                    future: _results,
                    builder: (context, snap) {
                      if (snap.connectionState != ConnectionState.done) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      final items = snap.data ?? const [];
                      if (items.isEmpty) return const Center(child: Text('ما فيه نتائج'));
                      return GridView.builder(
                        padding: const EdgeInsets.all(24),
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
                            onTap: () => Navigator.of(context).push(MaterialPageRoute(
                                builder: (_) => DetailsPage(type: m.type, id: m.id))),
                          );
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
