import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';

/// Keeps the last errors and sends them to the developer's own Supabase
/// (no personal data, only the error text) so problems can be fixed remotely.
class CrashLog {
  static final _code = 'WTVLOGS_${Platform.isIOS ? 'IOS' : 'ANDROID'}';

  static Future<void> add(String error) async {
    try {
      final p = await SharedPreferences.getInstance();
      final l = (jsonDecode(p.getString('crash_log') ?? '[]') as List).cast<String>();
      final entry = '${DateTime.now().toIso8601String()} | build ${const String.fromEnvironment('BUILD_NUMBER')}\n'
          '${error.length > 3000 ? error.substring(0, 3000) : error}';
      if (l.isNotEmpty && l.first.split('\n').skip(1).join('\n') == entry.split('\n').skip(1).join('\n')) return;
      l.insert(0, entry);
      while (l.length > 15) {
        l.removeLast();
      }
      await p.setString('crash_log', jsonEncode(l));
      if (AppConfig.supabaseUrl.isEmpty) return;
      await http
          .post(Uri.parse('${AppConfig.supabaseUrl}/rest/v1/rpc/wtv_put'),
              headers: {'apikey': AppConfig.supabaseKey, 'Content-Type': 'application/json'},
              body: jsonEncode({'p_code': _code, 'p_data': {'errors': l}}))
          .timeout(const Duration(seconds: 10));
    } catch (_) {}
  }
}
