# EDOXLMS (EDOX Library)

A library-management SaaS built with Flutter (Android, iOS, Web), Supabase, Riverpod and go_router.
The product spec is `EdoxLMS.pdf`, kept by the owner outside the repo. Setup and go-live steps are in
`docs/SETUP.md`.

## Coding style: follow NutriSafe (`C:\flutterDev\projects\nutrisafe_final`)

When unsure how to write something, look at how NutriSafe does it and copy that, with two exceptions:
use **Riverpod** instead of GetX controllers, and **go_router** instead of `Get.to`.

```
lib/
  main.dart                 # entry point: local storage, Supabase, ProviderScope
  app.dart                  # App: MaterialApp.router, themes, router, session guard (max 3 devices)
  navigation_menu.dart      # bottom navigation (side rail on wide screens), read-only banner
  routes/                   # XRoutes (paths) and appRouterProvider (go_router + redirect rules)
  common/
    styles/                 # XSpacingStyle
    widgets/                # shared X-prefixed widgets (XAppBar, XRoundedContainer, XAsyncView, XAsyncButton,
                            # XDialogs (confirm before delete), XBarChart, XDateField ...)
  data/repositories/<area>/ # Supabase access, one repository per area (+ provider)
  features/<feature>/
    controllers/            # Riverpod providers and controllers (e.g. memberControllerProvider)
    models/                 # data models (fromJson)
    screens/<screen>/<screen>.dart and screens/<screen>/widgets/
  utils/
    constants/              # XColors, XSizes, XTexts, XApiConstants, enums (StaffPermission ...)
    theme/                  # XAppTheme + custom_themes/
    helpers/                # XHelperFunctions (₹, India time, slots overlap), XExportHelper (CSV), XLauncher
    validators/ exceptions/ popups/ local_storage/ logging/ device/
supabase/
  migrations/               # schema, RLS, functions, cron jobs (applied to the EdoxLibrary project)
  functions/                # send-whatsapp-otp (auth hook), create-payment-link, razorpay-webhook
```

Features: authentication, library (libraries, staff, onboarding, switcher), dashboard (home, notifications),
members, seats (shifts, seats, lockers), messaging (reminders, announcements), insights, expenses,
subscription (plans, reactivate), personalization (settings, profile, team, subscription, bin, support),
administration (platform owner app).

Conventions:
- Utility, constant and shared-widget classes are prefixed `X`. Feature widgets use the `X` prefix too
  (`XHomeHeader`). Screens are `<Name>Screen`, in a file without the `_screen` suffix (`home.dart`).
- Colors come from `XColors` (NutriSafe's green palette), spacing from `XSizes`, text from `XTexts`, and
  icons from `Iconsax`.
- Mark sections inside `build` with `/// Comment` lines, as NutriSafe does. Line width is 120.
- Screens never call Supabase directly. They go controller → repository.
- **Security lives in the database:** RLS policies plus the `security definer` RPCs in
  `supabase/migrations` check every staff permission, the active subscription, and Administration access.
  The app's `LibraryModel.can()` only hides buttons. Any new write must be protected in SQL too.
- Every delete asks first, with `XDialogs.confirm`. Money is shown with `XHelperFunctions.formatRupees`.
  Dates and times are India time (`nowInIndia`, `todayInIndia`, `toIndiaTime`).
- Shifts: 7 fixed types per library (`shifts`), members hold one row per shift in `member_shifts` (seat + own dates).
  The overlap rule lives in `XHelperFunctions.slotsOverlap` / `ShiftRules` and the same SQL in the database;
  keep both in sync.
- English only (no translations).

## Commands

- Run: `flutter run -d chrome` (Android/iOS: `flutter run`)
- Check: `flutter analyze` and `flutter test`
- Release builds need `--no-tree-shake-icons` (icon font subsetting fails on the Iconsax font), e.g.
  `flutter build web --no-tree-shake-icons`.
- Supabase project: EdoxLibrary (`nfawukwnuirgnpdldmuk`). The URL and publishable key are in
  `utils/constants/api_constants.dart` (the publishable key is safe to ship; RLS protects the data).
  New database changes: add a migration file under `supabase/migrations/` and apply the same SQL to the project.
