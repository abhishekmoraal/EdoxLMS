# EDOX Library – setup and go-live checklist

The app, the database and the server functions are built. They are already deployed to the Supabase project
**EdoxLibrary** (`nfawukwnuirgnpdldmuk`). A few settings can only be made in the dashboards (Supabase, Google Cloud, Razorpay).
Logo, app icon, Lottie animations and icons: see `assets/README.md`.

## 1. Sign-in: mobile number + password

**Sign in** = mobile number (+91, 10 digits) + password. **Create your ID** = name, mobile number, password (8+
characters with upper and lower case letters and a number) and confirm password. Behind the scenes each ID is a
Supabase email + password account whose email is made up from the number (`91XXXXXXXXXX@phone.edoxlms.app`); it is
created already confirmed by the `phone_auth` Edge Function, so no email is ever sent. The real number is stored on
the profile (`profiles.login_mobile`, unique, set only by the database from the login). Email and Google are no
longer on Sign in or Create your ID (the code is kept).

**Administration > Settings > Login** (both default **off**; saved after a confirmation; logged):

- **Require OTP on sign up** — Create your ID shows an OTP field after the mobile number.
- **Require OTP on sign in** — Sign in needs the password **and** an OTP. The access token hook refuses plain
  password sign-ins of phone IDs while this is on, so the OTP cannot be skipped.

OTP rules (`phone_auth` + `public.phone_otp_*`): 6 digits, valid 5 minutes, a new one after 30 seconds, at most 5
an hour per number, 5 wrong attempts and the code is dead. Only an HMAC of the code is stored. A switch can only be
turned on once OTPs can be sent (the app checks first).

**OTP provider (MSG91, Supabase > Edge Functions > Secrets; never in the app):** `MSG91_AUTHKEY`, and either
WhatsApp — `MSG91_INTEGRATED_NUMBER`, `MSG91_TEMPLATE_NAME` (OTP = body variable 1), optional
`MSG91_TEMPLATE_NAMESPACE`, `MSG91_LANGUAGE` (default `en`), `MSG91_TEMPLATE_HAS_BUTTON` (`true` when the template
has a copy-code button) — or SMS — `MSG91_SMS_TEMPLATE_ID` (an approved OTP template). WhatsApp is used when both
are set.

**Forgot password?** With an OTP switch on and MSG91 set up: mobile number, OTP, new password (then signed in).
Otherwise it shows the support WhatsApp / email from Administration > Settings > Support.

**Old email / Google accounts:** Sign in has a small **"Old account? Login with email"** link (email + password, its
email reset link, and Google while "Show Google Sign-In" is on). After that sign-in the app opens **Move to mobile
login** before anything else: mobile number (filled from the profile), OTP (while an OTP switch is on) and a new
password. The same account is kept (same id), so every library, role, payment and log stays; only the login changes.
An Administration row with that email gets the mobile number too. A number can belong to one ID only.

**With both OTP switches off, numbers are not verified:** anyone can create an ID with a number that is not
registered yet, and would get the staff or Administration access added for that number. Turn **Require OTP on sign
up** on once MSG91 is set up.

**Administration > Settings > Authentication** (only for old email accounts now):

- **Require email verification on sign up** — not used by the app any more (email sign-up is gone); kept for older
  app versions.
- **Show Google Sign-In** (default off) — shows "Continue with Google" on "Login with email". Off: the server refuses
  Google sign-ins (access token hook, step 9).

All links (Google, verification, password reset) return to the app through one address:
`edoxlibrary://login-callback` on Android / iOS (already in AndroidManifest.xml and Info.plist) and the website
itself on the web.

**Email + password (Supabase dashboard)** — mobile IDs use the Email provider too

1. **Authentication > Sign In / Providers > Email:** keep **Enable Email provider** on and **Confirm email ON**
   (phone IDs are created already confirmed by `phone_auth`, so this only affects old-style email sign-ups). Set **Minimum password length** to `8` and **Password requirements** to "Lowercase, uppercase
   letters and digits". Keep **Secure email change** on.
2. **Authentication > URL Configuration:** **Site URL** = your website address (or `http://localhost:8080` while
   testing). **Redirect URLs:** add `edoxlibrary://login-callback`, `http://localhost:8080/**` and your website
   address followed by `/**`.
