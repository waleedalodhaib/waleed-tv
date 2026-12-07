import 'package:flutter/material.dart';

import '../api/models.dart';
import '../api/stremio.dart';
import '../data/favorites_store.dart';
import '../data/progress_store.dart';
import 'details_page.dart';
import 'playback.dart';
import 'widgets.dart';

class ItemRef {
  final String id, type, name;
  final String? poster, background;
  const ItemRef(this.id, this.type, this.name, {this.poster, this.background});
}

/// Netflix-style options when holding OK (or long-pressing) on a title.
Future<void> showItemMenu(BuildContext context, ItemRef it, {VoidCallback? onChanged}) async {
  final inList = await FavoritesStore.instance.contains(it.id);
  final progress = (await ProgressStore.instance.all()).values.where((p) => p.metaId == it.id);
  final inContinue = progress.any((p) => !p.finished && p.positionMs > 30000);
  final movieWatched = it.type == 'movie' && progress.any((p) => p.finished);
  if (!context.mounted) return;
  final nav = Navigator.of(context);

  Future<MetaItem?> meta() => Stremio.instance.meta(it.type, it.id);

  final actions = <(IconData, String, Future<void> Function())>[
    (
      Icons.play_arrow_rounded,
      'شغّل',
      () async {
        final m = await meta();
        if (m == null || !context.mounted) return;
        if (it.type == 'movie') {
          await Playback.start(context, m, it.type, null);
        } else {
          await nav.push(MaterialPageRoute(builder: (_) => DetailsPage(type: it.type, id: it.id)));
        }
      }
    ),
    (
      Icons.info_outline,
      'التفاصيل والحلقات',
      () async {
        await nav.push(MaterialPageRoute(builder: (_) => DetailsPage(type: it.type, id: it.id)));
      }
    ),
    (
      inList ? Icons.check : Icons.add,
      inList ? 'احذف من قائمتي' : 'أضف إلى قائمتي',
      () async {
        await FavoritesStore.instance.toggle(FavItem(it.id, it.type, it.name, it.poster));
      }
    ),
    if (it.type == 'movie')
      (
        movieWatched ? Icons.visibility_off_outlined : Icons.visibility_outlined,
        movieWatched ? 'علّمه كغير مُشاهَد' : 'علّمه كمُشاهَد',
        () async {
          if (movieWatched) {
            await ProgressStore.instance.markUnwatched(it.id);
          } else {
            await ProgressStore.instance.markWatched(
                videoId: it.id,
                metaId: it.id,
                type: it.type,
                name: it.name,
                poster: it.poster,
                background: it.background);
          }
        }
      ),
    if (inContinue)
      (
        Icons.remove_circle_outline,
        'احذف من "أكمل المشاهدة"',
        () async {
          await ProgressStore.instance.removeTitle(it.id);
        }
      ),
    if (it.type == 'movie')
      (
        Icons.list,
        'اختيار رابط بنفسي',
        () async {
          final m = await meta();
          if (m == null || !context.mounted) return;
          await Playback.start(context, m, it.type, null, showList: true);
        }
      ),
  ];

  await showModalBottomSheet(
    context: context,
    backgroundColor: const Color(0xF2111827),
    constraints: const BoxConstraints(maxWidth: 560),
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
          child: Row(children: [
            SizedBox(
              width: 46,
              height: 68,
              child: ClipRRect(borderRadius: BorderRadius.circular(6), child: NetImage(it.poster)),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(it.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
            ),
          ]),
        ),
        const Divider(),
        for (var i = 0; i < actions.length; i++)
          ListTile(
            autofocus: i == 0,
            leading: Icon(actions[i].$1, color: kAccent),
            title: Text(actions[i].$2, style: const TextStyle(fontSize: 16)),
            onTap: () async {
              Navigator.pop(ctx);
              await actions[i].$3();
              onChanged?.call();
            },
          ),
        const SizedBox(height: 10),
      ]),
    ),
  );
}
