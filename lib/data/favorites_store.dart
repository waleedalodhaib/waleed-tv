import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'profiles.dart';
import 'sync_service.dart';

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
  static const _base = 'favorites_v1';
  String get _key => '$_base${Profiles.instance.suffix}';
  String _logKey(String profileId) => 'favorites_log_v1${Profiles.instance.suffixFor(profileId)}';

  /// id -> [timestamp, added?] — lets two devices agree on adds and removals.
  Future<Map<String, dynamic>> logFor(String profileId) async {
    final raw = (await SharedPreferences.getInstance()).getString(_logKey(profileId));
    return raw == null ? {} : Map<String, dynamic>.from(jsonDecode(raw) as Map);
  }

  Future<List<Map>> rawFor(String profileId) async {
    final raw = (await SharedPreferences.getInstance())
        .getString('$_base${Profiles.instance.suffixFor(profileId)}');
    return raw == null ? [] : (jsonDecode(raw) as List).whereType<Map>().toList();
  }

  Future<bool> mergeFor(String profileId, List otherItems, Map otherLog) async {
    final p = await SharedPreferences.getInstance();
    final items = await rawFor(profileId);
    final log = await logFor(profileId);
    var changed = false;
    otherLog.forEach((id, v) {
      if (v is! List || v.length < 2) return;
      final mineTs = ((log[id] as List?)?.first as num?) ?? 0;
      if ((v[0] as num) <= mineTs) return;
      log['$id'] = v;
      changed = true;
      items.removeWhere((e) => e['id'] == id);
      if (v[1] == true) {
        final it = otherItems.whereType<Map>().where((e) => e['id'] == id).firstOrNull;
        if (it != null) items.insert(0, it);
      }
    });
    if (changed) {
      await p.setString('$_base${Profiles.instance.suffixFor(profileId)}', jsonEncode(items));
      await p.setString(_logKey(profileId), jsonEncode(log));
    }
    return changed;
  }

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
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode(list.map((f) => f.toJson()).toList()));
    final log = await logFor(Profiles.instance.current.value.id);
    log[item.id] = [DateTime.now().millisecondsSinceEpoch, !had];
    await p.setString(_logKey(Profiles.instance.current.value.id), jsonEncode(log));
    SyncService.instance.pushSoon();
    return !had;
  }
}
