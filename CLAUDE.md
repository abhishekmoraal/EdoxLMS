# EDOXLMS (EDOX Library)

A library-management SaaS built with Flutter (Android, iOS, Web), Supabase and Riverpod.
The product spec is `EdoxLMS.pdf`, kept by the owner outside the repo.

## Architecture: feature-first

```
lib/
  main.dart            # loads prefs, initializes Supabase, runs the app
  app/                 # app widget, router (go_router), route paths
  core/                # app-wide pieces: config, theme, storage, utils
  shared/widgets/      # reusable widgets used by several features
  features/<feature>/
    presentation/      # screens, widgets, UI-only providers
    domain/            # models / entities and business rules (pure Dart)
    data/              # Supabase repositories, DTOs, data providers
```

Rules:
- Each feature owns its code. A feature must not import another feature's `data/`
  layer. If two features need the same thing, move it to `core/` or `shared/`.
- Screens never call Supabase directly. They go through a repository in `data/`,
  exposed with a Riverpod provider.
- Only add `domain/` or `data/` folders when a feature needs them.
- Riverpod 3: use `Notifier` / `AsyncNotifier` with `NotifierProvider`, not the legacy `StateProvider`.
- Staff permissions must be enforced in Supabase RLS, not only in the UI.
- Every delete asks for confirmation. Money is shown with `formatRupees`. Dates and times are
  India time (`toIndiaTime` / `nowInIndia` in `core/utils/formatters.dart`).

## Commands

- Run: `flutter run -d chrome --dart-define-from-file=env.json`
- `env.json` (git-ignored) holds `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY`; the template is `env.example.json`.
- Check: `flutter analyze` and `flutter test`
- Supabase project: EdoxLibrary (`nfawukwnuirgnpdldmuk`)
