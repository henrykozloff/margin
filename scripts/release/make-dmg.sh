#!/usr/bin/env bash
# Packs a signed .app into a compressed .dmg with a shortcut to /Applications,
# so people can drag the app across to install it.
#
# Usage: scripts/release/make-dmg.sh <path/to/App.app> <output.dmg> [volume name]
#
# Works the same on a Mac and on the GitHub runner. Signing and notarizing the
# .dmg happen afterwards (see .github/workflows/release.yml).

set -euo pipefail

app="${1:?path to the .app}"
dmg="${2:?path for the output .dmg}"
volume="${3:-$(basename "$app" .app)}"

if [ ! -d "$app" ]; then
  echo "No app found at $app" >&2
  exit 1
fi

staging="$(mktemp -d)"
trap 'rm -rf "$staging"' EXIT

ditto "$app" "$staging/$(basename "$app")"
ln -s /Applications "$staging/Applications"

rm -f "$dmg"
hdiutil create \
  -volname "$volume" \
  -srcfolder "$staging" \
  -fs HFS+ \
  -format UDZO \
  -imagekey zlib-level=9 \
  -ov \
  "$dmg"

echo "Made $dmg"
