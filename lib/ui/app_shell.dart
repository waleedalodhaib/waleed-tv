import 'package:flutter/material.dart';

import '../data/profiles.dart';
import 'browse_page.dart' show MyListPage;
import 'downloads_page.dart';
import 'sections.dart';
import 'profiles_page.dart';
import 'search_page.dart';
import 'settings_page.dart';
import 'side_menu.dart' show NewHotPage;
import 'widgets.dart';

/// iPhone/iPad layout: real sections like Instagram / Netflix.
/// Each tab keeps its own pages and scroll position; switching tabs never
/// stacks one on top of another. Tapping the current tab again goes back to
/// its first page.
class AppShell extends StatefulWidget {
  const AppShell({super.key});
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _tab = 0;
  final _keys = List.generate(5, (_) => GlobalKey<NavigatorState>());
  final _observers = List.generate(5, (_) => _TabObserver());
  final _built = <int>{0}; // tabs are created the first time you open them

  static const _items = <(IconData, IconData, String)>[
    (Icons.home_outlined, Icons.home_rounded, 'الرئيسية'),
    (Icons.local_fire_department_outlined, Icons.local_fire_department_rounded, 'جديد ورائج'),
    (Icons.search_rounded, Icons.search_rounded, 'بحث'),
    (Icons.bookmark_border_rounded, Icons.bookmark_rounded, 'قائمتي'),
    (Icons.person_outline_rounded, Icons.person_rounded, 'حسابي'),
  ];

  Widget _root(int i) => switch (i) {
        0 => const SectionHost(),
        1 => const NewHotPage(),
        2 => const SearchPage(),
        3 => const MyListPage(),
        _ => const MorePage(),
      };

  void _select(int i) {
    if (i == _tab) {
      final nav = _keys[i].currentState;
      if (nav != null && nav.canPop()) {
        nav.popUntil((r) => r.isFirst);
      } else if (i == 0) {
        Sections.current.value = 'home'; // tap Home again: back to the main page
      }
      return;
    }
    setState(() {
      _tab = i;
      _built.add(i);
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final nav = _keys[_tab].currentState;
        if (nav != null && nav.canPop()) {
          nav.pop();
        } else if (_tab != 0) {
          setState(() => _tab = 0);
        }
      },
      child: Scaffold(
        backgroundColor: kBg,
        extendBody: true,
        body: Stack(children: [
          IndexedStack(
            index: _tab,
            children: [
              for (var i = 0; i < 5; i++)
                _built.contains(i)
                    ? MediaQuery(
                        data: MediaQuery.of(context).copyWith(
                          padding: MediaQuery.of(context).padding.copyWith(
                              bottom: MediaQuery.of(context).padding.bottom + 62),
                          viewPadding: MediaQuery.of(context).viewPadding.copyWith(
                              bottom: MediaQuery.of(context).viewPadding.bottom + 62),
                        ),
                        child: HeroControllerScope.none(
                        child: Navigator(
                          key: _keys[i],
                          observers: [_observers[i]],
                          onGenerateRoute: (_) => MaterialPageRoute(builder: (_) => _root(i)),
                        ),
                      ),
                      )
                    : const SizedBox.shrink(),
            ],
          ),
          // Small back arrow for pages opened inside the current tab.
          ValueListenableBuilder<bool>(
            valueListenable: _observers[_tab].canPop,
            builder: (_, can, __) {
              if (!can) return const SizedBox.shrink();
              final vp = MediaQuery.viewPaddingOf(context);
              return Positioned(
                top: vp.top + 10,
                right: vp.right + 14,
                child: GestureDetector(
                  onTap: () => _keys[_tab].currentState?.maybePop(),
                  child: const BackArrowBody(),
                ),
              );
            },
          ),
        ]),
        bottomNavigationBar: _TabBar(items: _items, selected: _tab, onSelect: _select),
      ),
    );
  }
}

class _TabObserver extends NavigatorObserver {
  final canPop = ValueNotifier<bool>(false);
  final _pages = <Route>[];
  void _update() => WidgetsBinding.instance.addPostFrameCallback((_) {
        canPop.value = _pages.length > 1 && _pages.last is PageRoute;
      });
  @override
  void didPush(Route route, Route? previousRoute) {
    _pages.add(route);
    _update();
  }

