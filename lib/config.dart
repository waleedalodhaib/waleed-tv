/// Built-in add-ons.
///
/// The personal add-on links (they contain the TorBox key) are NOT stored in
/// the code. They are injected at build time from the GitHub secret
/// `ADDON_URLS` (comma or newline separated manifest URLs).
class AppConfig {
  static const String cinemeta = 'https://v3-cinemeta.strem.io/manifest.json';

  static const String _injected = String.fromEnvironment('ADDON_URLS');

  static List<String> get addonUrls {
    final urls = <String>[cinemeta];
    for (final raw in _injected.split(RegExp(r'[,\n\s]+'))) {
      final u = raw.trim();
      if (u.isNotEmpty && !urls.contains(u)) urls.add(u);
    }
    return urls;
  }
}
