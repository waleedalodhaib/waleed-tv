/// Built-in data sources. No third-party add-ons: catalogs and metadata come
/// from Cinemeta's public API, and playable links come straight from TorBox.
class AppConfig {
  static const String cinemeta = 'https://v3-cinemeta.strem.io/manifest.json';

  /// Anime catalogs and metadata (Kitsu), used by the side menu's anime lists.
  static const String kitsu = 'https://anime-kitsu.strem.fun/manifest.json';

  /// Cross-device sync (Supabase project). Empty = sync turned off.
  static const String supabaseUrl = '';
  static const String supabaseKey = '';

  static List<String> get addonUrls => const [cinemeta, kitsu];
}
