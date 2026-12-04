# Assets

Every file here has a named field in `XAssets` (`lib/utils/assets/app_assets.dart`). Screens use only those
fields, so a file is changed in one place.

| Folder | What | Fields |
|---|---|---|
| `lottie/` | Lottie animations (`.json`) | `lottieLoading`, `lottieSuccess`, `lottieError`, `lottieEmpty`, `lottieEmailSent`, `lottieOnboarding` |
| `icons/` | Small icons (`.png`) | `googleIcon`, `appleIcon` |
| `images/` | Logo and app icon (`.png`) | `logo`, `appIcon`, `appIconForeground` |

The files in the repository are **placeholders** (simple shapes in the app's green). Replace them with the real ones.

## Replace a file (same name)

Drop the new file over the old one, for example a real `assets/lottie/success.json` from LottieFiles. Nothing else
changes. Then run the app (a hot restart is enough).

## Add a new file

1. Put it in the right folder, e.g. `assets/lottie/celebration.json`.
2. Add a field in `XAssets`: `static const String lottieCelebration = 'assets/lottie/celebration.json';` and add
   it to `XAssets.all`.
3. Use it: `XAnimation(XAssets.lottieCelebration)` for Lottie, `XAssetIcon(XAssets.myIcon)` or
   `Image.asset(XAssets.myImage)` for images. Never write the path in a screen.

The folders are already registered in `pubspec.yaml`, so new files in them need no pubspec change.
A test (`test/assets_test.dart`) fails if a field points to a missing file.

## Logo, app icon and splash

- `images/edox_logo.png` — the logo on the start, sign-in and sign-up screens, app bars and the splash screen
  (square, transparent corners, 512 x 512 or larger).
- `images/app_icon.png` — the app icon source: 1024 x 1024, **no transparency** (iOS rounds the corners).
- `images/app_icon_foreground.png` — Android adaptive icon and Android 12 splash: 1024 x 1024, transparent, logo
  inside the middle 60 % (Android cuts the edges).

After replacing them, run:

```
dart run flutter_launcher_icons
dart run flutter_native_splash:create
```

These update the Android, iOS and web icons and splash screens. The colours are set in `pubspec.yaml`
(`flutter_launcher_icons` and `flutter_native_splash`).

## Google and Apple icons

`icons/google.png` is a drawn placeholder "G". For a store release, use Google's official "G" logo from the
Google Sign-In branding guidelines (https://developers.google.com/identity/branding-guidelines), and Apple's logo
from Apple's Sign in with Apple guidelines if an Apple button is added.

## Placeholder generators

`tool/make_placeholder_lottie.py` and `tool/make_placeholder_images_test.dart` drew the placeholders. Running them
again **overwrites** the files in `lottie/`, `icons/` and `images/`, so do not run them after adding real files.
