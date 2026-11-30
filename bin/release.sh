#!/bin/bash
set -euo pipefail

usage() {
  echo "usage: bin/release.sh mac <version>   notarized DMG on GitHub Releases, with an update feed"
  echo "       bin/release.sh ios             iPhone build to TestFlight"
  exit 64
}

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DERIVED="${STILL_DERIVED_DATA:-$HOME/Library/Developer/Xcode/DerivedData/Still-shared}"
DSYMS="$HOME/Library/Developer/Xcode/Archives/Still-dSYMs"
OP_ITEM="${STILL_OP_ASC_KEY_ITEM:-op://Home/colouring - App Store Connect API}"
REPO="anq-no-one/still"
TEAM_ID="R3XFQ7K885"
SPARKLE_BIN="$DERIVED/SwiftPM/artifacts/sparkle/Sparkle/bin"
BUILD_NUMBER="$(date -u +%Y%m%d%H%M)"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

read_api_key() {
  echo "-- App Store Connect key from 1Password"
  KEY_ID="$(op read "$OP_ITEM/APP_STORE_KEY_ID")"
  ISSUER_ID="$(op read "$OP_ITEM/APP_STORE_ISSUER_ID")"
  KEY_PATH="$WORK/AuthKey_$KEY_ID.p8"
  local content
  content="$(op read "$OP_ITEM/APP_STORE_KEY_CONTENT")"
  if [[ "$content" == *BEGIN* ]]; then printf '%s\n' "$content" >"$KEY_PATH"; else printf '%s' "$content" | base64 -d >"$KEY_PATH"; fi
  chmod 600 "$KEY_PATH"
  AUTH=(-allowProvisioningUpdates -authenticationKeyPath "$KEY_PATH" -authenticationKeyID "$KEY_ID" -authenticationKeyIssuerID "$ISSUER_ID")
}

export_options() {
  sed "s/\${STILL_TEAM_ID}/$TEAM_ID/" "$ROOT/Release/ExportOptions-$1.plist" >"$WORK/ExportOptions-$1.plist"
  echo "$WORK/ExportOptions-$1.plist"
}

archive() {
  local scheme="$1" destination="$2" version="$3"
  echo "-- archive $scheme $version ($BUILD_NUMBER)"
  xcodegen generate --spec "$ROOT/project.yml" --project "$ROOT" --quiet
  xcodebuild archive -project "$ROOT/Still.xcodeproj" -scheme "$scheme" -destination "$destination" \
    -archivePath "$WORK/$scheme.xcarchive" -derivedDataPath "$DERIVED" -clonedSourcePackagesDirPath "$DERIVED/SwiftPM" \
    -skipPackagePluginValidation -skipMacroValidation "${AUTH[@]}" \
    MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
    STILL_SENTRY_DSN="${STILL_SENTRY_DSN:-}" -quiet
  local kept="$DSYMS/$scheme-$version-$BUILD_NUMBER"
  mkdir -p "$kept"
  cp -R "$WORK/$scheme.xcarchive/dSYMs/." "$kept/"
  echo "-- dSYMs kept in $kept"
}

notarize() {
  echo "-- notarize $(basename "$1")"
  xcrun notarytool submit "$1" --key "$KEY_PATH" --key-id "$KEY_ID" --issuer "$ISSUER_ID" --wait --timeout 1h
  xcrun stapler staple "$2"
}

release_mac() {
  local version="$1" tag="v$1"
  [[ -z "$(git -C "$ROOT" status --porcelain)" ]] || { echo "!! commit your changes first: the release is tagged on HEAD"; exit 1; }
  git -C "$ROOT" fetch --tags --quiet
  local commit
  commit="$(git -C "$ROOT" rev-parse HEAD)"
  [[ -n "$(git -C "$ROOT" branch -r --contains "$commit")" ]] || { echo "!! push $commit first: the release is tagged on GitHub"; exit 1; }
  ! git -C "$ROOT" rev-parse -q --verify "refs/tags/$tag" >/dev/null || { echo "!! tag $tag exists"; exit 1; }
  read_api_key
  archive Still-macOS "generic/platform=macOS" "$version"

  echo "-- export with Developer ID, signed by the Account Holder's Xcode account"
  xcodebuild -exportArchive -archivePath "$WORK/Still-macOS.xcarchive" -exportPath "$WORK/export" \
    -exportOptionsPlist "$(export_options macOS)" -allowProvisioningUpdates
  local app="$WORK/export/Still.app"
  ditto -c -k --keepParent "$app" "$WORK/Still-app.zip"
  notarize "$WORK/Still-app.zip" "$app"

  echo "-- disk image"
  local dmg="$WORK/feed/Still-$version.dmg"
  mkdir -p "$WORK/dmg" "$WORK/feed"
  ditto "$app" "$WORK/dmg/Still.app"
  ln -s /Applications "$WORK/dmg/Applications"
  hdiutil create -volname Still -srcfolder "$WORK/dmg" -fs APFS -format UDZO -quiet "$dmg"
  local identity
  if identity="$(security find-identity -v -p codesigning | grep -o "Developer ID Application: [^\"]*($TEAM_ID)" | head -1)"; then
    codesign --sign "$identity" --timestamp "$dmg"
  fi
  notarize "$dmg" "$dmg"

  echo "-- update feed"
  "$SPARKLE_BIN/generate_appcast" --account still \
    --download-url-prefix "https://github.com/$REPO/releases/download/$tag/" \
    --full-release-notes-url "https://github.com/$REPO/releases/tag/$tag" "$WORK/feed"
  cp "$dmg" "$WORK/Still.dmg"
  ditto -c -k "$DSYMS/Still-macOS-$version-$BUILD_NUMBER" "$WORK/Still-$version-dSYMs.zip"

  echo "-- GitHub release $tag"
  gh release create "$tag" --repo "$REPO" --target "$commit" --title "Still $version" --generate-notes \
    "$dmg" "$WORK/Still.dmg" "$WORK/feed/appcast.xml" "$WORK/Still-$version-dSYMs.zip"
  git -C "$ROOT" fetch --tags --quiet
  echo "-- released: https://github.com/$REPO/releases/tag/$tag"
}

release_ios() {
  read_api_key
  local version
  version="$(grep -m1 'MARKETING_VERSION:' "$ROOT/project.yml" | grep -oE '[0-9.]+')"
  archive Still-iOS "generic/platform=iOS" "$version"
  echo "-- upload to TestFlight"
  local options
  options="$(export_options iOS)"
  plutil -replace destination -string upload "$options"
  xcodebuild -exportArchive -archivePath "$WORK/Still-iOS.xcarchive" -exportPath "$WORK/export" \
    -exportOptionsPlist "$options" "${AUTH[@]}"
  echo "-- uploaded Still $version ($BUILD_NUMBER); it shows in TestFlight after processing"
}

case "${1:-}" in
  mac) [[ $# -eq 2 ]] || usage; release_mac "$2" ;;
  ios) [[ $# -eq 1 ]] || usage; release_ios ;;
  *) usage ;;
esac
