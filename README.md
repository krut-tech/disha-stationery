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
7. `supabase/phase5_counter.sql`

For an existing installation compare deployed objects with the files first. If steps 1–5 are already present, run steps 6 then 7 on a staging copy. If step 6 is applied already, run only step 7. It intentionally fails on conflicting tables or functions. Reconcile custom migrations before rollout. Upgrade the app and web client together. The old bill label API is disabled and orders now need a street and expected prices.

Create the owner login under Supabase Authentication. A trusted project admin must verify the account UUID and substitute it below in the SQL Editor. Skip this for an existing owner.

```sql
insert into public.profiles(id,name,role)
select id,'Shop owner','owner' from auth.users
where id = '<verified-owner-uuid>'::uuid and email_confirmed_at is not null
and not exists (select 1 from public.profiles where role='owner');
```

Verify the profile before opening signups. Owners can add confirmed staff by email. Staff can manage inventory via logged adjustments, add expenses and view reports. Only owners manage staff and delete expenses. Profit uses purchase costs at billing, falling back to current costs for older invoices. Sales receipts count amounts paid at billing, excluding later ledger collections.

## Windows release

Download Disha-Windows-x64 from the branch's successful Counter checks workflow and extract the entire archive. Copy dart_defines.example.json to dart_defines.json beside disha_app.exe. Enter your hosted Supabase URL and public key locally. Open disha_app.exe and keep its DLLs and data directory together. The release is unsigned and contains no shop credentials. Check the project URL before entering login details.

To build from source on Windows, install stable Flutter and Visual Studio with Desktop development with C++. Put dart_defines.json in app and double-click START-DISHA.bat. First run builds in release mode. Later launches reuse the executable. Run START-DISHA.bat rebuild after changing code or embedded config.

## Counter shortcuts and controls

- In Billing use F2 for barcode/search, F4 for a customer, F8 for review and F9 to confirm clearing. Enter adds an exact barcode match.
- Stock suggests a refill up to twice minimum stock, or one unit when the threshold is zero. The dashboard checks alerts and a seven-day chart every minute while visible. Profit excludes items without positive costs.
- Open a customer in Udhar to set a due date or preview a WhatsApp reminder. Payment in full clears the date. Sending is manual.
- Reports shows GST by HSN and rate. The download menu exports PDF or XLSX. Older bills use the current product HSN if there is no snapshot.
- More → Users → sliders lets owners change staff access for six modules. Staff start with all six modules enabled for compatibility. Billing and orders need related customer and product details. Reports includes financial summaries across modules. Reopen the app after changing access.
- More → Security lets each user set up a TOTP authenticator and block other shop sessions. Enable TOTP in Supabase Auth. Recover a lost factor via a trusted Auth administrator. Blocking affects future shop data requests for that session, not device contents or future logins.
- Orders records the status timeline from migration onward. Only mark Returned after all items are received in sellable condition. This restores stock once. Refunds are separate.
- More → Sync shows pending sales, payments, stock adjustments, expenses and order transitions. Retry after reconnecting. A stale quantity, balance or status needs review. Check history before discarding a pending entry online. A confirmed transaction cannot be undone there. Pending changes are excluded from totals until accepted. Offline use requires a previously opened session and loaded data. Staff access, reports, catalogue edits and setup need a connection.

## Counter

Use current stable Flutter. In a clean checkout under app, generate platform files with `flutter create --platforms=android,windows --project-name disha_app .`. Keep the tracked Dart sources and pubspec. Remove any generated sample counter test. Copy dart_defines.example.json to dart_defines.json and enter the project URL and public anon key. Use `flutter pub get`, `flutter test test/bill_calc_test.dart` and `flutter run --dart-define-from-file=dart_defines.json`.

When connectivity drops after login, the loaded catalogue remains usable. Submitted bills are held in device secure storage under the current account. Keep the app open or reopen it online with that account. The signed-in counter retries every 30 seconds. Confirm in Bills before handing over goods. A pending request reserves no stock. A stock or credit conflict needs review before retry. Never re-enter the same pending sale or clear app data. A fresh offline login and full offline inventory editing are unsupported.

## Customer website

Use Node 22.9+ in web. Copy .env.example to .env and fill in the public project URL and anon or publishable key. Never commit secrets or use a service role key. Run `npm install`, `npm run build`, `npm test`. For desktop and phone browser tests run `npx playwright install chromium` and `npm run test:browser`. Static hosting uses web/dist over HTTPS.

Guests can search and browse. Checkout uses a pre-existing Supabase phone/password account with a verified phone matching customers.phone exactly, including country code. Enter the same stored format in the customer record. Delivery is within Gujarat, cash on delivery. No SMS signup or payment gateway is included. If a submission times out, confirm with the shop before retrying.

## Staging checks

Run supabase/tests/permissions.sql after the migrations. Check a walk-in bill for ₹150.75, a partial payment, stock rollback on a rejected bill, disconnect and reconnect on the same login, then verify a single invoice and stock deduction. Cancel a test order once and check that a second cancellation fails without changing stock. Verify owner and staff accounts separately.

## DS branding and navigation

After creating Android or Windows folders, run `dart tool/brand.dart` from app to install the supplied icon. The Windows build workflow and START-DISHA.bat already apply it. Android release builds need Internet permission in the application manifest for Supabase. The mobile scanner asks for camera access when opened. On Windows the scan button focuses barcode input for a USB scanner.

The sidebar collapses on smaller screens. Use the search icon to find a screen, Settings to change appearance, and the cloud icon to review pending entries. Product photos can be linked from the stock form with an HTTPS URL. Charts use shop data and can be tapped to see daily values.
