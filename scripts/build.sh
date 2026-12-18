#!/usr/bin/env bash
# Builds Margin.app into build/Margin.app.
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

mkdir -p build
status=0
xcodebuild \
  -project Margin.xcodeproj \
  -scheme Margin \
  -configuration "$config" \
  -derivedDataPath build/DerivedData \
  -skipMacroValidation \
  -skipPackagePluginValidation \
  ${extra[@]+"${extra[@]}"} \
  build > build/xcodebuild.log 2>&1 || status=$?
grep -E "error|warning: .*Margin/|BUILD (SUCCEEDED|FAILED)" build/xcodebuild.log || true

app="build/DerivedData/Build/Products/$config/Margin.app"
if [ "$status" -ne 0 ] || [ ! -d "$app" ]; then
  echo "Build failed. The full log is in build/xcodebuild.log." >&2
  exit 1
fi
rm -rf build/Margin.app
ditto "$app" build/Margin.app
# Xcode registers each build with Launch Services as trusted. A Margin just copied into
# Applications isn't trusted until it's first opened, so until then macOS would prefer this
# build and leave Margin out of the Apps view. build/Margin.app registers itself when opened.
/System/Library/Frameworks/CoreServices.framework/Versions/Current/Frameworks/LaunchServices.framework/Versions/Current/Support/lsregister \
  -u "$app" >/dev/null 2>&1 || true
echo "Built build/Margin.app ($config)"