3. **Authentication > Emails > SMTP Settings:** turn on **custom SMTP** (e.g. Resend, Brevo, Amazon SES, Zoho).
   Supabase's built-in email sends only a few emails an hour and only to your team's addresses, so real users would
   not get verification or password reset links without it.
4. **Authentication > Emails > Templates** (keep `{{ .ConfirmationURL }}`; the text can be changed):
   - *Confirm signup* — subject `Verify your email for EDOX Library`; body: "Tap the button to verify your email and
     finish your EDOX Library ID." with a link to `{{ .ConfirmationURL }}`.
   - *Reset password* — subject `Set a new EDOX Library password`; body: "Tap the button to set a new password.
     Open it on the phone or browser where you asked for it. If you did not ask, ignore this email." with a link to
     `{{ .ConfirmationURL }}`.
5. **Authentication > Rate limits:** the defaults are fine.
6. Optional: turn off the **Phone** provider and the Send SMS hook (no longer used).

**Google (for later; the button stays hidden until Administration shows it)**

7. **Google Cloud Console > APIs & Services > Credentials > Create OAuth client ID > Web application.**
   Authorised redirect URI: `https://nfawukwnuirgnpdldmuk.supabase.co/auth/v1/callback`. Set up the OAuth consent
   screen (app name EDOX Library, support email, scopes `email`, `profile`, `openid`).
8. **Authentication > Sign In / Providers > Google:** turn it on and paste the client ID and client secret.
9. **Authentication > Hooks > Customize Access Token (JWT) Claims:** enable it, type **Postgres**, schema
   `public`, function `edox_access_token_hook`. This is what refuses Google sign-ins while "Show Google Sign-In" is
   off (people already signed in stay signed in until their session ends), and plain password sign-ins of phone IDs
   while "Require OTP on sign in" is on. **Keep it enabled.**

Links must be opened on the **same phone or browser** where they were asked for (secure PKCE links). A verification
link opened elsewhere still verifies the email; the user then signs in with email and password.

**When verification is off,** anyone can create an ID with an email they do not own, and could get staff access
added for that email. Keep it on for normal use.

Failed email logins say why (no account, email not verified, Google-only account, wrong password). To tell these
apart the app asks `public.email_login_status`, which reveals whether an email is registered (the product asks for
"account not found"); it returns nothing else.

## 2. Administration access

After sign-in the app opens the role directly when the account has one role, otherwise it shows the role picker
(**Enter into Administration**, **<Library> – Admin**, **You are staff of <Library>**). The last choice is
remembered; **Settings > Switch** reopens the picker.

