import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'browse_page.dart';
import 'home_page.dart';
import 'live_page.dart';
import 'search_page.dart';
import 'side_menu.dart';

/// The side menu switches sections in place (like the tab bar does):
/// choosing "مسلسلات" replaces what is shown instead of stacking a page.
class Sections {
  static final current = ValueNotifier<String>('home');

  static Widget page(String id) => switch (id) {
        'series' => const BrowsePage(type: 'series'),
        'movies' => const BrowsePage(type: 'movie'),
        'anime' => const AnimePage(),
        'arabic' => const LanguagePage.arabic(),
        'turkish' => const LanguagePage.turkish(),
        'categories' => const CategoriesPage(),
        'live' => const LivePage(),
        'newhot' => const NewHotPage(),
        'mylist' => const MyListPage(),
        'search' => const SearchPage(),
        _ => const HomePage(),
      };
}

/// Marks a page as a section root: its top-corner button opens the menu
/// instead of going back.
class SectionScope extends InheritedWidget {
  const SectionScope({super.key, required super.child});
  static bool of(BuildContext context) => context.getInheritedWidgetOfExactType<SectionScope>() != null;
  @override
  bool updateShouldNotify(SectionScope oldWidget) => false;
}

class SectionHost extends StatelessWidget {
  const SectionHost({super.key});

  KeyEventResult _edge(BuildContext context, KeyEvent e) {
    if (e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.arrowRight) return KeyEventResult.ignored;
    final f = FocusManager.instance.primaryFocus;
    if (f != null && f.focusInDirection(TraversalDirection.right)) return KeyEventResult.handled;
    showSideMenu(context);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
        valueListenable: Sections.current,
        builder: (context, id, _) => PopScope(
          // Back from a section returns to the home section first.
          canPop: id == 'home',
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && id != 'home') Sections.current.value = 'home';
          },
          child: Focus(
            onKeyEvent: (_, e) => id == 'home' ? KeyEventResult.ignored : _edge(context, e),
            child: SectionScope(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: KeyedSubtree(key: ValueKey(id), child: Sections.page(id)),
              ),
            ),
          ),
        ),
      );
}
