# Deployment: GitHub → Vercel, Supabase, Backblaze

`main` on GitHub is the source of truth. This is what happens to a change:

| You change… | Checked by (GitHub Actions) | Deployed to | How |
| --- | --- | --- | --- |
| `src/`, `server.ts`, `api/`, `package.json`, `vercel.json` (legacy web app) | `CI / web` | **Vercel** | Vercel's GitHub integration: preview per pull request, production on merge to `main` |
| `supabase/migrations/**` | `CI / database` | **Supabase** database | `deploy-supabase.yml` runs `supabase db push` after merge (manual approval) |
| `supabase/functions/**` (`ai-tutor`, `learning-path`, `storage-presign`) | `CI / edge-functions` | **Supabase** Edge Functions | `deploy-supabase.yml` runs `supabase functions deploy` for each |
| `mobile/` (Flutter) | `CI / mobile` | nowhere yet | App-store releases are a separate step (see the end) |
| Bucket settings (`infra/b2/`) | – | **Backblaze B2** | Applied by hand with `scripts/b2-apply-cors.sh` |

Backblaze B2 is storage, not a place code is deployed. GitHub never pushes code or files into it. What is kept in git is the bucket's **configuration** (CORS), and the **credentials** are stored as secrets in the platforms that use the bucket.

## Keeping Edu-Claude and Edu AI separate

Both live in the same Vercel team (Edu AI Hobby) and the same Supabase organisation (Edu AI Org), but they share nothing:

| | **Edu-Claude** (this repo) | **Edu AI** (the older app) |
| --- | --- | --- |
| GitHub repo | `kuchy09/Edu-Claude` | `kuchy09/EduAI` |
| Vercel project | `edu-claude` | `edu-ai` |
| Supabase project | `Edu-Claude` (`cufdxbqhmqbvdethodyb`) | `Edu AI` (`bkvqckohhppylmgmfyod`) |

Rules that keep it that way:
- **Vercel variables are set per project.** Open the `edu-claude` project (the address contains `/myeduai/edu-claude/`) and add its variables under *Settings, Environment Variables*. Never use team-wide shared variables; `edu-ai` keeps its own, still pointing at the old Supabase project.
- **GitHub variables and secrets** (`SUPABASE_PROJECT_ID`, `SUPABASE_ACCESS_TOKEN`, ...) belong to this repository only. The deploy workflow also refuses to run unless `SUPABASE_PROJECT_ID` is the Edu-Claude ref.
- **Supabase Auth settings** (site URL, redirect URLs, email confirmation) are per project: set them on `Edu-Claude` with the `edu-claude` site address, and leave `Edu AI` alone.
- A change here only reaches `edu-ai` if that project is connected to this repository. Check *edu-ai, Settings, Git*: it must show `kuchy09/EduAI`, not `Edu-Claude`.

## Normal flow

1. Open a pull request. CI runs. Vercel builds a preview of the web app.
2. Merge when CI is green. Vercel deploys production.
3. If `supabase/` changed, the `Deploy Supabase` workflow waits for your approval, then shows pending migrations (`db push --dry-run`), applies them and deploys the functions.

## One-time setup

### GitHub
- **Branch protection on `main`**: require a pull request and require the four CI checks (`Web app`, `Supabase Edge Functions`, `Database`, `Flutter app`) to pass.
- **Environment `production`** (Settings → Environments): add yourself as a required reviewer, so database changes need a click.
- **Secrets** (Settings → Secrets and variables → Actions): `SUPABASE_ACCESS_TOKEN` (Supabase dashboard → Account → Access Tokens) and `SUPABASE_DB_PASSWORD`.
- **Variables**: `SUPABASE_PROJECT_ID` (the project ref). Set `SUPABASE_DEPLOY_ENABLED=true` **only after** the Supabase baseline below is done.

### Supabase
**Project `Edu-Claude`** (ref `cufdxbqhmqbvdethodyb`, org Edu AI Org, eu-west-1) is already set up: all migrations in `supabase/migrations/` are applied and recorded in its history under the same version numbers as the files, and the three Edge Functions (`ai-tutor`, `learning-path`, `storage-presign`) are deployed. So there is nothing to baseline for this project; set the GitHub variable `SUPABASE_PROJECT_ID=cufdxbqhmqbvdethodyb` and `SUPABASE_DEPLOY_ENABLED=true` once the secrets below exist. The Edge Functions' own secrets (AI and Backblaze keys) are not stored anywhere in git and must be set with `supabase secrets set` (or in the dashboard under Edge Functions → Secrets). Functions are deployed with `verify_jwt` off because each one checks the user's login itself.