Administration (`platform_admins`) is matched by **mobile number** (the ID's login number); rows from before mobile
login also match by email until that account moves. **+91 96397 32588** is the Administration number, with every
permission (the old `abhishekmoraal@gmail.com` row got this number). Add others in **Administration > Admin team**
(mobile number + permissions).

## 3. Subscription plans

**Administration > Subscription plans:** name, included seats, a price for each period (monthly, quarterly,
6 months, 1 year), extra seats on/off with a fee per seat per month and an optional maximum, active on/off. Price
changes apply only to new purchases and renewals. Every new library starts with the free trial
(**Administration > Settings**), with no seat limit.

How payments are priced (always on the server, from the server's date):

- **Extra seats:** new seats × fee per seat per month × days left ÷ 30, rounded up to whole rupees. They end with
  the plan. A deleted extra seat gives no refund; it is just not included at the next renewal.
- **Renewal:** plan price for the period + extra seats still in use × fee × months.
- **First plan after the trial:** seats in use above the plan's included seats are charged as extra seats; a plan
  without extra seats (or with too few) is refused ("choose a bigger plan"). Bought during the trial, it starts
  when the trial ends.
- **Upgrade from next cycle** (default): paid now, starts automatically when the current plan ends; cancellable
  before it starts (refunded in full through Razorpay).
- **Upgrade now:** starts today; the app warns first that the current plan's remaining amount is not carried
  forward or adjusted.
- **Grace period** (Administration setting, default 3 days): after the end date the library opens read-only and
  can pay; after it, only the Reactivate screen with the plans.

## 4. Razorpay payments

1. **Edge Functions > Secrets:** `RAZORPAY_KEY_ID`, `RAZORPAY_KEY_SECRET`, `RAZORPAY_WEBHOOK_SECRET` (test keys
   now). **Going live = replacing these three secrets with the live ones.** The app only ever receives the public
   key id.
2. **Razorpay dashboard > Webhooks** (same URL as before): `https://nfawukwnuirgnpdldmuk.supabase.co/functions/v1/razorpay-webhook`.
   **Add the events `payment.captured` and `payment.failed`** (the old `payment_link.*` events are no longer used
   and can be removed). Keep the webhook secret the same as `RAZORPAY_WEBHOOK_SECRET`.
3. **Razorpay dashboard > Account & Settings > Payment capture:** keep automatic capture on (the default), so
   `payment.captured` arrives.
4. Test: pay with UPI ID `success@razorpay` (or `failure@razorpay` for a failed payment).

The flow: `create_order` prices the order and creates the Razorpay order → Razorpay Checkout in the app →
`verify_payment` checks the signature (the screen shows "Confirming") → **only the webhook** marks the order paid
and applies it. The same payment id is never applied twice.

**Payment mode per platform** (Administration > Settings > Payments): Android and iOS can each be
"Razorpay in app", "Payment on web" or "Payments off"; the website is Razorpay or off. For "Payment on web",
set **Website address** in the same screen to where `build/web` is hosted: the app opens
`<website>/#/pay?token=…` already logged in (a one-time token valid for 2 minutes), and "Back to app" returns with
`edoxlibrary://app/settings/subscription`.

## 5. Login limits

The device limit (Administration setting, default 3, all apps and roles together) is applied by the database when
a session starts: the oldest session is signed out. A device that was signed out finds out within 5 minutes or
when the app comes back to the front; to shorten that, lower **Authentication > Sessions > JWT expiry**.

Maintenance mode (Administration > Settings) shows "App is under maintenance" to library owners and staff on the
app and the website (open apps pick it up within 2 minutes); Administration keeps working.

## 6. Build and host

- Android: `flutter build apk --no-tree-shake-icons` (or `appbundle`)
- iOS: `flutter build ipa --no-tree-shake-icons`
- Web: `flutter build web --no-tree-shake-icons`. Host the `build/web` folder; the same build serves owners, staff
  and Administration (one login). The app uses `#/` URLs, so no rewrite rules are needed.

`--no-tree-shake-icons` is needed because Flutter cannot shrink the Iconsax font.

**Force update:** Administration > Settings > Force update sets the minimum Android and iOS version; older apps
must update before use. Raise `version:` in `pubspec.yaml` with each release.

## 7. Scheduled jobs (already running, pg_cron)

| Job | When | What |
|---|---|---|
| `edox-subscriptions` | every 5 minutes | Starts scheduled upgrades; moves libraries active → grace → expired; plan-expiry reminders N days before (Administration setting) |
| `edox-daily-summary` | 9:00 PM IST | In-app daily summary to each owner (template editable in Administration) |
| `edox-daily-cleanup` | 2:00 AM IST | Old notifications, abandoned orders and hand-off tokens |
| `edox-data-retention` | 2:15 AM IST | Removes expired members' personal details and empties the Bin (both after the days set in Administration); old attendance nonces |
| `edox-plan-offers` | every 5 minutes | Sends the in-app notification when a scheduled plan offer starts |
| `edox-nightly-backup` | 3:00 AM IST | Asks `admin_backup` to save a full backup to the connected Google Drive (skipped, and listed, while Drive is not connected) |

## 8. Backend tests

`supabase/tests/subscriptions_test.sql` installs `edox_tests.run_subscription_tests()` (a private schema).
Run `select edox_tests.run_subscription_tests();` in the SQL editor: it always ends with
"ROLLED BACK. n checks, m failed: …", so nothing it changed is kept.
`supabase/tests/attendance_test.sql` does the same for Google accounts, Administration, optional member email,
lockers, QR and manual attendance and the permanent library delete: `select edox_tests.run_attendance_tests();`.
`supabase/tests/staff_test.sql` checks staff sign-in by mobile number and their permissions:
`select edox_tests.run_staff_tests();`. `supabase/tests/auth_settings_test.sql` checks the Authentication settings,
the Google hook, the sign-up limit and plan date changes: `select edox_tests.run_auth_settings_tests();`.
`supabase/tests/offers_test.sql` checks plan offers (server price, targeting, scheduling, notifications, report):
`select edox_tests.run_offer_tests();` (it hides real offers inside its own rolled-back run).
`supabase/tests/seat_groups_test.sql` checks seat groups (prefixes, no duplicate numbers, rename, delete) and moving
members to the Bin and back: `select edox_tests.run_seat_group_tests();`.
`supabase/tests/phone_login_test.sql` checks mobile login (profile number, OTP rules, the sign-in OTP hook, moving
old email accounts, Administration and staff by number, members by mobile): `select edox_tests.run_phone_login_tests();`.

## Choices made where the spec left room

- **Shifts:** each library has the 7 fixed shift types (Complete, Day, Morning, Evening, Night, Night Phase 1,
  Night Phase 2), turned on as needed, renameable, with editable timings (Complete is always 24 hours).
  Timings are validated (Day/Night apart; Morning/Evening inside Day; the Night phases inside Night).
  Two shifts share a seat only if their timings don't overlap, so this is computed from the timings, not
  hard-coded. A member can hold several non-overlapping shifts, each with its own seat and dates.
  The database enforces all of this, with a seat lock.
- **Fee:** a shift's fee is **per month**; the plan fee = sum of the chosen shifts' monthly fees × months. Staff need the "Change fees"
  permission to change it. Only the owner can change plan dates.
- **Pending fees** (Home) = the monthly fee of each expired shift that hasn't been renewed.
- **Seats after expiry:** an expired shift no longer blocks its seat for new members (only shifts active on the
  dates count). The expired member keeps the seat label until removed, and renewing it gives the seat back if it's still free.
- **Trial and plans:** see section 3 (extra seats, renewals, upgrades, grace period).
- **Location:** a text field (area, city or Google Maps link) plus the library's GPS point ("Use current location"
  in library setup and Settings > Library profile). QR attendance needs the GPS point.
- **Plan offers (Administration > Plans > Offers):** a lower price for a plan, for a time window: an offer price
  for each period the plan sells (blank = normal price), optional label, start (now or scheduled, India time) and
  end, who gets it (all libraries, on free trial, expired, or selected libraries) and an optional in-app notification
  when it starts (job `edox-plan-offers`, every 5 minutes). One offer per plan at a time; it can be edited or removed
  any time and ends on its own. Library owners see the label, the normal price struck through, the offer price, the
  end date and a countdown on the Plans / Reactivate / Upgrade screens. The server works out the price when the
  Razorpay order is made (`price_subscription`: offer price only while it is active and only for targeted libraries)
  and stores the offer, the normal price and the price charged on the order; extra seats keep their own price. If
  the price changed while the screen was open, the app shows the new price before paying. History, usage (libraries
  paid, revenue, price cut) and the activity log are in Administration. No coupon codes.
- **Changing plan dates (Administration > library > Change plan dates):** extend (+7 days, +1 month, +2 months,
  custom days) or reduce (−7 days, −1 month, custom days), or pick new start / end dates, with a preview. No payment
  or refund; extra seats follow the end date; an end date in the past asks first (the library loses normal access at
  once). Every change is in the activity log (old and new dates, who, when, note) and the owner gets a notification.
- **Library setup:** step 1 (details and GPS) creates the library and starts the free trial; step 2 is the shift
  setup; Finish opens Home. Back from step 2 edits the library (it is not created twice). Everything typed is kept
  in one setup state for the whole flow (Back, Next, the system / browser back button, the location permission
  popup), and step 1 is saved as a draft on the device until the library is created. The GPS point is captured only
  with "Use current location" / "Recapture" (no map, no typing), shown read-only with its accuracy; Next needs it.
  Settings > Library profile uses the same capture.
- **Present filter:** members who checked in today (QR, manual or biometric), even if they have checked out.
- **Exports:** CSV files that open in Excel and Google Sheets.
- **Staff names in member history:** the staff record's name, otherwise the login's mobile number.
- **Staff (team members):** the owner adds staff in Settings > Team members with name and **mobile number** (their
  sign-in; no email). The staff member signs in with that number and their own password; the app shows "You are
  staff of <Library>" (or opens it directly when it is their only role). Staff added before they signed up get the
  role on their first sign-in, when the account is linked to the staff row. A number can be staff once per library,
  and in several libraries; changing the number unlinks the old account. Staff see only the tabs, screens and
  buttons for their permissions; they never see the subscription, plans, payments to EDOX, the team list, library
  setup or deletion. The database checks every permission; changes and removal apply on the next request, and the
  app refreshes them within a minute. **With OTP on sign up off**, anyone could create an ID with a staff member's
  number before they do and get that staff access.

## Data retention

Libraries, members, member shifts and payments are never deleted as rows (the database refuses it). A member can be
moved to the **Bin** (Members card or details: red delete; owner, or staff with "Delete members"): their seats and
locker are freed, and Settings > Bin restores them within a month (seat and locker come back only if still free).
Besides that,
following the spec: a member whose last shift ended more than **N days** ago (Administration setting, default 30)
has their personal details removed (name, mobile, alternate mobile, email, address, Aadhaar, notes). Payment
records and invoices are always kept. Members in the Bin longer than the Bin setting (default 30 days) are emptied
the same way, and Bin seats are deleted.

## Not built yet

- The EDOX student app (a separate project). This app's server side is ready for it: `attendance_scan` and
  `member_lookup` (section 10).
- Biometric machines: setup screen only (Manage > Attendance > Biometric); nothing connects yet.
- Restoring a backup is manual (each `tables/<name>.json` holds one table's rows).
- Spec section 15 items not listed above (receipts, Excel import, WhatsApp Business API, girls-only seats and
  coupons, gym management).

## 9. Backup to Google Drive (Administration > Backup)

**Download backup** gives a zip of every table (JSON) and every stored file at any time. For the nightly backup
(3:00 AM IST) connect Google Drive once:

1. **Google Cloud Console:** enable the **Google Drive API**. Create an OAuth client ID (Web application) with the
   redirect URI `https://nfawukwnuirgnpdldmuk.supabase.co/functions/v1/drive_oauth`.
2. **Supabase > Edge Functions > Secrets:** add `GOOGLE_DRIVE_CLIENT_ID` and `GOOGLE_DRIVE_CLIENT_SECRET`.
3. In the app: **Administration > Backup > Connect Google Drive**, allow access, come back and pull to refresh.
   Backups go to the Drive folder "EDOX Library backups". The history lists date, time, size and status.

## 10. QR attendance and the EDOX student app

Manage > Attendance has the tabs **Today** (who is in; manual check-in / out by the owner or staff with
"Mark attendance", logged in member history), **QR code** (owner: two QRs, **IN** for the entrance and **OUT** for
the exit; print / download both as one PDF, regenerate both, radius 25/50/100 m) and **Biometric**. Set the library's GPS point first (Settings > Library profile).

Students scan with the separate EDOX student app. Its **server** calls these Edge Functions with the header
`x-edox-api-key`:

Members are matched by **mobile number** (unique per library; email is optional now). Every function below takes
`mobile` (10 digits, `91` / `0` prefixes are accepted) or the older `email`; when both are sent, `mobile` wins.

- `attendance_scan` — body `{qr_code, email | mobile, latitude, longitude, accuracy_m, is_mocked, device_id, device_info,
  timestamp, nonce}`. Refuses mock location, accuracy worse than 100 m, out of range (Haversine on the server),
  old requests (over 2 minutes), replayed nonces, another phone, scans within 1 minute, and expired plans
  ("Plan expired"). The IN QR checks in and the OUT QR checks out (the server knows which QR was scanned; the app
  sends the same request). IN while checked in → `ALREADY_IN`; OUT without checking in → `NOT_CHECKED_IN`. After
  OUT, IN starts a new visit; OUT also closes a visit that started before midnight (night shifts). The answer
  includes `action` (`check_in` / `check_out`), `qr` (`in` / `out`) and the member's `mobile`.
- `member_lookup` — body `{email}` or `{mobile}`: the libraries where that member is (each with `mobile` and
  `email`, which may be null).
- `member_announcements` — body `{since}` (ISO time, optional): library announcements after that time, at most 30
  days back, oldest first, at most 500: `{announcements: [{id, library_id, library_name, message, created_at}],
  has_more}`. When `has_more` is true, call again with `since` = the last `created_at`. The member app's server polls
  it (every 5 minutes) and pushes each announcement to that library's members.
- `member_attendance_history` — body `{email | mobile, library_id?, from?, to?, limit?, before?}`: that member's visits,
  newest first. `from` / `to` are India dates (default the last 30 days), `limit` 50 (max 100), `before` = the
  `check_in_at` of the last row shown (paging). Answer `{attendance: [{id, library_id, library_name, date,
  check_in_at, check_out_at, duration_minutes, status, mobile}], has_more}`; times end in `+05:30`; `check_out_at` and
  `duration_minutes` stay null until the OUT QR is scanned; `status` is always `present` (LMS stores visits only).
  Unknown member (or not a member of `library_id`) → 404 `{error: "MEMBER_NOT_FOUND"}`. Read-only.

Add the secret **`EDOX_APP_API_KEY`** (a long random value) in Supabase > Edge Functions > Secrets and give the
same value to the student app's server. Never put it in a mobile app.

## 11. Push notifications (Firebase Cloud Messaging, free Spark plan)

**What was wrong before:** the app had no notification code at all: no `POST_NOTIFICATIONS` permission in the
Android manifest, no notification packages, nothing that asked for permission, and no push sender. So no permission
popup could ever appear and nothing was pushed.

**How it works now**
- After sign in / sign up, on Home, the role picker or Administration, the app shows "Allow notifications?"
  (Allow / Not now). Allow opens the system popup (Android 13+, iOS, browser). Not now: asked again after 3 days, at
  most 3 times. Once allowed, or blocked in the phone settings, it is never shown again. Kept per device.
- Settings > Notifications shows On / Off, with **Turn on** (still askable) or **Open settings** (blocked; in a
  browser it explains the lock icon next to the address).
- Once allowed, the device's FCM token is saved in `device_tokens` (`register_device_token`), refreshed when
  Firebase changes it, and removed on logout (`unregister_device_token`). RLS: users see / delete only their own.
- Every row added to `notifications` (daily summary, plan / trial / payment messages, offers, Administration
  announcements) is also pushed: the trigger `notifications_push` calls the Edge Function **`send_push`** (FCM HTTP
  v1 API). The in-app list is unchanged. A tap opens Home (daily summary) or the notification list.
- Without Firebase set up, everything above still works except the actual push (the app logs "Push is off").
- Only free Firebase features are used (Cloud Messaging). No Firestore, Hosting, Functions or Blaze.

**Firebase setup (once, by you)**
1. Firebase console > Add project "EDOX Library" (Spark plan; Analytics can be off).
2. On your computer: `dart pub global activate flutterfire_cli`, then in this folder `flutterfire configure`
   (choose the project, platforms Android, iOS, Web; Android package `com.edox.edoxlms`, iOS bundle
   `com.edox.edoxlms`). It replaces `lib/firebase_options.dart` and adds `google-services.json` and the Google
   Services Gradle plugin.
3. Web: Project settings > Cloud Messaging > Web configuration > **Generate key pair**. Build with
   `--dart-define=FIREBASE_WEB_VAPID_KEY=<that public key>` (or put it in `XApiConstants.firebaseWebVapidKey`), and copy
   the web app's settings (apiKey, authDomain, projectId, storageBucket, messagingSenderId, appId) into
   `web/firebase-config.js`. All of these are public values.
4. iOS (on a Mac): in Xcode, Runner > Signing & Capabilities: Push Notifications and Background Modes > Remote
   notifications are already in `Runner.entitlements` / `Info.plist`; pick your team. Create an APNs key at
   developer.apple.com (Keys > Apple Push Notifications service) and upload it in Firebase > Project settings > Cloud
   Messaging > Apple app configuration.
5. Supabase: Firebase > Project settings > Service accounts > **Generate new private key** (a JSON file). In
   Supabase > Edge Functions > Secrets add **`FIREBASE_SERVICE_ACCOUNT`** with the whole JSON as the value. Optional:
   **`EDOX_WEB_URL`** (your website address) so a tapped web push opens the right page. Keep the JSON private and
   never put it in the app.

**Test checklist**
- Fresh install > sign up > "Allow notifications?" > Allow > the system popup appears (Android 13+, iOS, web).
- Not now > no popup; asked again on a login 3+ days later (at most 3 times).
- Denied for good > Settings > Notifications shows Off with Open settings.
- With the app open, in the background and closed: insert a test row (SQL editor), e.g.
  `insert into notifications (user_id, kind, title, body) select id, 'system', 'Test', 'Hello' from auth.users where email = '<your email>';`
  It arrives as a push; tapping opens the notification list. `select edox_tests.run_push_tests();` checks the
  database side.

## 12. Biometric machines (eSSL / ZKTeco, ADMS)

Optional per library (Manage > Attendance > Biometric, owner only; Administration can hide it for everyone). The
machine calls EDOX over the internet with its **Cloud Server (ADMS)** setting; no PC is needed at the library.

**What it does**
- Every punch becomes attendance at the punch time: the first of the day checks in, the next checks out (a repeat
  within 2 minutes is ignored). Switch: "Record attendance from punches".
- Each member is linked by their **machine ID** (the number the machine shows). New members get the next free ID
  automatically while a machine is linked; "Give machine IDs to members without one" does it for existing members;
  an ID can also be typed in Member details > Biometric (for people already enrolled on the machine).
- **Access follows the paid plan.** With "Block access when the plan ends" on, a member stays on the machine until
  their latest shift end date + grace days, then EDOX removes them from the machine (hourly check). When the fee is
  paid or the plan renewed, EDOX puts them back on the machine's next call (about a minute), **with their
  fingerprints**: EDOX keeps a copy of the templates the machine uploads. Moving a member to the Bin removes them;
  restoring puts them back. When the plan is still running, a renewal simply moves the end date; nothing has to
  change on the machine.
- Fingerprints are enrolled on the machine itself (User Mgt. > the member's ID > Fingerprint / Face).

**One-time setup (you, once for all libraries): the relay.** Machines can only be given a server address and port,
always call fixed paths (`/iclock/...`) and many only speak plain HTTP, while Supabase Edge Functions need HTTPS
under `/functions/v1/biometric_adms`. A free Cloudflare Worker on your domain bridges that:
1. Put a domain (or subdomain, e.g. `adms.yourdomain.com`) on Cloudflare (free plan). In SSL/TLS > Edge
   Certificates turn **Always Use HTTPS off** for it (older machines cannot do HTTPS).
2. `cd tools/adms-relay`, `npx wrangler deploy`, then `npx wrangler secret put EDOX_ADMS_RELAY_KEY` with a long random
   value. Add the custom domain to the Worker (Worker > Settings > Domains & Routes).
3. Supabase > Edge Functions > Secrets: add **`EDOX_ADMS_RELAY_KEY`** with the same value (then only the relay can
   call the function).
4. Administration > Biometric > Machine server address: `adms.yourdomain.com`, port `80`. Owners now see it in
   their setup steps.

**Per library (the owner)**
1. Manage > Attendance > Biometric: turn on, brand, serial number (Menu > System Info), rules, Save.
2. On the machine: Menu > COMM. > Cloud Server Setting: server address and port as shown in the app, Enable Domain
   Name ON, HTTPS OFF; machine date and time = India time; restart. The app shows **Online** within a minute.
3. Give machine IDs, then enrol fingers on the machine.

**Good to know**
- The ADMS protocol has no password: a machine is identified only by its serial number, which is printed on it.
  Unknown serial numbers get nothing; keep the serial number private. Fingerprint templates are stored in a private
  table nobody can read through the app or API, are never in backups, and are deleted with the member's personal data.
- Cost: each machine calls about once a minute (~45,000 Edge Function calls a month). The Supabase free plan includes
  500,000 a month, so about 10 machines fit; Pro includes 2 million. Cloudflare's free Worker plan allows 100,000 a
  day (about 70 machines).
- Firmware differs between models. Most eSSL / ZKTeco ADMS machines upload existing users and fingerprints when they
  first connect; if a member's card shows "No fingerprint saved yet" although they are enrolled, re-enrol that finger
  once so the machine uploads it.
- Tests: `select edox_tests.run_biometric_tests();`.

## 13. Guest mode (use the app first, sign up later)

- Anyone who opens the app lands on Home in **Guest mode**, with a sample "Demo Library" (members, seat groups, shifts,
  lockers, attendance, fees, expenses, insights, notifications). A banner offers **Get started**; Settings shows
  **Create account / Sign in**.
- The demo lives on the device only. A guest has no Supabase session and no request reaches Supabase except reading
  the public app settings (Google button, email verification). RLS is unchanged; there are no anonymous reads or
  writes of real data.
- Every save (add member, seats, fees, attendance, expenses, staff, QR / biometric setup, buying a plan, exports)
  opens "Create your account to do this" with Sign up / Sign in. After signing in, the app returns to that screen.
- A new account goes through the usual library setup (details, location, shifts and prices) and starts on the free
  trial with real data. Staff and the role picker work as before. Signing out returns to Guest mode on Home.
- Nothing to set up.
