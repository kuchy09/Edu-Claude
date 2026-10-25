#!/usr/bin/env bash
# Applies infra/b2/cors-rules.json to the Backblaze B2 bucket (needed only for browser
# uploads/downloads straight to B2; the Flutter app does not need CORS).
#
# Run it by hand with a key that is allowed to modify the bucket:
#   B2_APPLICATION_KEY_ID=... B2_APPLICATION_KEY=... B2_BUCKET_NAME=... scripts/b2-apply-cors.sh
# Requires the b2 CLI (pip install b2). Edit the origin in infra/b2/cors-rules.json first.
set -euo pipefail
: "${B2_APPLICATION_KEY_ID:?}" "${B2_APPLICATION_KEY:?}" "${B2_BUCKET_NAME:?}"

if grep -q "REPLACE-WITH" infra/b2/cors-rules.json; then
  echo "Edit infra/b2/cors-rules.json and set your real origin(s) first." >&2
  exit 1
fi

b2 account authorize "$B2_APPLICATION_KEY_ID" "$B2_APPLICATION_KEY" > /dev/null
# Only CORS rules change; the bucket stays private.
b2 bucket update --cors-rules "$(cat infra/b2/cors-rules.json)" "$B2_BUCKET_NAME" allPrivate
echo "CORS rules applied to $B2_BUCKET_NAME."
