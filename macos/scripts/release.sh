#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
MACOS_DIR="$ROOT/macos"
BUILD_DIR="$MACOS_DIR/build"
ARCHIVE_PATH="$BUILD_DIR/Typurr.xcarchive"
EXPORT_DIR="$BUILD_DIR/export"
STAGE_DIR="$BUILD_DIR/dmg-stage"
DMG_PATH="$BUILD_DIR/Typurr.dmg"

mkdir -p "$BUILD_DIR"
rm -rf "$ARCHIVE_PATH" "$EXPORT_DIR" "$STAGE_DIR" "$DMG_PATH"

echo "==> Syncing art assets"
"$MACOS_DIR/scripts/sync-art.sh"

echo "==> Generating Xcode project"
(cd "$MACOS_DIR" && xcodegen generate)

# Pick signing identity:
# 1. Explicit SIGN_IDENTITY env var
# 2. Installed "Developer ID Application" certificate (for public distribution + notarization)
# 3. Installed "Apple Development" certificate (stable signature for local Input Monitoring grant)
# 4. Ad-hoc "-" fallback
SIGN_IDENTITY="${SIGN_IDENTITY:-}"
IS_DEVELOPER_ID=0

if [[ -z "$SIGN_IDENTITY" ]]; then
  DEV_ID="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Developer ID Application:/ {print $2; exit}' || true)"
  if [[ -n "$DEV_ID" ]]; then
    SIGN_IDENTITY="$DEV_ID"
    IS_DEVELOPER_ID=1
  else
    APPLE_DEV="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development:/ {print $2; exit}' || true)"
    if [[ -n "$APPLE_DEV" ]]; then
      SIGN_IDENTITY="$APPLE_DEV"
    else
      SIGN_IDENTITY="-"
    fi
  fi
elif [[ "$SIGN_IDENTITY" == *"Developer ID Application"* ]]; then
  IS_DEVELOPER_ID=1
fi

echo "==> Signing identity: $SIGN_IDENTITY"

HARDENED_FLAG="YES"
if [[ "$SIGN_IDENTITY" == "-" ]]; then
  HARDENED_FLAG="NO"
fi

echo "==> Archiving universal Release build (arm64 + x86_64)"
(
  cd "$MACOS_DIR"
  xcodebuild \
    -scheme Typurr \
    -configuration Release \
    -archivePath "$ARCHIVE_PATH" \
    -derivedDataPath "$BUILD_DIR/DerivedDataRelease" \
    ARCHS="arm64 x86_64" \
    ONLY_ACTIVE_ARCH=NO \
    CODE_SIGN_STYLE=Manual \
    CODE_SIGN_IDENTITY="$SIGN_IDENTITY" \
    ENABLE_HARDENED_RUNTIME="$HARDENED_FLAG" \
    archive
)

APP_PATH=""
if [[ "$IS_DEVELOPER_ID" -eq 1 && -f "$MACOS_DIR/scripts/ExportOptions.plist" ]]; then
  echo "==> Exporting Developer ID signed app"
  mkdir -p "$EXPORT_DIR"
  (
    cd "$MACOS_DIR"
    xcodebuild -exportArchive \
      -archivePath "$ARCHIVE_PATH" \
      -exportOptionsPlist "$MACOS_DIR/scripts/ExportOptions.plist" \
      -exportPath "$EXPORT_DIR"
  )
  APP_PATH="$EXPORT_DIR/Typurr.app"
else
  echo "==> Extracting app from archive (development/local signing)"
  mkdir -p "$EXPORT_DIR"
  cp -R "$ARCHIVE_PATH/Products/Applications/Typurr.app" "$EXPORT_DIR/Typurr.app"
  APP_PATH="$EXPORT_DIR/Typurr.app"
fi

echo "==> Verifying architecture and signature"
lipo -info "$APP_PATH/Contents/MacOS/Typurr"
codesign --verify --deep --strict --verbose=2 "$APP_PATH"

echo "==> Packaging DMG at $DMG_PATH"
mkdir -p "$STAGE_DIR"
cp -R "$APP_PATH" "$STAGE_DIR/Typurr.app"
ln -s /Applications "$STAGE_DIR/Applications"

hdiutil create \
  -volname "Typurr" \
  -srcfolder "$STAGE_DIR" \
  -ov \
  -format UDZO \
  "$DMG_PATH"

if [[ "$IS_DEVELOPER_ID" -eq 1 ]]; then
  echo "==> Signing DMG with Developer ID"
  codesign --force --sign "$SIGN_IDENTITY" --timestamp "$DMG_PATH"
  if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    echo "==> Notarizing DMG using profile $NOTARY_PROFILE"
    xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG_PATH"
  else
    echo "NOTE: Set NOTARY_PROFILE=<keychain-profile> to notarize and staple automatically."
  fi
else
  echo "NOTE: Built with non-Developer-ID identity ($SIGN_IDENTITY); notarization skipped."
fi

echo "==> Done: $DMG_PATH"
ls -lh "$DMG_PATH"
