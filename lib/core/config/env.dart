/// Build-time settings, passed with `--dart-define-from-file=env.json`.
///
/// Copy `env.example.json` to `env.json` and fill in the values. `env.json`
/// is git-ignored so keys never get committed.
class Env {
  const Env._();

  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabasePublishableKey =
      String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  /// False until Supabase values are provided; the app still runs without them.
  static bool get hasSupabase =>
      supabaseUrl.isNotEmpty && supabasePublishableKey.isNotEmpty;
}
