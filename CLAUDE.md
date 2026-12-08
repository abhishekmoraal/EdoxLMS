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
  app.dart                  # App: MaterialApp.router, themes, router, session guard (device limit)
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
  functions/                # send-whatsapp-otp (auth hook), verify_otp, create_order, verify_payment,
                            # razorpay-webhook (applies payments), create_web_handoff, redeem_web_handoff,
                            # cancel_plan_change, signup_email (old email sign-up), phone_auth (mobile login: sign
                            # up, OTP via MSG91, OTP sign in / reset, move old email accounts), send_push (FCM),
                            # biometric_adms (eSSL / ZKTeco machines, via tools/adms-relay),
                            # member_lookup, attendance_scan, member_announcements, member_attendance_history
                            # (EDOX member app, x-edox-api-key; members matched by `mobile` or `email`)
  tests/                    # SQL tests: select edox_tests.run_subscription_tests();
```

Features: authentication (mobile number + password, optional OTP, old email / Google login and move to mobile, reset /
change password, roles, role picker), app_control (Administration settings: maintenance,
force update, payment modes, support contact), library (libraries, staff, onboarding, switcher), dashboard (home, notifications),
members, seats (shifts, seats, lockers), messaging (reminders, announcements), insights, expenses,
subscription (plans, extra seats, upgrades, Razorpay checkout, payment status, web payment page, reactivate), personalization (settings, profile, team, subscription, bin, support),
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
- Subscriptions: `library_subscriptions` is the truth (plan, end date, included + extra seats); a trigger copies it
  to `libraries` (access_until, seat_limit). Prices come only from `price_subscription` on the server; only the
  Razorpay webhook applies a paid order. The seat limit is a trigger on `seats`.
- Shifts: 7 fixed types per library (`shifts`), members hold one row per shift in `member_shifts` (seat + own dates).
  The overlap rule lives in `XHelperFunctions.slotsOverlap` / `ShiftRules` and the same SQL in the database;
  keep both in sync.
- Assets: every path is a field of `XAssets` (`lib/utils/assets/app_assets.dart`); never write `'assets/...'` in a
  screen (a test checks). Use `XLogo`, `XAssetIcon` and `XAnimation` (Lottie). Files and how to replace them:
  `assets/README.md`. App icon / splash: `dart run flutter_launcher_icons`, `dart run flutter_native_splash:create`.
- Sign-in: mobile number + password. Each ID is a Supabase email account with a made-up email
  `91XXXXXXXXXX@phone.edoxlms.app` (`AuthenticationRepository.phoneLoginEmail`), created confirmed by the `phone_auth`
  Edge Function; `profiles.login_mobile` (unique) is set only by `handle_auth_user` from that email. Administration >
  Settings > Login: `auth_otp_signup` / `auth_otp_signin` (default off; `AppConfig.otpOnSignUp` / `otpOnSignIn`).
  OTPs: `phone_auth` + `phone_otps` / `phone_otp_issue|verify|finish|release` (6 digits, 5 min, 30 s resend, 5 an
  hour, 5 attempts; MSG91 secrets). While sign-in OTP is on, `edox_access_token_hook` refuses plain password sign-ins
  of phone IDs (`OTP_REQUIRED`) and `phone_auth sign_in` mints the session. Forgot password = OTP reset, or the
  support contact when OTP is off / not set up (`otpResetAvailableProvider`). Old email / Google accounts: "Old
  account? Login with email" (`EmailLoginScreen`, `/login/email`), then `roles.needsPhoneLogin` → `MoveToMobileScreen`
  (`phone_auth migrate`, same user id, `link_phone_login`). `auth_show_google` now only affects the email screen.
  Every auth link returns to `edoxlibrary://login-callback` (mobile) or the website (web).
  Tests: `select edox_tests.run_phone_login_tests();`, `test/phone_login_test.dart`.
- Members: mobile is required and unique per library (`members_mobile_unique`); email is optional (unique when given).
  The Member App matches members by mobile (`memberships_for_mobile`, `p_mobile` on `record_qr_attendance` /
  `member_attendance_history`).
- Plan dates: `admin_set_plan_dates` (extend or reduce, logged, owner notified); UI `XPlanDatesSheet`.
- Plan offers: `plan_offers` (offer price per period, start / end, target, notify). Only `price_subscription` applies
  them (`active_offer_for` + `offer_targets_library`); orders store `offer_id`, `normal_plan_price`, `plan_price`.
  Admin RPCs `admin_save_offer` / `admin_remove_offer` / `admin_plan_offers` / `admin_offer_report`; library side
  `library_plan_offers` → `libraryOffersProvider`. Tests: `select edox_tests.run_offer_tests();`.
