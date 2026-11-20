/// -- Backend constants.
/// Only the Supabase URL and the PUBLISHABLE key belong here.
/// Never put the service-role key, MSG91 or Razorpay secrets inside the Flutter app.
class XApiConstants {
  XApiConstants._();

  /// The "EdoxLibrary" Supabase project. The publishable key is meant to be shipped in the app;
  /// Row Level Security protects the data. (Both can be overridden with --dart-define.)
  static const String supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://nfawukwnuirgnpdldmuk.supabase.co',
  );
  static const String supabasePublishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
    defaultValue: 'sb_publishable_vPe4C9ODDprOj1_c4cfatw_BfrFk82I',
  );
}
