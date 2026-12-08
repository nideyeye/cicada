#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=${1:?usage: scripts/release_platforms.sh <version>}
# This fork ships the Mac app only; the ports still build in their own trees.
# Re-enable a platform by printing it here and clearing its job gates in .github/workflows/release.yml.
echo mac
