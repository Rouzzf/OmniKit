#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_PATH="$ROOT_DIR/build/OmniKit.app"
DMG_FILE_NAME="${DMG_NAME:-OmniKit.dmg}"
DMG_PATH="$ROOT_DIR/build/$DMG_FILE_NAME"
STAGING_DIR="$(mktemp -d /tmp/omnikit_dmg_stage.XXXXXX)"
RW_DMG="$(mktemp -u /tmp/omnikit_dmg_rw.XXXXXX).dmg"
MOUNT_DIR=""

cleanup() {
    if [[ -n "${MOUNT_DIR:-}" ]] && [[ -d "$MOUNT_DIR" ]]; then
        hdiutil detach "$MOUNT_DIR" -force >/dev/null 2>&1 || true
    fi
    rm -f "$RW_DMG"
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
cp -RP "$APP_PATH" "$STAGING_DIR/"
ln -s /Applications "$STAGING_DIR/Applications"

STAGING_MB="$(du -sm "$STAGING_DIR" | awk '{print $1}')"
IMG_SIZE_MB=$(( STAGING_MB + 128 ))

create_udzo_dmg() {
    rm -f "$DMG_PATH"
    if hdiutil create -volname "OmniKit" -srcfolder "$STAGING_DIR" -fs HFS+ -size "${IMG_SIZE_MB}m" -ov -format UDZO -imagekey zlib-level=9 "$DMG_PATH"; then
        return 0
    fi
    echo "==> Retrying DMG creation via explicit UDRW image (${IMG_SIZE_MB}m)..."
    rm -f "$RW_DMG" "$DMG_PATH"
    hdiutil create -volname "OmniKit" -size "${IMG_SIZE_MB}m" -fs HFS+ -type UDIF -ov "$RW_DMG"
    local mount_out
    mount_out="$(hdiutil attach -readwrite -nobrowse -noverify -noautoopen "$RW_DMG")"
    MOUNT_DIR="$(echo "$mount_out" | awk '/\/Volumes\/OmniKit/ {print substr($0, index($0, "/Volumes/"))}' | head -n 1)"
    if [[ -z "$MOUNT_DIR" ]] || [[ ! -d "$MOUNT_DIR" ]]; then
        echo "Error: Failed to mount temporary UDRW DMG." >&2
        return 1
    fi
    cp -RP "$STAGING_DIR"/. "$MOUNT_DIR/"
    sync
    hdiutil detach "$MOUNT_DIR" -quiet >/dev/null 2>&1 || hdiutil detach "$MOUNT_DIR" -force
    MOUNT_DIR=""
    hdiutil convert "$RW_DMG" -format UDZO -imagekey zlib-level=9 -o "$DMG_PATH"
}

rm -f "$DMG_PATH"

if [[ "${SKIP_DMG_STYLING:-0}" != "1" ]] && command -v osascript >/dev/null 2>&1; then
    if hdiutil create -volname "OmniKit" -srcfolder "$STAGING_DIR" -fs HFS+ -size "${IMG_SIZE_MB}m" -ov -format UDRW "$RW_DMG" >/dev/null 2>&1; then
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
            create_udzo_dmg
        fi
    else
        create_udzo_dmg
    fi
else
    create_udzo_dmg
fi

echo "==> Done: $DMG_PATH"
ls -lh "$DMG_PATH"
shasum -a 256 "$DMG_PATH"
