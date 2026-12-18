#!/usr/bin/env bash
# Builds the release .dmg on this Mac the way .github/workflows/release.yml does: archive a
# Release build, export it signed with the Developer ID in your keychain, then pack the .dmg
# and sign it.
#
#   scripts/release/local-dmg.sh
#   NOTARY_PROFILE=margin-notary scripts/release/local-dmg.sh
#
# With NOTARY_PROFILE, the .dmg also goes to Apple's notary service and gets its ticket
# stapled, using credentials saved once with `xcrun notarytool store-credentials` (see
# docs/RELEASING.md). Without it, Gatekeeper calls the .dmg unnotarized.
#
# The result is build.noindex/release/Margin-<version>.dmg, with a .sha256 beside it. The screen has
# to be unlocked, or the keychain won't hand codesign the Developer ID key.

set -euo pipefail
cd "$(dirname "$0")/../.."

version="$(sed -nE 's/^ *MARKETING_VERSION: *"?([^"]*)"?.*/\1/p' project.yml | head -1)"
build="$(sed -nE 's/^ *CURRENT_PROJECT_VERSION: *"?([^"]*)"?.*/\1/p' project.yml | head -1)"
out=build.noindex/release
rm -rf "$out"
mkdir -p "$out"

identity="$(security find-identity -v -p codesigning | grep 'Developer ID Application' | head -1 | sed -E 's/.*"(.*)"/\1/' || true)"
if [ -z "$identity" ]; then
  echo "No 'Developer ID Application' identity in the keychain." >&2
  exit 1
fi
team="$(sed -E 's/.*\(([A-Z0-9]{10})\)$/\1/' <<<"$identity")"
echo "Signing as $identity"

if ! xcodebuild archive \
    -project Margin.xcodeproj \
    -scheme Margin \
    -configuration Release \
    -destination "generic/platform=macOS" \
    -archivePath "$out/Margin.xcarchive" \
    -derivedDataPath build.noindex/DerivedData-release \
    -skipMacroValidation \
    -skipPackagePluginValidation \
    MARKETING_VERSION="$version" \
    CURRENT_PROJECT_VERSION="${build:-1}" \
    CODE_SIGN_STYLE=Manual \
    CODE_SIGN_IDENTITY="$identity" \
    DEVELOPMENT_TEAM="$team" \
    ENABLE_HARDENED_RUNTIME=YES \
    OTHER_CODE_SIGN_FLAGS="--timestamp" > "$out/archive.log" 2>&1; then
  tail -30 "$out/archive.log"
  echo "Archiving failed. The full log is in $out/archive.log." >&2
  exit 1
fi
echo "Archived"

cat > "$out/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>developer-id</string>
  <key>signingStyle</key><string>manual</string>
  <key>teamID</key><string>$team</string>
  <key>signingCertificate</key><string>Developer ID Application</string>
</dict>
</plist>
PLIST

if ! xcodebuild -exportArchive \
    -archivePath "$out/Margin.xcarchive" \
    -exportOptionsPlist "$out/ExportOptions.plist" \
    -exportPath "$out/export" > "$out/export.log" 2>&1; then
  tail -30 "$out/export.log"
  echo "Exporting failed. The full log is in $out/export.log." >&2
  exit 1
fi

app="$out/export/Margin.app"
codesign --verify --deep --strict --verbose=2 "$app"

dmg="$out/Margin-$version.dmg"
scripts/release/make-dmg.sh "$app" "$dmg" Margin
codesign --sign "$identity" --timestamp "$dmg"
codesign --verify --verbose=2 "$dmg"

if [ -n "${NOTARY_PROFILE:-}" ]; then
  echo "Sending the .dmg to Apple's notary service. This usually takes a few minutes."
  xcrun notarytool submit "$dmg" --keychain-profile "$NOTARY_PROFILE" --wait --timeout 30m \
    --output-format json > "$out/notary.json" || true
  status="$(plutil -extract status raw "$out/notary.json" 2>/dev/null || true)"
  if [ "$status" != "Accepted" ]; then
    id="$(plutil -extract id raw "$out/notary.json" 2>/dev/null || true)"
    echo "Notarization status was '$status'." >&2
    [ -n "$id" ] && xcrun notarytool log "$id" --keychain-profile "$NOTARY_PROFILE" >&2
    exit 1
  fi
  xcrun stapler staple "$dmg"
  xcrun stapler validate "$dmg"
  # The app inside was notarized with the .dmg, so it can carry its own ticket too.
  xcrun stapler staple "$app"
  spctl --assess --type open --context context:primary-signature --verbose=2 "$dmg"
  spctl --assess --type execute --verbose=2 "$app"
  echo "Notarized and stapled."
fi

# Xcode registers the copies it builds here with Launch Services as trusted. A Margin just
# copied into Applications isn't trusted until it's first opened, so until then macOS would
# prefer one of these and leave Margin out of the Apps view. Forget them.
lsregister=/System/Library/Frameworks/CoreServices.framework/Versions/Current/Frameworks/LaunchServices.framework/Versions/Current/Support/lsregister
find build.noindex/DerivedData-release "$out" -name Margin.app -type d -prune -print0 2>/dev/null |
  while IFS= read -r -d '' copy; do "$lsregister" -u "$copy" >/dev/null 2>&1 || true; done || true

(cd "$out" && shasum -a 256 "$(basename "$dmg")") > "$dmg.sha256"
echo "Done: $dmg"
