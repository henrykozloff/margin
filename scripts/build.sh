#!/usr/bin/env bash
# Builds Margin.app into build.noindex/Margin.app. Spotlight skips folders whose names end in
# .noindex, so builds don't turn up as extra copies of Margin in Spotlight or the Apps view.
#
#   scripts/build.sh            Debug build
#   scripts/build.sh Release    Release build
#
# The app is signed with the Developer ID set in project.yml, so macOS keeps its
# Accessibility permission from one build to the next. Two ways around that:
#
#   SIGN=adhoc scripts/build.sh   Ad-hoc signature. Works while the screen is locked,
#                                 when the keychain won't hand over the Developer ID key,
#                                 but macOS forgets the Accessibility grant on every build.
#   CODE_SIGNING_ALLOWED=NO ...   No signature at all.

set -euo pipefail
cd "$(dirname "$0")/.."

out=build.noindex
config="${1:-Debug}"
extra=()
if [ "${CODE_SIGNING_ALLOWED:-YES}" = "NO" ]; then
  extra+=(CODE_SIGNING_ALLOWED=NO)
elif [ "${SIGN:-}" = "adhoc" ]; then
  extra+=(CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM=)
fi

if command -v xcodegen >/dev/null && [ project.yml -nt Margin.xcodeproj/project.pbxproj ]; then
  xcodegen generate --quiet
fi

mkdir -p "$out"
status=0
xcodebuild \
  -project Margin.xcodeproj \
  -scheme Margin \
  -configuration "$config" \
  -derivedDataPath "$out/DerivedData" \
  -skipMacroValidation \
  -skipPackagePluginValidation \
  ${extra[@]+"${extra[@]}"} \
  build > "$out/xcodebuild.log" 2>&1 || status=$?
grep -E "error|warning: .*Margin/|BUILD (SUCCEEDED|FAILED)" "$out/xcodebuild.log" || true

app="$out/DerivedData/Build/Products/$config/Margin.app"
if [ "$status" -ne 0 ] || [ ! -d "$app" ]; then
  echo "Build failed. The full log is in $out/xcodebuild.log." >&2
  exit 1
fi
rm -rf "$out/Margin.app"
ditto "$app" "$out/Margin.app"
# Xcode registers each build with Launch Services as trusted. A Margin just copied into
# Applications isn't trusted until it's first opened, so until then macOS would prefer this
# build and leave Margin out of the Apps view. $out/Margin.app registers itself when opened.
/System/Library/Frameworks/CoreServices.framework/Versions/Current/Frameworks/LaunchServices.framework/Versions/Current/Support/lsregister \
  -u "$app" >/dev/null 2>&1 || true
echo "Built $out/Margin.app ($config)"
