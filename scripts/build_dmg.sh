#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_PATH="$ROOT_DIR/build/OmniKit.app"
DMG_FILE_NAME="${DMG_NAME:-OmniKit.dmg}"
DMG_PATH="$ROOT_DIR/build/$DMG_FILE_NAME"
STAGING_DIR="$(mktemp -d /tmp/omnikit_dmg_stage.XXXXXX)"

cleanup() {
    if [[ -n "${MOUNT_DIR:-}" ]] && [[ -d "$MOUNT_DIR" ]]; then
        hdiutil detach "$MOUNT_DIR" -force >/dev/null 2>&1 || true
    fi
    rm -rf "$STAGING_DIR"
}
trap cleanup EXIT

if [[ "${1:-}" != "--skip-build" ]]; then
    bash "$ROOT_DIR/scripts/build_app.sh" "$@"
fi

if [[ ! -d "$APP_PATH" ]]; then
    echo "Error: $APP_PATH not found. Run build_app.sh first." >&2
    exit 1
fi

echo "==> Staging $DMG_FILE_NAME..."
cp -R "$APP_PATH" "$STAGING_DIR/"
ln -s /Applications "$STAGING_DIR/Applications"

rm -f "$DMG_PATH"

if [[ "${SKIP_DMG_STYLING:-0}" != "1" ]] && command -v osascript >/dev/null 2>&1; then
    RW_DMG="$STAGING_DIR/rw.dmg"
    if hdiutil create -volname "OmniKit" -srcfolder "$STAGING_DIR" -ov -format UDRW "$RW_DMG" >/dev/null 2>&1; then
        MOUNT_OUTPUT="$(hdiutil attach -readwrite -noverify -noautoopen "$RW_DMG" 2>/dev/null || true)"
        MOUNT_DIR="$(echo "$MOUNT_OUTPUT" | awk '/\/Volumes\/OmniKit/ {print substr($0, index($0, "/Volumes/"))}' | head -n 1)"
        if [[ -n "$MOUNT_DIR" ]] && [[ -d "$MOUNT_DIR" ]]; then
            osascript << 'APPLESCRIPT' >/dev/null 2>&1 || true
tell application "Finder"
    tell disk "OmniKit"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {240, 180, 780, 520}
        set viewOptions to the icon view options of container window
        set arrangement of viewOptions to not arranged
        set icon size of viewOptions to 96
        set position of item "OmniKit.app" of container window to {155, 165}
        set position of item "Applications" of container window to {385, 165}
        close
        open
        update without registering applications
        delay 1
    end tell
end tell
APPLESCRIPT
            sync
            hdiutil detach "$MOUNT_DIR" -quiet >/dev/null 2>&1 || hdiutil detach "$MOUNT_DIR" -force >/dev/null 2>&1 || true
            MOUNT_DIR=""
            hdiutil convert "$RW_DMG" -format UDZO -imagekey zlib-level=9 -o "$DMG_PATH"
        else
            hdiutil create -volname "OmniKit" -srcfolder "$STAGING_DIR" -ov -format UDZO "$DMG_PATH"
        fi
    else
        hdiutil create -volname "OmniKit" -srcfolder "$STAGING_DIR" -ov -format UDZO "$DMG_PATH"
    fi
else
    hdiutil create -volname "OmniKit" -srcfolder "$STAGING_DIR" -ov -format UDZO "$DMG_PATH"
fi

echo "==> Done: $DMG_PATH"
ls -lh "$DMG_PATH"
shasum -a 256 "$DMG_PATH"
