#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

echo "deploy-site.sh is disabled in this fork: cicada.indaloop.app is the upstream site and share service. Deploy server/ to your own domain with wrangler, point this script at it, then re-enable it." >&2
exit 1

python3 scripts/site.py
if grep -q '"database_id": "00000000-0000-0000-0000-000000000000"' server/wrangler.jsonc; then
  echo "server/wrangler.jsonc has no database_id yet: run scripts/share-setup.sh first." >&2
  exit 1
fi
(cd server && wrangler d1 migrations apply cicada-share --remote && wrangler deploy)
curl -fsS -o /dev/null "https://cicada.indaloop.app/?deployed=$(date +%s)" && echo "Live: https://cicada.indaloop.app/"
curl -fsS "https://cicada.indaloop.app/api/v1/config" && echo
