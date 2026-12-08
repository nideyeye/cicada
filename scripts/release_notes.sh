#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=${1:?usage: scripts/release_notes.sh <version>}
awk -v v="$VERSION" '
  /^## / { on = ($2 == v) ; next }
  # Only the platforms this release ships (the Mac app): drop the other groups from the section.
  on && /^### / { keep = ($0 == "### Mac") }
  on && (!/^### / || keep) { print }
' CHANGELOG.md | sed -e :a -e '/^\n*$/{$d;N;ba' -e '}'
PREV=$(awk -v v="$VERSION" '/^## / { if (seen) { print $2; exit } if ($2 == v) seen = 1 }' CHANGELOG.md)
echo
echo "---"
echo
[[ -n "$PREV" ]] && echo "**Full changelog**: https://github.com/nideyeye/cicada/compare/v$PREV...v$VERSION" && echo
echo "更新说明：https://github.com/nideyeye/cicada/releases"
echo
for p in ${PLATFORMS:-$(scripts/release_platforms.sh "$VERSION")}; do
  sed "s/<version>/$VERSION/g" ".github/release-notes-$p.md"
done