The baseline procedure below is only for a project whose database was built by hand.

Your project's database was probably created through the SQL editor, so the CLI doesn't know which migrations already ran. Running `db push` without telling it would try to re-run all of them. Baseline once, ideally on a staging project first:

```bash
supabase login
supabase link --project-ref YOUR_PROJECT_REF
supabase db dump -f backup-before-baseline.sql        # keep a backup
supabase migration list                               # Local vs Remote
# For every migration whose changes are ALREADY in the database:
supabase migration repair --status applied 20240001 20240321000000 20260607000000 ...
supabase db push --dry-run                            # should list only genuinely new migrations
```

Set the Edge Function secrets once (they never live in GitHub):

```bash
supabase secrets set GEMINI_API_KEY=... ANTHROPIC_API_KEY=... DEFAULT_PROVIDER=gemini
supabase secrets set B2_ACCESS_KEY_ID=... B2_SECRET_ACCESS_KEY=... B2_BUCKET_NAME=... B2_REGION=us-west-004
```

If the gateway answers 401 for valid users after deploying (it can happen with newer JWT signing keys), redeploy with `--no-verify-jwt`: the function checks the user itself.

### Vercel
- Project → Settings → Git: connected repository `kuchy09/Edu-Claude`, **Production Branch = `main`**.
- `vercel.json` already contains an *Ignored Build Step* (`scripts/vercel-ignore.sh`), so changes that only touch `mobile/`, `supabase/` or `docs/` don't trigger a new deployment.
- Project → Settings → Environment Variables (see the table below). Don't add the Supabase **service-role** key: the web app doesn't use it. Variables starting with `VITE_` or `NEXT_PUBLIC_` are visible in the browser, so only put the public anon/publishable key in those.
- Turn on **Deployment Protection** for preview deployments so previews aren't public.

### Backblaze B2
- The bucket must be **private** (`allPrivate`).
- Create an **application key restricted to this one bucket** (read + write). Don't use the master key.
- Edit `infra/b2/cors-rules.json` (your real web origin) and run `scripts/b2-apply-cors.sh` once. This is only needed for browsers talking to B2 directly; the Flutter app doesn't need CORS.
- Consider turning on bucket versioning or Object Lock so an overwritten file can be recovered.

## Where each secret lives

| Secret / setting | GitHub Actions | Supabase (function secrets) | Vercel | Flutter app |
| --- | --- | --- | --- | --- |
| `SUPABASE_ACCESS_TOKEN`, `SUPABASE_DB_PASSWORD` | yes | – | – | – |
| `SUPABASE_PROJECT_ID` | variable | – | – | – |
| Supabase URL + **anon/publishable** key | – | automatic | `VITE_SUPABASE_URL`, `VITE_SUPABASE_ANON_KEY` (and the `NEXT_PUBLIC_` names `src/lib/supabase.ts` accepts) | `--dart-define` |
| Supabase **service-role** key | never | automatic | never | never |
| `GEMINI_API_KEY`, `ANTHROPIC_API_KEY` | – | yes (the tutor) | yes (legacy `/api/chat` only; remove when retired) | never |
| `B2_ACCESS_KEY_ID`, `B2_SECRET_ACCESS_KEY`, `B2_BUCKET_NAME`, `B2_REGION` (`B2_ENDPOINT` optional) | – | yes (`storage-presign`) | yes (legacy uploads, until retired) | never |

## Rolling back
- **Vercel**: Deployments → pick the previous good one → *Promote to Production* (instant).
- **Edge Functions**: revert the commit on `main`; the workflow redeploys the old code.
- **Database**: migrations are forward-only. Fix mistakes with a new migration, or restore from the backup taken before the change.

## Known gaps
- The legacy Express API (`/api/chat`, `/api/learning-path`, `/api/upload*`, `/api/presigned-url`, `/api/download`) is **still unauthenticated** on Vercel. Login-protected replacements now exist as Edge Functions (`ai-tutor`, `learning-path`, `storage-presign`). Once the clients use them, delete `server.ts` and `api/`. Until then, anyone can call the legacy chat and upload routes without signing in.
- The mobile app has no release pipeline. Once `android/` and `ios/` exist (`flutter create`), add a workflow that builds a signed app bundle for Google Play (and TestFlight for iOS).
