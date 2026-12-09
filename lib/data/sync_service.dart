import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import 'favorites_store.dart';
import 'profiles.dart';
import 'progress_store.dart';
import 'smart_store.dart';
import 'settings_store.dart';
import '../api/translate.dart';
import '../api/ratings.dart';

/// Keeps profiles, progress ("where I stopped"), My List and learned choices
/// the same on every device that uses the same sync code.
class SyncService {
  SyncService._();
  static final SyncService instance = SyncService._();

  bool get available => AppConfig.supabaseUrl.isNotEmpty && AppConfig.supabaseKey.isNotEmpty;

  final status = ValueNotifier<String?>(null);
  final changed = ValueNotifier<int>(0); // bumps when another device brought news
  Timer? _debounce, _periodic;
  bool _busy = false;

  /// Every copy of the app is yours, so all of them share one built-in code.
  Future<String?> code() async => AppConfig.ownSyncCode.isNotEmpty
      ? AppConfig.ownSyncCode
      : (await SharedPreferences.getInstance()).getString('sync_code');

  /// Devices that were linked with a typed code before: bring that data over
  /// once, then forget the old code.
  Future<void> _migrateOldCode() async {
    final p = await SharedPreferences.getInstance();
    final old = p.getString('sync_code');
    if (AppConfig.ownSyncCode.isEmpty || old == null || old == AppConfig.ownSyncCode) return;
    try {
      final remote = await _pull(old);
      if (remote != null) {
        await _merge(remote);
        changed.value++;
      }
      await p.remove('sync_code');
      _dirty = true;
    } catch (_) {}
  }

  Future<void> setCode(String? c) async {
    final p = await SharedPreferences.getInstance();
    final v = c?.trim().toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '') ?? '';
    v.isEmpty ? await p.remove('sync_code') : await p.setString('sync_code', v);
  }

  static String newCode() {
    const chars = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
    final r = Random.secure();
    return List.generate(8, (_) => chars[r.nextInt(chars.length)]).join();
  }

  Map<String, String> get _headers => {
        'apikey': AppConfig.supabaseKey,
        if (AppConfig.supabaseKey.startsWith('eyJ')) 'Authorization': 'Bearer ${AppConfig.supabaseKey}',
        'Content-Type': 'application/json',
      };

  Future<Map?> _pull(String code) async {
    final r = await http
        .post(Uri.parse('${AppConfig.supabaseUrl}/rest/v1/rpc/wtv_get'),
            headers: _headers, body: jsonEncode({'p_code': code}))
        .timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) throw 'HTTP ${r.statusCode}';
    final j = jsonDecode(utf8.decode(r.bodyBytes));
    return j is Map ? j : null;
  }

  Future<void> _push(String code, Map data) async {
    final r = await http
        .post(Uri.parse('${AppConfig.supabaseUrl}/rest/v1/rpc/wtv_put'),
            headers: _headers, body: jsonEncode({'p_code': code, 'p_data': data}))
        .timeout(const Duration(seconds: 15));
    if (r.statusCode >= 300) throw 'HTTP ${r.statusCode}';
  }

  Future<Map<String, dynamic>> _snapshot() async {
    final perProfile = <String, dynamic>{};
    for (final pr in Profiles.instance.list) {
      perProfile[pr.id] = {
        'progress': await ProgressStore.instance.rawFor(pr.id),
        'favorites': await FavoritesStore.instance.rawFor(pr.id),
        'favLog': await FavoritesStore.instance.logFor(pr.id),
      };
    }
    return {
      'v': 1,
      'profiles': Profiles.instance.list.map((e) => e.toJson()).toList(),
      'profilesUpdated': await Profiles.instance.updatedAt(),
      'data': perProfile,
      'settings': await SettingsStore.instance.syncSnapshot(),
      'series': SmartStore.instance.seriesSnapshot,
      'health': SmartStore.instance.healthSnapshot,
    };
  }

  Future<bool> _merge(Map remote) async {
    var news = false;
    final profs = ((remote['profiles'] as List?) ?? const []).whereType<Map>().map(Profile.fromJson).toList();
    final before = Profiles.instance.list.length;
    await Profiles.instance.mergeFrom(profs, (remote['profilesUpdated'] as num?)?.toInt() ?? 0);
    if (Profiles.instance.list.length != before) news = true;
    final data = (remote['data'] as Map?) ?? const {};
    for (final pr in Profiles.instance.list) {
      final d = data[pr.id];
      if (d is! Map) continue;
      if (await ProgressStore.instance.mergeFor(pr.id, (d['progress'] as Map?) ?? const {})) news = true;
      if (await FavoritesStore.instance
          .mergeFor(pr.id, (d['favorites'] as List?) ?? const [], (d['favLog'] as Map?) ?? const {})) {
        news = true;
      }
    }
    await SmartStore.instance.merge(remote['series'] as Map?, remote['health'] as Map?);
    if (await SettingsStore.instance.mergeSync(remote['settings'] as Map?)) {
      Translate.instance.reset();
      RatingsService.instance.reset();
      news = true;
    }
    return news;
  }

  /// Pull, merge, push. Safe to call any time.
  bool _dirty = true; // local changes not yet sent
  AppLifecycleListener? _life;

  /// Pull, merge, push (push only when this device has something new).
  Future<bool> syncNow() async {
    if (!available || _busy) return false;
    final c = await code();
    if (c == null) return false;
    _busy = true;
    try {
      final remote = await _pull(c);
      final news = remote != null && await _merge(remote);
      if (_dirty || remote == null) {
        _dirty = false;
        await _push(c, await _snapshot());
      }
      status.value = 'آخر مزامنة: ${_clock()}';
      if (news) changed.value++;
      return true;
    } catch (e) {
      status.value = 'تعذّرت المزامنة ($e)';
      return false;
    } finally {
      _busy = false;
    }
  }

  /// Something changed here (progress, list…): send it shortly.
  void pushSoon({Duration after = const Duration(seconds: 20)}) {
    _dirty = true;
    _debounce?.cancel();
    _debounce = Timer(after, syncNow);
  }

  /// Send right away (e.g. you stopped watching).
  Future<void> pushNow() async {
    _dirty = true;
    _debounce?.cancel();
    await syncNow();
  }

  void _loop(bool on) {
    _periodic?.cancel();
    if (on) _periodic = Timer.periodic(const Duration(seconds: 20), (_) => syncNow());
  }

  /// Near-live: checks every 20 s while the app is open, and the moment it
  /// comes back to the screen — so stopping on the TV shows up on the iPhone.
  void start() {
    if (!available) return;
    _migrateOldCode().whenComplete(syncNow);
    _loop(true);
    _life ??= AppLifecycleListener(
      onResume: () {
        syncNow();
        _loop(true);
      },
      onPause: () {
        _loop(false);
        if (_dirty) syncNow();
      },
    );
  }
}

String _clock() {
  final d = DateTime.now();
  return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}
