#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ART_DIR="$ROOT/art"
RES_DIR="$ROOT/macos/Typurr/Resources"
DATA_DIR="$RES_DIR/Data"
ASSETS_DIR="$RES_DIR/Assets.xcassets"

mkdir -p "$DATA_DIR" "$ASSETS_DIR"

# Sync JSON data files
rm -f "$DATA_DIR"/*.json
cp "$ART_DIR"/data/*.json "$DATA_DIR/"

# Sync Assets.xcassets root Contents.json
cat > "$ASSETS_DIR/Contents.json" <<'JSON'
{
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
JSON

# Sync AppIcon and MenuBar template icon sets
rm -rf "$ASSETS_DIR/AppIcon.appiconset" \
       "$ASSETS_DIR/MenuBarIcon.imageset" \
       "$ASSETS_DIR/MenuBarIconPrivacy.imageset"

cp -R "$ART_DIR/icon/AppIcon.appiconset" "$ASSETS_DIR/AppIcon.appiconset"
cp -R "$ART_DIR/menubar/MenuBarIcon.imageset" "$ASSETS_DIR/MenuBarIcon.imageset"
cp -R "$ART_DIR/menubar/MenuBarIconPrivacy.imageset" "$ASSETS_DIR/MenuBarIconPrivacy.imageset"

echo "Synced art data and asset catalogs into $RES_DIR"
