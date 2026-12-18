#!/usr/bin/env bash
# Packs a signed .app into a compressed .dmg. Opening it shows the app beside a shortcut to
# /Applications, on a page that says to drag one onto the other (Branding/dmg, drawn by
# scripts/release/dmg-background.swift).
#
# Usage: scripts/release/make-dmg.sh <path/to/App.app> <output.dmg> [volume name]
#
# dmgbuild lays out the window by writing the .DS_Store itself instead of scripting Finder,
# so this works the same on a Mac and on the GitHub runner, with no permission prompts. It's
# installed on first use into build.noindex/tools/dmgbuild-venv, pinned by hash in
# dmg-requirements.txt. Signing and notarizing the .dmg happen afterwards (see local-dmg.sh
# and .github/workflows/release.yml).

set -euo pipefail

app="${1:?path to the .app}"
dmg="${2:?path for the output .dmg}"
volume="${3:-$(basename "$app" .app)}"
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"

if [ ! -d "$app" ]; then
  echo "No app found at $app" >&2
  exit 1
fi
app="$(cd "$(dirname "$app")" && pwd)/$(basename "$app")"

venv="$root/build.noindex/tools/dmgbuild-venv"
if ! cmp -s "$here/dmg-requirements.txt" "$venv/requirements.txt"; then
  rm -rf "$venv"
  python3 -m venv "$venv"
  "$venv/bin/python" -m pip install --quiet --disable-pip-version-check --require-hashes \
    -r "$here/dmg-requirements.txt"
  cp "$here/dmg-requirements.txt" "$venv/requirements.txt"
fi

rm -f "$dmg"
"$venv/bin/dmgbuild" \
  -s "$here/dmg-settings.py" \
  -D app="$app" \
  -D background="$root/Branding/dmg/background.png" \
  "$volume" "$dmg"

echo "Made $dmg"
