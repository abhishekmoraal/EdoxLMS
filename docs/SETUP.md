# EDOX Library – setup and go-live checklist

The app, the database and the server functions are built. They are already deployed to the Supabase project
**EdoxLibrary** (`nfawukwnuirgnpdldmuk`). A few settings can only be made in the dashboards (Supabase, MSG91, Razorpay).

## 1. WhatsApp OTP login (MSG91)

Supabase sends the login code through the **Send SMS hook**. The `send-whatsapp-otp` Edge Function delivers it on
WhatsApp through MSG91.

1. **MSG91:** set up WhatsApp, then create and get approved an *authentication* template. The OTP must be
   body variable 1, plus a copy-code button if you want one.
2. **Supabase dashboard > Authentication > Sign In / Providers > Phone:** make sure Phone is enabled. Any
   SMS provider set there (it currently shows Twilio) is replaced by the hook.
3. **Supabase dashboard > Authentication > Hooks > Send SMS hook:** choose type *HTTPS*, set the URL to
   `https://nfawukwnuirgnpdldmuk.supabase.co/functions/v1/send-whatsapp-otp`, then generate a secret.
4. **Supabase dashboard > Edge Functions > Secrets:** add these.

   | Secret | Value |
   |---|---|
   | `SEND_SMS_HOOK_SECRET` | the hook secret from step 3 (`v1,whsec_...`) |
   | `MSG91_AUTH_KEY` | MSG91 auth key |
   | `MSG91_WHATSAPP_NUMBER` | your integrated WhatsApp number, e.g. `919xxxxxxxxx` |
   | `MSG91_TEMPLATE_NAME` | the approved template name |
   | `MSG91_TEMPLATE_NAMESPACE` | the template namespace |
   | `MSG91_TEMPLATE_LANGUAGE` | optional, default `en` |
   | `MSG91_TEMPLATE_HAS_BUTTON` | `true` if the template has a copy-code / URL button |

5. Compare the request body in `supabase/functions/send-whatsapp-otp/index.ts` with the sample JSON that
   MSG91 shows for your template, and adjust the field names if they differ.

**Testing before MSG91 is ready:** in Authentication > Providers > Phone, add *Test phone numbers and OTPs*
(for example `919999900001=123456`). Those numbers log in with the fixed code, and no message is sent.

## 2. Administration access

Only numbers in `platform_admins` can open the Administration app. Add yours in the SQL editor:

```sql
insert into public.platform_admins (phone, name) values ('91XXXXXXXXXX', 'Your name');
```

Write the number with the 91 country code and no `+`, exactly as it appears in Authentication > Users.

## 3. Subscription plans

Log in through **"Administration? Click here"**, then open **Subscription plans** and create at least one plan.
Every new library gets a 1-month free trial. After that it sees only the Reactivate screen, which lists the
active plans.

## 4. Razorpay payments

1. **Edge Functions > Secrets:** add `RAZORPAY_KEY_ID`, `RAZORPAY_KEY_SECRET`, and optionally
   `PAYMENT_CALLBACK_URL` (the page shown after paying, e.g. your web app URL).
2. **Razorpay dashboard > Webhooks:** add `https://nfawukwnuirgnpdldmuk.supabase.co/functions/v1/razorpay-webhook`
   with the events `payment_link.paid`, `payment_link.cancelled` and `payment_link.expired`. Choose a secret,
   then add it as the Edge Function secret `RAZORPAY_WEBHOOK_SECRET`.
3. Test with Razorpay **test keys** first. A paid link extends the library automatically.

Bank payouts stay in the Razorpay dashboard and are not stored in the app.

## 5. Build and host

- Android: `flutter build apk --no-tree-shake-icons` (or `appbundle`)
- iOS: `flutter build ipa --no-tree-shake-icons`
- Web: `flutter build web --no-tree-shake-icons`. Host the `build/web` folder on both subdomains
  (e.g. `library.yourdomain.in` and `admin.yourdomain.in`). The same build serves both: owners use
  "You are Admin", and you use the Administration link.

`--no-tree-shake-icons` is needed because Flutter cannot shrink the Iconsax font.

## 6. Scheduled jobs (already running, pg_cron)

| Job | When | What |
|---|---|---|
| `edox-daily-summary` | 9:00 PM IST | In-app daily summary to each owner (template editable in Administration) |
| `edox-daily-cleanup` | 2:00 AM IST | Empties the Bin after 1 month and deletes members expired for more than 1 month (their payments are kept, without personal details) |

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
- **Trial:** no seat limit during the free month. Paying for a plan sets the seat limit, and a slab plan's
  limit is the top of its seat range.
- **Upgrade / renew:** the paid months are added after the current end date. The new seat limit applies at
  once.
- **Location:** a text field (area, city or Google Maps link). Map coordinates can be added later.
- **Exports:** CSV files that open in Excel and Google Sheets.
- **Staff names in member history:** the staff record's name, otherwise the login's mobile number.

## Not built yet

- The Telegram daily backup ("planned" in the spec).
- Everything in spec section 15 (receipts, QR attendance, biometrics, Excel import, WhatsApp Business API,
  girls-only seats and coupons, gym management).
