# EDOXLMS (EDOX Library)

A library-management SaaS built with Flutter (Android, iOS, Web), Supabase, Riverpod and go_router.
The product spec is `EdoxLMS.pdf`, kept by the owner outside the repo.

## Coding style: follow NutriSafe (`C:\flutterDev\projects\nutrisafe_final`)

When unsure how to write something, look at how NutriSafe does it and copy that, with two
exceptions: use **Riverpod** instead of GetX controllers, and **go_router** instead of `Get.to`.

```
lib/
  main.dart                 # entry point: local storage, Supabase, ProviderScope
  app.dart                  # App: MaterialApp.router, themes, router
  navigation_menu.dart      # bottom navigation (side rail on wide screens)
  routes/                   # XRoutes (paths) and appRouterProvider (go_router)
  common/
    styles/                 # XSpacingStyle
    widgets/                # shared X-prefixed widgets (XAppBar, XRoundedContainer, XSectionHeading ...)
  data/repositories/<name>/ # Supabase access, one repository per area
  features/<feature>/
    controllers/            # Riverpod Notifiers / providers (e.g. ThemeController + themeControllerProvider)
    models/                 # data models
    screens/<screen>/<screen>.dart and screens/<screen>/widgets/
  utils/
    constants/              # XColors, XSizes, XTexts, XApiConstants, enums
    theme/                  # XAppTheme + custom_themes/
    helpers/                # XHelperFunctions (₹ formatting, India time, greeting)
    validators/             # XValidator
    popups/                 # XLoaders (snack bars)
    local_storage/, logging/, device/
```

Conventions:
- Utility, constant and shared-widget classes are prefixed `X` (`XColors`, `XSizes`, `XLoaders`).
  Feature widgets use an `X` prefix too (`XHomeHeader`, `XHomeQuickActions`); screens are `<Name>Screen`
  in a file without the `_screen` suffix (`home.dart` → `HomeScreen`).
- Colors come from `XColors` (NutriSafe's green palette), spacing from `XSizes`, text from `XTexts`, icons from `Iconsax`.
- Cards are `XRoundedContainer`; section titles are `XSectionHeading`; messages are `XLoaders.*SnackBar`.
- Mark sections inside `build` with `/// Comment` lines, as NutriSafe does.
- Line width is 120 (`formatter: page_width: 120` in analysis_options.yaml).
- Screens never call Supabase directly: controller → repository in `data/repositories/`.
- Staff permissions must be enforced in Supabase RLS, not only in the UI.
- Every delete asks for confirmation. Money is shown with `XHelperFunctions.formatRupees`; dates and
  times are India time (`XHelperFunctions.nowInIndia` / `toIndiaTime`).
- English only (no translations).

## Commands

- Run: `flutter run -d chrome` (Android/iOS: `flutter run`)
- Release builds need `--no-tree-shake-icons` (icon font subsetting fails on the Iconsax font), e.g.
  `flutter build web --no-tree-shake-icons`, `flutter build apk --no-tree-shake-icons`
- Check: `flutter analyze` and `flutter test`
- Supabase project: EdoxLibrary (`nfawukwnuirgnpdldmuk`). URL and publishable key are in
  `utils/constants/api_constants.dart` (the publishable key is safe to ship; RLS protects data).
