# Edu AI (Sage)

AI-powered study app for Kenyan students (KCSE / CBC curriculum).

| Path | What |
| --- | --- |
| `mobile/` | Flutter app (sign-in + streaming AI tutor chat) |
| `supabase/` | Postgres migrations and Edge Functions (`ai-tutor`) |
| `src/`, `server.ts`, `api/` | Legacy React/Express web prototype (reference only, to be retired) |
| `docs/` | Design notes |

## Run the mobile app

```bash
cd mobile
flutter create --project-name eduai --org <your.reverse.domain> --platforms=android,ios .   # once: generates android/ and ios/
flutter pub get
flutter run \
  --dart-define=SUPABASE_URL=https://YOUR_REF.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=YOUR_ANON_KEY
```

## What the app does today

- **Home**: greeting, today's reading goal (editable) with a 7-day strip and streak, tutor allowance, continue-reading and recommended shelves.
- **Tutor**: streaming AI chat, per subject.
- Sign-in / sign-up.

## Database

`supabase db push` applies everything in `supabase/migrations/`. After it, check the row-level security rules with
`psql -v ON_ERROR_STOP=1 -f supabase/tests/rls_hardening_test.sql` against a scratch database.

## Deploy the backend

See [FLUTTER_INTEGRATION.md](FLUTTER_INTEGRATION.md).
