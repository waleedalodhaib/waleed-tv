import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:ota_update/ota_update.dart';

/// Checks GitHub Releases for a newer build. On Android it downloads and
/// opens the installer; on iPhone it can only tell the user.
class Updater {
  static const repo = 'waleedalodhaib/waleed-tv';
  static const currentBuild = int.fromEnvironment('BUILD_NUMBER', defaultValue: 0);
  static const apkUrl = 'https://github.com/$repo/releases/latest/download/WaleedTV.apk';

  /// Returns the newer build number, or null when up to date / unknown.
  static Future<int?> newerBuild() async {
    try {
      final r = await http
          .get(Uri.parse('https://api.github.com/repos/$repo/releases/latest'))
          .timeout(const Duration(seconds: 10));
      if (r.statusCode != 200) return null;
      final tag = '${(jsonDecode(r.body) as Map)['tag_name'] ?? ''}';
      final n = int.tryParse(tag.replaceAll(RegExp(r'[^0-9]'), ''));
      if (n == null || currentBuild == 0) return null;
      return n > currentBuild ? n : null;
    } catch (_) {
      return null;
    }
  }

  static bool get canSelfInstall => Platform.isAndroid;

  /// Android: download + open the system installer. Emits progress 0..100.
  static Stream<int> installAndroid() async* {
    await for (final e in OtaUpdate().execute(apkUrl, destinationFilename: 'WaleedTV.apk')) {
      if (e.status == OtaStatus.DOWNLOADING) {
        yield int.tryParse(e.value ?? '') ?? 0;
      } else if (e.status == OtaStatus.INSTALLING) {
        yield 100;
      } else if (e.status.toString().contains('ERROR')) {
        throw Exception(e.value ?? 'update failed');
      }
    }
  }
}
