import 'package:flutter/material.dart';

import '../api/models.dart';
import '../api/stremio.dart';
import 'details_page.dart';
import 'item_menu.dart';
import 'widgets.dart';

const genreAr = {
  'Action': 'أكشن',
  'Adventure': 'مغامرة',
  'Animation': 'رسوم متحركة',
  'Biography': 'سيرة ذاتية',
  'Comedy': 'كوميديا',
  'Crime': 'جريمة',
  'Documentary': 'وثائقي',
  'Drama': 'دراما',
  'Family': 'عائلي',
  'Fantasy': 'فانتازيا',
  'History': 'تاريخي',
  'Horror': 'رعب',
  'Mystery': 'غموض',
  'Romance': 'رومانسي',
  'Sci-Fi': 'خيال علمي',
  'Sport': 'رياضة',
  'Thriller': 'إثارة',
  'War': 'حرب',
  'Western': 'غربي',
  'Reality-TV': 'تلفزيون الواقع',
  'Talk-Show': 'برامج حوارية',
  'Game-Show': 'مسابقات',
  'Music': 'موسيقى',
  'Musical': 'موسيقي',
  'News': 'أخبار',
};

String genreLabel(String g) => genreAr[g] ?? g;

Future<void> openDetails(BuildContext context, String type, String id) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => DetailsPage(type: type, id: id)));

PosterCard posterFor(BuildContext context, MetaItem m, String fallbackType,
    {bool autofocus = false, VoidCallback? onChanged}) {
  final type = m.type.isEmpty ? fallbackType : m.type;
  return PosterCard(
    autofocus: autofocus,
    id: m.id,
    imdbRating: m.imdbRating,
    backdrop: m.background,
    poster: m.poster,
    title: m.name,
    subtitle: [
      if (m.releaseInfo != null) m.releaseInfo!,
      if (m.genres.isNotEmpty) genreLabel(m.genres.first),
    ].join(' · '),
    onTap: () async {
      await openDetails(context, type, m.id);
      onChanged?.call();
    },
    onLongPress: () => showItemMenu(
      context,
      ItemRef(m.id, type, m.name, poster: m.poster, background: m.background),
      onChanged: onChanged,
    ),
  );
}

class PosterRow extends StatelessWidget {
  final int count;
  final Widget Function(int) builder;
  final double height;
  const PosterRow({super.key, required this.count, required this.builder, this.height = 312});

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 16),
          itemCount: count,
          separatorBuilder: (_, __) => const SizedBox(width: 20),
          itemBuilder: (_, i) => builder(i),
        ),
      );
}

class CatalogRow extends StatefulWidget {
  final Addon addon;
  final CatalogDef catalog;
  final String title;
  final String? genre;
  final bool autofocusFirst;
  final VoidCallback? onChanged;

  const CatalogRow({
    super.key,
    required this.addon,
    required this.catalog,
    required this.title,
    this.genre,
    this.autofocusFirst = false,
    this.onChanged,
  });

  @override
  State<CatalogRow> createState() => _CatalogRowState();
}

class _CatalogRowState extends State<CatalogRow> {
  late final Future<List<MetaItem>> _items =
      Stremio.instance.catalog(widget.addon, widget.catalog, genre: widget.genre);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<MetaItem>>(
      future: _items,
      builder: (context, snap) {
        final items = snap.data ?? const [];
        if (snap.connectionState == ConnectionState.done && items.isEmpty) {
          return const SizedBox.shrink();
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          RowTitle(widget.title),
          items.isEmpty
              ? const SizedBox(
                  height: 312, child: Center(child: CircularProgressIndicator(color: kAccent)))
              : PosterRow(
                  count: items.length,
                  builder: (i) => posterFor(context, items[i], widget.catalog.type,
                      autofocus: widget.autofocusFirst && i == 0, onChanged: widget.onChanged),
                ),
        ]);
      },
    );
  }
}

/// Netflix-style "Top 10" with big outlined numbers next to the posters.
class Top10Row extends StatefulWidget {
  final Addon addon;
  final CatalogDef catalog;
  final String title;
  final VoidCallback? onChanged;
  const Top10Row(
      {super.key, required this.addon, required this.catalog, required this.title, this.onChanged});

  @override
  State<Top10Row> createState() => _Top10RowState();
}

class _Top10RowState extends State<Top10Row> {
  late final Future<List<MetaItem>> _items = Stremio.instance.catalog(widget.addon, widget.catalog);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<MetaItem>>(
      future: _items,
      builder: (context, snap) {
        final items = (snap.data ?? const []).take(10).toList();
        if (items.isEmpty) return const SizedBox.shrink();
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          RowTitle(widget.title),
          PosterRow(
            count: items.length,
            height: 300,
            builder: (i) => Row(mainAxisSize: MainAxisSize.min, children: [
              Directionality(
                textDirection: TextDirection.ltr,
                child: Stack(children: [
                  Text('${i + 1}',
                      style: TextStyle(
                        fontSize: 150,
                        height: 1,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -10,
                        foreground: Paint()
                          ..style = PaintingStyle.stroke
                          ..strokeWidth = 4
                          ..color = Colors.white70,
                      )),
                  Text('${i + 1}',
                      style: const TextStyle(
                        fontSize: 150,
                        height: 1,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -10,
                        color: kBg,
                      )),
                ]),
              ),
              posterFor(context, items[i], widget.catalog.type, onChanged: widget.onChanged),
            ]),
          ),
        ]);
      },
    );
  }
}
