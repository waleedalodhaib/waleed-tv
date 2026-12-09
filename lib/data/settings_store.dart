import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

/// Personal settings saved only on this device.
class SettingsStore {
  SettingsStore._();
  static final SettingsStore instance = SettingsStore._();
  static const _torboxKey = 'torbox_api_key';

  String? _cachedKey;

  /// Keys and links that follow you to every device through sync
  /// (the user agreed to keep them in his own Supabase, behind his sync code).
  static const syncedKeys = [
    'torbox_api_key', 'mdblist_api_key', 'subdl_api_key', 'tmdb_api_key', 'gemini_api_key',
    'subsync_link', 'm3u_link', 'user_addons',
  ];

  Future<Map<String, String>> syncSnapshot() async {
    final p = await SharedPreferences.getInstance();
    return {
      for (final k in syncedKeys)
        if ((p.getString(k) ?? '').trim().isNotEmpty) k: p.getString(k)!.trim(),
    };
  }

  /// Fills settings this device doesn't have yet. Returns true if anything changed.
  Future<bool> mergeSync(Map? remote) async {
    if (remote == null) return false;
    final p = await SharedPreferences.getInstance();
    var changed = false;
    for (final k in syncedKeys) {
      final v = '${remote[k] ?? ''}'.trim();
      if (v.isEmpty || (p.getString(k) ?? '').trim().isNotEmpty) continue;
      await p.setString(k, v);
      changed = true;
    }
    if (changed) _cachedKey = null;
    return changed;
  }

  Future<String?> torboxKey() async {
    if (_cachedKey != null) return _cachedKey;
    final p = await SharedPreferences.getInstance();
    final k = p.getString(_torboxKey);
    _cachedKey = (k == null || k.trim().isEmpty) ? null : k.trim();
    return _cachedKey;
  }

  Future<void> setTorboxKey(String? key) async {
    final p = await SharedPreferences.getInstance();
    final k = key?.trim() ?? '';
    if (k.isEmpty) {
      await p.remove(_torboxKey);
      _cachedKey = null;
    } else {
      await p.setString(_torboxKey, k);
      _cachedKey = k;
    }
  }

  // ---- Playback preferences ----
  static const _quality = 'pref_quality'; // 4 = 4K, 3 = 1080p, 2 = 720p, 0 = any
  static const _autoplay = 'pref_autoplay';
  static const _autonext = 'pref_autonext';

  Future<int> quality() async => (await SharedPreferences.getInstance()).getInt(_quality) ?? 3;
  Future<void> setQuality(int v) async =>
      (await SharedPreferences.getInstance()).setInt(_quality, v);

  Future<bool> autoplay() async =>
      (await SharedPreferences.getInstance()).getBool(_autoplay) ?? true;
  Future<void> setAutoplay(bool v) async =>
      (await SharedPreferences.getInstance()).setBool(_autoplay, v);

  Future<bool> autoNext() async =>
      (await SharedPreferences.getInstance()).getBool(_autonext) ?? true;
  Future<void> setAutoNext(bool v) async =>
      (await SharedPreferences.getInstance()).setBool(_autonext, v);

  // Subtitle look
  Future<double> subSize() async => (await SharedPreferences.getInstance()).getDouble('sub_size') ?? 44;
  Future<void> setSubSize(double v) async => (await SharedPreferences.getInstance()).setDouble('sub_size', v);
  Future<int> subColor() async => (await SharedPreferences.getInstance()).getInt('sub_color') ?? 0xFFFFFFFF;
  Future<void> setSubColor(int v) async => (await SharedPreferences.getInstance()).setInt('sub_color', v);
  Future<bool> subBackground() async => (await SharedPreferences.getInstance()).getBool('sub_bg') ?? false;
  Future<void> setSubBackground(bool v) async => (await SharedPreferences.getInstance()).setBool('sub_bg', v);