- Staff (`library_staff`): added by mobile number (`phone` = `91` + 10 digits, unique per library, no email) and
  matched by the linked account or the login mobile (`is_my_staff_row(user_id, phone)`), never by email.
  `get_my_roles()` links `user_id` on login. Administration (`platform_admins`, key `id`) is matched by mobile
  (`my_admin_id()`; old rows also by email); admin RPCs take `p_mobile` / `p_admin` (id). Hide what staff lack with `LibraryModel.canSee(permission)`;
  owner-only routes are blocked in `_staffMayOpen` (app_router.dart). Tests: `select edox_tests.run_staff_tests();`.
- Seat groups: the seat prefix (`seats.series`, 1–5 letters or digits, matched without case) is a group. Labels are
  generated: one letter `A12`, longer `Boys-12`. Numbers are unique per group (`seats_group_number_unique`).
  RPCs `add_seats` (refuses existing numbers: `SEATS_EXIST`), `rename_seat_group`, `delete_seat_group` (seats to the
  Bin). Flutter rules in `XSeatGroups` (`models/seat_group.dart`), keep them like the SQL. Seats screen = group cards,
  `SeatGroupScreen` (`/manage/seats/group/:name`) = one group's grid; the chosen shift is `seatShiftFilterProvider`.
- Members to the Bin: `delete_member` (owner or staff with `delete_members` / `StaffPermission.deleteMembers`) frees
  seats and locker and remembers them (`member_shifts.deleted_seat_id`, `members.deleted_locker_id`);
  `restore_member` (owner, within a month) gives them back only if still free. Rows are never hard-deleted.
  Because of those second foreign keys, any embed must name the key: `lockers!members_locker_id_fkey(...)`,
  `seats!member_shifts_seat_id_fkey(...)` (otherwise PostgREST refuses the query with PGRST201).
  Tests: `select edox_tests.run_seat_group_tests();`.
- Push notifications: FCM only (free Spark plan). `XNotificationGate` (Home, role picker, Administration) shows
  `XNotificationPrompt` per `NotificationPromptState` (3 days apart, max 3, never after Allow); permission via
  `notificationPermissionProvider` (permission_handler / browser API); `PushController` saves the token with
  `register_device_token`, removes it on logout, routes taps (`XPushMessage.target`). Every insert into
  `notifications` is pushed by the trigger `notifications_push` → Edge Function `send_push` (secret
  `FIREBASE_SERVICE_ACCOUNT`). `lib/firebase_options.dart` is a placeholder until `flutterfire configure`.
  Tests use `FakeNotificationPermission` / `FakePushMessaging` (test/helpers). SQL: `select edox_tests.run_push_tests();`.
- Biometric (eSSL / ZKTeco over ADMS): machines call `tools/adms-relay` (Cloudflare Worker) → Edge Function
  `biometric_adms` → `biometric_adms_hello/upload/commands/results` (service role only). Members link by
  `members.biometric_user_id` (auto next ID while a machine is on); `biometric_sync_member` queues
  `biometric_commands` (add user + saved templates / delete user) from triggers on `member_shifts` and `members`
  and the hourly `run_biometric_jobs`. Access = latest shift end + `grace_days`. Templates, commands and punches are
  private tables, not in backups. UI: `XBiometricSetup`, `XMemberBiometricCard`. Tests: `run_biometric_tests()`.
- Guest mode (signed out = Guest): the app opens on Home with the demo library (`XDemoData`, ids `demo-...`), no
  login wall. Data repositories use `dataClientProvider`: for guests a `SupabaseClient` whose HTTP layer is
  `XGuestBackend` (answers reads from the demo data, refuses every write / Edge Function with `GUEST_MODE`; nothing
  leaves the device). Sign-in and `get_app_config` keep `supabaseClientProvider`. A refusal becomes the "Create your
  account to do this" sheet (`XGuest`, `XGuestGate`; hooked into `XExceptionHandler.message`). `currentLibraryProvider`
  opens the demo library only for guests and never for signed-in users; `XGuestReset` rebuilds library data on every
  switch so demo and real data never mix. Router: guests may open library routes and /plans; after sign in the app
  returns to `guestReturnProvider`. New library data providers: add them to `XGuestReset.libraryData` and give the
  demo the rows / RPC answers they read. Tests: `test/guest_mode_test.dart` (use `guestModeProvider.overrideWithValue
  (false)` for signed-in screens).
- English only (no translations).

## Commands

- Run: `flutter run -d chrome` (Android/iOS: `flutter run`)
- Check: `flutter analyze` and `flutter test`
- Release builds need `--no-tree-shake-icons` (icon font subsetting fails on the Iconsax font), e.g.
  `flutter build web --no-tree-shake-icons`.
- Android compiles against SDK 37 (`compileSdk = 37` in android/app/build.gradle.kts), required by
  flutter_local_notifications / permission_handler; minSdk and targetSdk stay Flutter's defaults.
- Supabase project: EdoxLibrary (`nfawukwnuirgnpdldmuk`). The URL and publishable key are in
  `utils/constants/api_constants.dart` (the publishable key is safe to ship; RLS protects the data).
  New database changes: add a migration file under `supabase/migrations/` and apply the same SQL to the project.
