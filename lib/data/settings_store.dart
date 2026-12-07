import 'package:shared_preferences/shared_preferences.dart';

/// Personal settings saved only on this device.
class SettingsStore {
  SettingsStore._();
  static final SettingsStore instance = SettingsStore._();
  static const _torboxKey = 'torbox_api_key';

  String? _cachedKey;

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
}
