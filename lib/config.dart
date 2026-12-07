/// Built-in data sources. No third-party add-ons: catalogs and metadata come
/// from Cinemeta's public API, and playable links come straight from TorBox.
class AppConfig {
  static const String cinemeta = 'https://v3-cinemeta.strem.io/manifest.json';

  static List<String> get addonUrls => const [cinemeta];
}
