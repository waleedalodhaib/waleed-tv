import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class FavItem {
  final String id, type, name;
  final String? poster;
  FavItem(this.id, this.type, this.name, this.poster);

  Map<String, dynamic> toJson() => {'id': id, 'type': type, 'name': name, 'poster': poster};
  factory FavItem.fromJson(Map j) =>
      FavItem('${j['id']}', '${j['type']}', '${j['name']}', j['poster'] as String?);
}

/// "My list" saved on the device (newest first).
class FavoritesStore {
  FavoritesStore._();
  static final FavoritesStore instance = FavoritesStore._();
  static const _key = 'favorites_v1';

  Future<List<FavItem>> all() async {
    final raw = (await SharedPreferences.getInstance()).getString(_key);
    if (raw == null) return [];
    return (jsonDecode(raw) as List).whereType<Map>().map(FavItem.fromJson).toList();
  }

  Future<bool> contains(String id) async => (await all()).any((f) => f.id == id);

  /// Returns true if it is now in the list.
  Future<bool> toggle(FavItem item) async {
    final list = await all();
    final had = list.any((f) => f.id == item.id);
    list.removeWhere((f) => f.id == item.id);
    if (!had) list.insert(0, item);
    await (await SharedPreferences.getInstance())
        .setString(_key, jsonEncode(list.map((f) => f.toJson()).toList()));
    return !had;
  }
}
