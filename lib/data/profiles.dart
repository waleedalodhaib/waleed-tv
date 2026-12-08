import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Profile {
  final String id;
  final String name;
  final int color; // ARGB
  final bool kids;
  const Profile(this.id, this.name, this.color, {this.kids = false});

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'color': color, 'kids': kids};
  factory Profile.fromJson(Map j) => Profile('${j['id']}', '${j['name']}',
      (j['color'] as num?)?.toInt() ?? 0xFF38BDF8, kids: j['kids'] == true);
}

/// Who is watching. Each profile has its own progress, list and recommendations.
class Profiles {
  Profiles._();
  static final Profiles instance = Profiles._();

  static const palette = [0xFF38BDF8, 0xFFF472B6, 0xFFA78BFA, 0xFF34D399, 0xFFFBBF24, 0xFFF87171];

  List<Profile> list = const [Profile('main', 'وليد', 0xFF38BDF8)];
  final current = ValueNotifier<Profile>(const Profile('main', 'وليد', 0xFF38BDF8));

  /// Suffix for storage keys ('' for the main profile keeps old data working).
  String get suffix => current.value.id == 'main' ? '' : '_${current.value.id}';
  String suffixFor(String id) => id == 'main' ? '' : '_$id';

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    try {
      final raw = p.getString('profiles_v1');
      if (raw != null) {
        final l = (jsonDecode(raw) as List).whereType<Map>().map(Profile.fromJson).toList();
        if (l.isNotEmpty) list = l;
      }
    } catch (_) {}
    final id = p.getString('profile_current');
    current.value = list.firstWhere((e) => e.id == id, orElse: () => list.first);
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('profiles_v1', jsonEncode(list.map((e) => e.toJson()).toList()));
    await p.setInt('profiles_updated', DateTime.now().millisecondsSinceEpoch);
  }

  Future<void> select(Profile pr) async {
    current.value = pr;
    final p = await SharedPreferences.getInstance();
    await p.setString('profile_current', pr.id);
  }

  Future<Profile> add(String name, {bool kids = false}) async {
    final pr = Profile(DateTime.now().millisecondsSinceEpoch.toRadixString(36), name,
        palette[list.length % palette.length],
        kids: kids);
    list = [...list, pr];
    await _save();
    return pr;
  }

  Future<void> update(Profile pr) async {
    list = [for (final e in list) e.id == pr.id ? pr : e];
    if (current.value.id == pr.id) current.value = pr;
    await _save();
  }

  Future<void> remove(String id) async {
    if (id == 'main') return;
    list = list.where((e) => e.id != id).toList();
    if (current.value.id == id) await select(list.first);
    await _save();
  }

  /// Replace the list with the one from another device when it is newer.
  Future<void> mergeFrom(List<Profile> other, int otherUpdated) async {
    final p = await SharedPreferences.getInstance();
    final mine = p.getInt('profiles_updated') ?? 0;
    if (other.isEmpty || otherUpdated <= mine) return;
    list = other;
    await p.setString('profiles_v1', jsonEncode(list.map((e) => e.toJson()).toList()));
    await p.setInt('profiles_updated', otherUpdated);
    current.value = list.firstWhere((e) => e.id == current.value.id, orElse: () => list.first);
  }

  Future<int> updatedAt() async =>
      (await SharedPreferences.getInstance()).getInt('profiles_updated') ?? 0;
}
