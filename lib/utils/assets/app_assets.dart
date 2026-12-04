/// -- Every asset path of the app in one place. Screens use these fields, never a hard-coded path.
///
/// To replace a file, drop the new file over the old one (same name) and nothing else changes. To use a different
/// file name, put the file in the right folder and change the path here. See `assets/README.md`.
class XAssets {
  XAssets._();

  /* ---------------------------- Lottie animations (assets/lottie/) ---------------------------------*/

  /// Loading (loops).
  static const String lottieLoading = 'assets/lottie/loading.json';

  /// Done (plays once).
  static const String lottieSuccess = 'assets/lottie/success.json';

  /// Something went wrong (plays once).
  static const String lottieError = 'assets/lottie/error.json';

  /// Nothing here yet (plays once).
  static const String lottieEmpty = 'assets/lottie/empty.json';

  /// "Check your email" after sign-up or "Forgot password?".
  static const String lottieEmailSent = 'assets/lottie/email_sent.json';

  /// Library setup (onboarding).
  static const String lottieOnboarding = 'assets/lottie/onboarding.json';

  /* ---------------------------- Icons (assets/icons/) ---------------------------------*/

  /// The Google "G" on "Continue with Google".
  static const String googleIcon = 'assets/icons/google.png';

  /// Apple logo for a future "Continue with Apple" button.
  static const String appleIcon = 'assets/icons/apple.png';

  /* ---------------------------- Images and logos (assets/images/) ---------------------------------*/

  /// EDOX Library logo (start, Sign in, Create your ID, app bars).
  static const String logo = 'assets/images/edox_logo.png';

  /// App icon source for flutter_launcher_icons (1024 x 1024, no transparency).
  static const String appIcon = 'assets/images/app_icon.png';

  /// Android adaptive icon and Android 12 splash foreground (1024 x 1024, transparent, logo in the middle 60 %).
  static const String appIconForeground = 'assets/images/app_icon_foreground.png';

  /// Every path above (a test checks that each file exists and is bundled).
  static const List<String> all = [
    lottieLoading,
    lottieSuccess,
    lottieError,
    lottieEmpty,
    lottieEmailSent,
    lottieOnboarding,
    googleIcon,
    appleIcon,
    logo,
    appIcon,
    appIconForeground,
  ];
}
