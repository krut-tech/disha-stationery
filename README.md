# Disha Stationery

- `web/` customer website (React + Vite + Tailwind, deploy on Vercel)
- `app/` Flutter admin + Windows counter app
- `supabase/` database: run `schema.sql`, then `rules.sql`

## Connect the Flutter app to Supabase
1. Supabase project (free plan): run `supabase/schema.sql` then `supabase/rules.sql` in the SQL Editor.
2. Settings > API: copy the Project URL and the **anon public** key. Never use the `service_role` key in the app.
3. `cd app && flutter create --platforms=android,windows .` (adds android/windows folders, keeps our files)
4. `cp dart_defines.example.json dart_defines.json` and paste your URL and anon key (git-ignored).
5. `flutter pub get && flutter run --dart-define-from-file=dart_defines.json`
6. Tap **Test connection**. It should say "Connected".

## Secrets
Never commit `.env`, `dart_defines.json`, keystores (`*.jks`) or the service_role key.

## Git
`main` holds working code. Use a branch per feature (`feat/billing`) and merge with a pull request.
