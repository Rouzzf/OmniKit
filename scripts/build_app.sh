#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

CONFIG="release"
UNIVERSAL=0

for arg in "$@"; do
  case "$arg" in
    --debug)
      CONFIG="debug"
      ;;
    --universal)
      UNIVERSAL=1
      ;;
  esac
done

VERSION="${VERSION:-3.0.0}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"

echo "==> Building OmniKit ($CONFIG, universal=$UNIVERSAL, version=$VERSION ($BUILD_NUMBER))..."
BUILD_FLAGS=()
if [[ "${SWIFTPM_DISABLE_SANDBOX:-0}" == "1" ]]; then
  BUILD_FLAGS+=(--disable-sandbox)
fi
if [[ "$UNIVERSAL" == "1" ]]; then
  BUILD_FLAGS+=(--arch arm64 --arch x86_64)
fi

swift build -c "$CONFIG" ${BUILD_FLAGS[@]+"${BUILD_FLAGS[@]}"}

BIN_DIR="$(swift build -c "$CONFIG" ${BUILD_FLAGS[@]+"${BUILD_FLAGS[@]}"} --show-bin-path)"
BIN_PATH="$BIN_DIR/OmniKit"

APP_DIR="$ROOT_DIR/build/OmniKit.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

echo "==> Generating AppIcon.icns..."
swift "$ROOT_DIR/scripts/generate_icon.swift" "$RESOURCES_DIR/AppIcon.icns"

echo "==> Copying executable, SwiftPM resource bundle & writing Info.plist..."
cp "$BIN_PATH" "$MACOS_DIR/OmniKit"
chmod +x "$MACOS_DIR/OmniKit"

CORE_BUNDLE="$BIN_DIR/OmniKit_OmniKitCore.bundle"
if [[ ! -d "$CORE_BUNDLE" ]]; then
  CORE_BUNDLE="$(find "$ROOT_DIR/.build" -name "OmniKit_OmniKitCore.bundle" -type d | head -n 1 || true)"
fi
if [[ -z "$CORE_BUNDLE" ]] || [[ ! -d "$CORE_BUNDLE" ]]; then
  echo "Error: OmniKit_OmniKitCore.bundle not found in $BIN_DIR" >&2
  exit 1
fi
cp -R "$CORE_BUNDLE" "$RESOURCES_DIR/OmniKit_OmniKitCore.bundle"

for lproj in "$ROOT_DIR"/Sources/OmniKitCore/Resources/*.lproj; do
  if [[ -f "$lproj/InfoPlist.strings" ]]; then
    lang_dir="$RESOURCES_DIR/$(basename "$lproj")"
    mkdir -p "$lang_dir"
    cp "$lproj/InfoPlist.strings" "$lang_dir/InfoPlist.strings"
  fi
done

cat > "$CONTENTS_DIR/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>zh-Hans</string>
        <string>zh-Hant</string>
        <string>en</string>
        <string>ja</string>
        <string>ko</string>
        <string>es</string>
    </array>
    <key>CFBundleDisplayName</key>
    <string>OmniKit</string>
    <key>CFBundleExecutable</key>
    <string>OmniKit</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.omnikit.app</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>OmniKit</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSScreenCaptureUsageDescription</key>
    <string>OmniKit 需要屏幕录制权限以提供区域截图、桌面贴图、区域录屏与 OCR 文字识别功能。</string>
    <key>NSLocalNetworkUsageDescription</key>
    <string>OmniKit 局域网快传开启后，需要访问本地网络以便与同一局域网内的手机或其他设备互传文件；服务器仅在您主动开启时运行，并受 PIN 码保护。</string>
    <key>NSCameraUsageDescription</key>
    <string>OmniKit 仅在录屏开启「摄像头画中画气泡」时使用摄像头叠加本地演示画面并写入录屏，绝不后台偷拍或上传。</string>
    <key>NSMicrophoneUsageDescription</key>
    <string>OmniKit 区域录屏开启「麦克风解说人声」时需要访问麦克风；仅在您主动开启录屏时采集。</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>OmniKit 需要自动化控制权限以读取当前访达窗口路径及执行右键快捷操作。</string>
    <key>NSCalendarsFullAccessUsageDescription</key>
    <string>OmniKit 极简日历需要读取系统日程，以便展示今日排期与一键加入线上会议。</string>
    <key>NSCalendarsUsageDescription</key>
    <string>OmniKit 极简日历需要读取系统日程，以便展示今日排期与一键加入线上会议。</string>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleURLName</key>
            <string>com.omnikit.app.deeplink</string>
            <key>CFBundleURLSchemes</key>
            <array>
                <string>omnikit</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
EOF

LOCAL_CERT_NAME="${OMNIKIT_LOCAL_CERT_NAME:-OmniKit Local Dev}"
SIGN_IDENTITY="${OMNIKIT_CODESIGN_IDENTITY:-}"

if [[ -z "$SIGN_IDENTITY" ]] && [[ "${CI:-}" != "true" ]] && command -v security >/dev/null 2>&1; then
  SIGN_IDENTITY="$(
    security find-identity -v -p codesigning 2>/dev/null \
      | awk -F'"' '/Developer ID Application:/ { print $2; exit }'
  )"
  if [[ -z "$SIGN_IDENTITY" ]]; then
    SIGN_IDENTITY="$(
      security find-identity -v -p codesigning 2>/dev/null \
        | awk -F'"' '/Apple Development:/ { print $2; exit }'
    )"
  fi
  if [[ -z "$SIGN_IDENTITY" ]]; then
    SIGN_IDENTITY="$(
      security find-identity -v -p codesigning 2>/dev/null \
        | grep -F "\"$LOCAL_CERT_NAME\"" \
        | awk -F'"' '{ print $2; exit }' \
        || true
    )"
  fi
fi

if [[ -n "$SIGN_IDENTITY" ]] && [[ "$SIGN_IDENTITY" != "-" ]]; then
  if [[ "$SIGN_IDENTITY" == *"Developer ID Application"* ]]; then
    echo "==> Code signing with Developer ID ($SIGN_IDENTITY, hardened runtime)..."
    codesign --force --deep --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP_DIR"
  else
    echo "==> Code signing with local certificate ($SIGN_IDENTITY)..."
    codesign --force --deep --sign "$SIGN_IDENTITY" "$APP_DIR"
  fi
else
  echo "==> Ad-hoc code signing (tip: run bash scripts/setup_local_codesign.sh once to keep macOS TCC permissions across local rebuilds)..."
  codesign --force --deep --sign - "$APP_DIR"
fi

echo "==> Done: $APP_DIR"
