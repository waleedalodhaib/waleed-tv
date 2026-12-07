import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../data/settings_store.dart';

/// Arabic descriptions: English text is translated once and cached on the device.
class Translate {
  Translate._();
  static final Translate instance = Translate._();
  static const _prefKey = 'translations_ar_v1';

  final _mem = <String, Future<String>>{};
  Map<String, String>? _disk;

  Future<String> toArabic(String? text) {
    final t = (text ?? '').trim();
    if (t.isEmpty) return Future.value('');
    if (RegExp(r'[؀-ۿ]').hasMatch(t)) return Future.value(t);
    return _mem.putIfAbsent(t, () => _translate(t));
  }

  static String _fnv(String s) {
    var h = 0x811c9dc5;
    for (final c in s.codeUnits) {
      h ^= c;
      h = (h * 0x01000193) & 0xFFFFFFFF;
    }
    return '${h.toRadixString(16)}_${s.length}';
  }

  Future<String> _translate(String t) async {
    if (!await SettingsStore.instance.arabicDescriptions()) return t;
    final p = await SharedPreferences.getInstance();
    _disk ??= Map<String, String>.from(jsonDecode(p.getString(_prefKey) ?? '{}') as Map);
    final key = _fnv(t);
    final hit = _disk![key];
    if (hit != null) return hit;
    try {
      final uri = Uri.parse('https://translate.googleapis.com/translate_a/single').replace(
          queryParameters: {'client': 'gtx', 'sl': 'auto', 'tl': 'ar', 'dt': 't', 'q': t});
      final r = await http.get(uri).timeout(const Duration(seconds: 10));
      if (r.statusCode != 200) return t;
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      final parts = (j is List && j.isNotEmpty && j[0] is List) ? j[0] as List : const [];
      final out = parts.whereType<List>().map((x) => '${x.isNotEmpty ? x[0] : ''}').join();
      if (out.trim().isEmpty) return t;
      _disk![key] = out;
      if (_disk!.length > 1500) _disk!.remove(_disk!.keys.first);
      await p.setString(_prefKey, jsonEncode(_disk));
      return out;
    } catch (_) {
      return t;
    }
  }
}
