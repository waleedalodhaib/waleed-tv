import 'package:flutter/material.dart';

import '../data/profiles.dart';
import '../data/sync_service.dart';
import 'radial_menu.dart';
import 'widgets.dart';

/// "Who's watching?" — pick, add or edit profiles.
class ProfilesPage extends StatefulWidget {
  const ProfilesPage({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context).push(PageRouteBuilder(
        pageBuilder: (_, __, ___) => const ProfilesPage(),
        transitionsBuilder: (_, a, __, c) => FadeTransition(opacity: a, child: c),
      ));

  @override
  State<ProfilesPage> createState() => _ProfilesPageState();
}

class _ProfilesPageState extends State<ProfilesPage> {
  Future<void> _add() async {
    final name = await askText(context, hint: 'اسم الملف');
    if (name == null) return;
    await Profiles.instance.add(name);
    SyncService.instance.pushSoon();
    setState(() {});
  }

  Future<void> _menu(Profile p) async {
    await showRadialMenu(context, title: p.name, actions: [
      RadialAction(Icons.edit_rounded, 'تغيير الاسم', () async {
        final n = await askText(context, hint: 'الاسم', initial: p.name);
        if (n != null) await Profiles.instance.update(Profile(p.id, n, p.color, kids: p.kids));
      }),
      RadialAction(Icons.child_care_rounded, p.kids ? 'إلغاء وضع الأطفال' : 'وضع الأطفال', () async {
        await Profiles.instance.update(Profile(p.id, p.name, p.color, kids: !p.kids));
      }),
      RadialAction(Icons.palette_rounded, 'تغيير اللون', () async {
        final i = Profiles.palette.indexOf(p.color);
        await Profiles.instance.update(Profile(p.id, p.name,
            Profiles.palette[(i + 1) % Profiles.palette.length], kids: p.kids));
      }),
      if (p.id != 'main')
        RadialAction(Icons.delete_outline_rounded, 'حذف الملف', () async {
          await Profiles.instance.remove(p.id);
        }),
    ]);
    SyncService.instance.pushSoon();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final list = Profiles.instance.list;
    final cur = Profiles.instance.current.value.id;
    return Scaffold(
      backgroundColor: kBg,
      body: AmbientBackground(
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('مين يشاهد؟', style: TextStyle(fontSize: 40, fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            const Text('امسك زر الوسط على أي ملف لتعديله',
                style: TextStyle(color: Colors.white54)),
            const SizedBox(height: 40),
            Wrap(spacing: 34, runSpacing: 30, alignment: WrapAlignment.center, children: [
              for (final p in list)
                _Avatar(
                  autofocus: p.id == cur,
                  label: p.name,
                  color: Color(p.color),
                  kids: p.kids,
                  onTap: () async {
                    await Profiles.instance.select(p);
                    if (context.mounted) Navigator.of(context).maybePop();
                  },
                  onLongPress: () => _menu(p),
                ),
              if (list.length < 6)
                _Avatar(label: 'إضافة', color: Colors.white24, icon: Icons.add_rounded, onTap: _add),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  final String label;
  final Color color;
  final bool kids;
  final IconData? icon;
  final bool autofocus;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  const _Avatar({
    required this.label,
    required this.color,
    required this.onTap,
    this.onLongPress,
    this.kids = false,
    this.icon,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        TvFocusable(
          autofocus: autofocus,
          focusScale: 1.12,
          radius: const BorderRadius.all(Radius.circular(80)),
          onTap: onTap,
          onLongPress: onLongPress,
          child: Container(
            width: 140,
            height: 140,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [color, color.withValues(alpha: 0.55)],
              ),
            ),
            alignment: Alignment.center,
            child: icon != null
                ? Icon(icon, size: 60, color: Colors.white)
                : Text(label.characters.first,
                    style: const TextStyle(fontSize: 60, fontWeight: FontWeight.w900, color: Colors.white)),
          ),
        ),
        const SizedBox(height: 12),
        Row(mainAxisSize: MainAxisSize.min, children: [
          if (kids) ...[
            const Icon(Icons.child_care_rounded, size: 18, color: kAccent),
            const SizedBox(width: 4),
          ],
          Text(label, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        ]),
      ]);
}