  @override
  void didPop(Route route, Route? previousRoute) {
    _pages.remove(route);
    _update();
  }

  @override
  void didRemove(Route route, Route? previousRoute) {
    _pages.remove(route);
    _update();
  }

  @override
  void didReplace({Route? newRoute, Route? oldRoute}) {
    final i = oldRoute == null ? -1 : _pages.indexOf(oldRoute);
    if (i >= 0 && newRoute != null) _pages[i] = newRoute;
    _update();
  }
}

class _TabBar extends StatelessWidget {
  final List<(IconData, IconData, String)> items;
  final int selected;
  final ValueChanged<int> onSelect;
  const _TabBar({required this.items, required this.selected, required this.onSelect});

  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.only(top: 8, bottom: 4 + MediaQuery.viewPaddingOf(context).bottom),
        decoration: const BoxDecoration(
          color: Color(0xF2080B12),
          border: Border(top: BorderSide(color: Colors.white10, width: 0.5)),
        ),
        child: Row(children: [
          for (var i = 0; i < items.length; i++)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onSelect(i),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 150),
                      child: Icon(
                        i == selected ? items[i].$2 : items[i].$1,
                        key: ValueKey('$i${i == selected}'),
                        size: 26,
                        color: i == selected ? Colors.white : Colors.white54,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(items[i].$3,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: i == selected ? FontWeight.w800 : FontWeight.w500,
                          color: i == selected ? Colors.white : Colors.white54,
                        )),
                  ]),
                ),
              ),
            ),
        ]),
      );
}

/// "حسابي" tab: profile, downloads and every other section, in one clean list.
class MorePage extends StatelessWidget {
  const MorePage({super.key});

  @override
  Widget build(BuildContext context) {
    // Settings and the profile switcher cover the whole screen (no tab bar),
    // everything else opens inside the tab with the bar still visible.
    void go(Widget page) => Navigator.of(context,
            rootNavigator: page is SettingsPage || page is ProfilesPage)
        .push(MaterialPageRoute(builder: (_) => page));
    final sections = <(IconData, String, Widget)>[
      (Icons.download_rounded, 'التنزيلات', const DownloadsPage()),
      (Icons.people_alt_rounded, 'الملفات الشخصية', const ProfilesPage()),
      (Icons.settings_rounded, 'الإعدادات', const SettingsPage()),
    ];
    return Scaffold(
      backgroundColor: kBg,
      body: AmbientBackground(
        child: ValueListenableBuilder<Profile>(
          valueListenable: Profiles.instance.current,
          builder: (context, p, _) => ListView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 120),
            children: [
              // Profile card
              GestureDetector(
                onTap: () => go(const ProfilesPage()),
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: Colors.white10),
                  ),
                  child: Row(children: [
                    Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        color: Color(p.color),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      alignment: Alignment.center,
                      child: Text(p.name.characters.first,
                          style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900)),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(p.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                        const Text('تبديل الملف الشخصي',
                            style: TextStyle(color: Colors.white54, fontSize: 13)),
                      ]),
                    ),
                    const Icon(Icons.chevron_left_rounded, color: Colors.white38),
                  ]),
                ),
              ),
              const SizedBox(height: 22),
              Container(
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(children: [
                  for (var i = 0; i < sections.length; i++) ...[
                    if (i > 0)
                      Container(height: 0.5, margin: const EdgeInsetsDirectional.only(start: 60), color: Colors.white12),
                    InkWell(
                      onTap: () => go(sections[i].$3),
                      borderRadius: BorderRadius.circular(20),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
                        child: Row(children: [
                          Icon(sections[i].$1, color: Colors.white70),
                          const SizedBox(width: 18),
                          Expanded(
                            child: Text(sections[i].$2,
                                style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600)),
                          ),
                          const Icon(Icons.chevron_left_rounded, color: Colors.white30),
                        ]),
                      ),
                    ),
                  ],
                ]),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
