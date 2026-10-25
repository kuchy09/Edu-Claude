#!/usr/bin/env bash
# Vercel "Ignored Build Step" (see vercel.json): exit 0 = skip the build, exit 1 = build.
# Only rebuild the web app when files it actually uses changed; changes limited to
# mobile/, supabase/ or docs/ don't need a new Vercel deployment.
set -u

prev="${VERCEL_GIT_PREVIOUS_SHA:-}"

# No previous deployment, or its commit isn't available in this clone: build to be safe.
if [ -z "$prev" ] || ! git cat-file -e "${prev}^{commit}" 2>/dev/null; then
  exit 1
fi

if git diff --quiet "$prev" HEAD -- \
  src api server server.ts setup-admin.ts index.html public \
  package.json package-lock.json tsconfig.json vite.config.ts \
  vercel.json scripts/vercel-ignore.sh; then
  echo "No web-app changes since the last deployment; skipping build."
  exit 0
fi
exit 1
