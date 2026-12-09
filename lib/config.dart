/// Built-in data sources. No third-party add-ons: catalogs and metadata come
/// from Cinemeta's public API, and playable links come straight from TorBox.
class AppConfig {
  /// Your own devices share this automatically (no code to type).
  static const ownSyncCode = String.fromEnvironment('OWN_SYNC_CODE');
  static const String cinemeta = 'https://v3-cinemeta.strem.io/manifest.json';

  /// Anime catalogs and metadata (Kitsu), used by the side menu's anime lists.
  static const String kitsu = 'https://anime-kitsu.strem.fun/manifest.json';

  /// Cross-device sync (Supabase project). Empty = sync turned off.
  static const String supabaseUrl = 'https://juffthhppswyxiyeafha.supabase.co';
  static const String supabaseKey = 'sb_publishable_tMKenBx6zOY2dnmB7XUYpA_1Ko2W9n_';

  /// Trakt app (device sign-in). Empty = Trakt hidden.
  static const String traktClientId = '78b9YAX3O1ljq8n85NDUpsDjBIeAqVmBH7_NAo40V_A';
  static const String traktClientSecret = ''; // PKCE app: no secret

  static List<String> get addonUrls => const [cinemeta, kitsu];
}
