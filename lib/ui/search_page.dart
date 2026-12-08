import 'dart:async';

import 'package:flutter/material.dart';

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
            child: TvTextField(
              controller: _ctrl,
              autofocus: true,
              icon: Icons.search,
              hint: 'اكتب اسم فيلم أو مسلسل أو أنمي',
              onChanged: _typing,
              onSubmitted: (_) => _run(),
            ),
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
