# Disha Stationery

Flutter counter and admin app, static customer shop and Supabase. Test on a separate project before rollout. Keep existing data backed up.

## Database

On an empty Supabase project run the SQL files once, in this order, from the SQL Editor.

1. `supabase/schema.sql`
2. `supabase/rules.sql`
3. `supabase/phase2_staff.sql`
4. `supabase/phase3_billing.sql`
5. `supabase/bill_price_type.sql`
6. `supabase/phase4_operations.sql`

For an existing installation compare deployed objects with the files first. If steps 1–5 are already present, run only step 6 on a staging copy. It intentionally fails on conflicting tables or functions. Reconcile custom migrations before rollout. Upgrade the app and web client together. The old bill label API is disabled and orders now need a street and expected prices.

Create the owner login under Supabase Authentication. A trusted project admin must verify the account UUID and substitute it below in the SQL Editor. Skip this for an existing owner.

```sql
insert into public.profiles(id,name,role)
select id,'Shop owner','owner' from auth.users
where id = '<verified-owner-uuid>'::uuid and email_confirmed_at is not null
and not exists (select 1 from public.profiles where role='owner');
```

Verify the profile before opening signups. Owners can add confirmed staff by email. Staff can manage inventory via logged adjustments, add expenses and view reports. Only owners manage staff and delete expenses. Profit uses current purchase costs as an estimate. Sales receipts count amounts paid at billing, excluding later ledger collections.

## Counter

Install Flutter stable with Dart 3.4 or newer. In a clean checkout under app, generate platform files with `flutter create --platforms=android,windows --project-name disha_app .`. Keep the tracked Dart sources and pubspec. Remove any generated sample counter test. Copy dart_defines.example.json to dart_defines.json and enter the project URL and public anon key. Use `flutter pub get`, `flutter test test/bill_calc_test.dart` and `flutter run --dart-define-from-file=dart_defines.json`.

When connectivity drops after login, the loaded catalogue remains usable. Submitted bills are held in device secure storage under the current account. Keep the app open or reopen it online with that account. The billing screen retries every 30 seconds. Confirm in Bills before handing over goods. A pending request reserves no stock. A stock or credit conflict needs review before retry. Never re-enter the same pending sale or clear app data. A fresh offline login and full offline inventory editing are unsupported.

## Customer website

Use Node 22.9+ in web. Copy .env.example to .env and fill in the public project URL and anon or publishable key. Never commit secrets or use a service role key. Run `npm install`, `npm run build`, `npm test`. For desktop and phone browser tests run `npx playwright install chromium` and `npm run test:browser`. Static hosting uses web/dist over HTTPS.

Guests can search and browse. Checkout uses a pre-existing Supabase phone/password account with a verified phone matching customers.phone exactly, including country code. Enter the same stored format in the customer record. Delivery is within Gujarat, cash on delivery. No SMS signup or payment gateway is included. If a submission times out, confirm with the shop before retrying.

## Staging checks

Run supabase/tests/permissions.sql after the migrations. Check a walk-in bill for ₹150.75, a partial payment, stock rollback on a rejected bill, disconnect and reconnect on the same login, then verify a single invoice and stock deduction. Cancel a test order once and check that a second cancellation fails without changing stock. Verify owner and staff accounts separately.