  /// Sound vs picture correction for this device (seconds, + = sound later).
  /// Playback engine on Android: 'exo' (default) or 'mpv'.
  Future<String> engine() async => (await SharedPreferences.getInstance()).getString('engine') ?? 'exo';
  Future<void> setEngine(String v) async => (await SharedPreferences.getInstance()).setString('engine', v);

  Future<double> audioDelay() async =>
      (await SharedPreferences.getInstance()).getDouble('audio_delay') ?? 0;
  Future<void> setAudioDelay(double v) async =>
      (await SharedPreferences.getInstance()).setDouble('audio_delay', v);

  Future<bool> heroTrailers() async =>
      (await SharedPreferences.getInstance()).getBool('pref_hero_trailers') ?? !Platform.isIOS;
  Future<void> setHeroTrailers(bool v) async =>
      (await SharedPreferences.getInstance()).setBool('pref_hero_trailers', v);

  static const _audio = 'pref_audio_lang'; // eng / ara / jpn / kor / file
  Future<String> audioLang() async =>
      (await SharedPreferences.getInstance()).getString(_audio) ?? 'orig';
  Future<void> setAudioLang(String v) async =>
      (await SharedPreferences.getInstance()).setString(_audio, v);

  static const _mdblist = 'mdblist_api_key';
  Future<String?> mdblistKey() async {
    final k = (await SharedPreferences.getInstance()).getString(_mdblist)?.trim();
    return (k == null || k.isEmpty) ? null : k;
  }

  Future<void> setMdblistKey(String? v) async {
    final p = await SharedPreferences.getInstance();
    if (v == null || v.trim().isEmpty) {
      await p.remove(_mdblist);
    } else {
      await p.setString(_mdblist, v.trim());
    }
  }

  static const _subdl = 'subdl_api_key';
  Future<String?> subdlKey() async {
    final k = (await SharedPreferences.getInstance()).getString(_subdl)?.trim();
    return (k == null || k.isEmpty) ? null : k;
  }

  Future<void> setSubdlKey(String? v) async {
    final p = await SharedPreferences.getInstance();
    if (v == null || v.trim().isEmpty) {
      await p.remove(_subdl);
    } else {
      await p.setString(_subdl, v.trim());
    }
  }

  static const _arabicDesc = 'pref_arabic_desc';
  Future<bool> arabicDescriptions() async =>
      (await SharedPreferences.getInstance()).getBool(_arabicDesc) ?? true;
  Future<void> setArabicDescriptions(bool v) async =>
      (await SharedPreferences.getInstance()).setBool(_arabicDesc, v);

  Future<String?> _str(String k) async {
    final v = (await SharedPreferences.getInstance()).getString(k)?.trim();
    return (v == null || v.isEmpty) ? null : v;
  }

  Future<void> _setStr(String k, String? v) async {
    final p = await SharedPreferences.getInstance();
    if (v == null || v.trim().isEmpty) {
      await p.remove(k);
    } else {
      await p.setString(k, v.trim());
    }
  }

  Future<String?> tmdbKey() => _str('tmdb_api_key');
  Future<void> setTmdbKey(String? v) => _setStr('tmdb_api_key', v);
  Future<String?> geminiKey() => _str('gemini_api_key');
  Future<void> setGeminiKey(String? v) => _setStr('gemini_api_key', v);

  Future<String?> subSyncLink() => _str('subsync_link');
  Future<String?> m3uLink() => _str('m3u_link');

  /// Add-on links the user added (manifest URLs), like Stremio / VortX.
  Future<List<String>> userAddons() async {
    final raw = await _str('user_addons');
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List).map((e) => '$e').toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> setUserAddons(List<String> urls) =>
      _setStr('user_addons', urls.isEmpty ? null : jsonEncode(urls));
  Future<void> setM3uLink(String? v) => _setStr('m3u_link', v);
  Future<void> setSubSyncLink(String? v) => _setStr('subsync_link', v);
}
