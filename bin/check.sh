#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DERIVED="${STILL_DERIVED_DATA:-$HOME/Library/Developer/Xcode/DerivedData/Still-shared}"

cd "$ROOT"
echo "-- unit tests"
swift test --scratch-path "$DERIVED/SwiftPM" 2>&1 | grep -E "error:|✘|Test run" || true
swift test --scratch-path "$DERIVED/SwiftPM" --skip-build > /dev/null

echo "-- mcp helper answers without a library"
reply=$(echo '{"jsonrpc":"2.0","id":7,"method":"tools/list"}' | STILL_LIBRARY="$(mktemp -d)" "$DERIVED/SwiftPM/debug/still-mcp")
[[ "$reply" == *'"id":7'* && "$reply" == *'search_transcripts'* ]]

echo "-- apps"
xcodegen generate --spec project.yml --quiet
for target in "Still-macOS platform=macOS,arch=arm64" "Still-iOS generic/platform=iOS Simulator"; do
  scheme="${target%% *}"
  xcodebuild build -project Still.xcodeproj -scheme "$scheme" -destination "${target#* }" \
    -derivedDataPath "$DERIVED" -clonedSourcePackagesDirPath "$DERIVED/SwiftPM" \
    -skipPackagePluginValidation -skipMacroValidation CODE_SIGNING_ALLOWED=NO -quiet
  echo "built $scheme"
done
echo "All checks passed."
