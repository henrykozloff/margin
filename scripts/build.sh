#!/usr/bin/env bash
# Builds Margin.app into build/Margin.app.
#
#   scripts/build.sh            Debug build
#   scripts/build.sh Release    Release build
#
# The app is signed with the Developer ID set in project.yml, so macOS keeps its
# Accessibility permission from one build to the next. Without that certificate,
# build with CODE_SIGNING_ALLOWED=NO in the environment instead.

set -euo pipefail
cd "$(dirname "$0")/.."

config="${1:-Debug}"
extra=()
if [ "${CODE_SIGNING_ALLOWED:-YES}" = "NO" ]; then
  extra+=(CODE_SIGNING_ALLOWED=NO)
fi

if command -v xcodegen >/dev/null && [ project.yml -nt Margin.xcodeproj/project.pbxproj ]; then
  xcodegen generate --quiet
fi

xcodebuild \
  -project Margin.xcodeproj \
  -scheme Margin \
  -configuration "$config" \
  -derivedDataPath build/DerivedData \
  -skipMacroValidation \
  -skipPackagePluginValidation \
  ${extra[@]+"${extra[@]}"} \
  build | grep -E "error|warning: .*Margin/|BUILD (SUCCEEDED|FAILED)" || true

app="build/DerivedData/Build/Products/$config/Margin.app"
if [ ! -d "$app" ]; then
  echo "Build failed: no app at $app" >&2
  exit 1
fi
rm -rf build/Margin.app
ditto "$app" build/Margin.app
echo "Built build/Margin.app ($config)"
