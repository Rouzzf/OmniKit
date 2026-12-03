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

VERSION="${VERSION:-1.0.0}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"

echo "==> Building OmniKit ($CONFIG, universal=$UNIVERSAL, version=$VERSION ($BUILD_NUMBER))..."
BUILD_FLAGS=()
if [[ "${SWIFTPM_DISABLE_SANDBOX:-0}" == "1" ]]; then
  BUILD_FLAGS+=(--disable-sandbox)
fi
if [[ "$UNIVERSAL" == "1" ]]; then
  BUILD_FLAGS+=(--arch arm64 --arch x86_64)
fi

swift build -c "$CONFIG" "${BUILD_FLAGS[@]}"

BIN_DIR="$(swift build -c "$CONFIG" "${BUILD_FLAGS[@]}" --show-bin-path)"
BIN_PATH="$BIN_DIR/OmniKit"

APP_DIR="$ROOT_DIR/build/OmniKit.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

echo "==> Generating AppIcon.icns..."
swift "$ROOT_DIR/scripts/generate_icon.swift" "$RESOURCES_DIR/AppIcon.icns"

echo "==> Copying executable & writing Info.plist..."
cp "$BIN_PATH" "$MACOS_DIR/OmniKit"
chmod +x "$MACOS_DIR/OmniKit"

cat > "$CONTENTS_DIR/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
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
    <key>NSMicrophoneUsageDescription</key>
    <string>OmniKit 区域录屏开启「麦克风解说人声」时需要访问麦克风；仅在您主动开启录屏时采集。</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>OmniKit 需要自动化控制权限以读取当前访达窗口路径及执行右键快捷操作。</string>
    <key>NSCalendarsFullAccessUsageDescription</key>
    <string>OmniKit 极简日历需要读取系统日程，以便展示今日排期与一键加入线上会议。</string>
    <key>NSCalendarsUsageDescription</key>
    <string>OmniKit 极简日历需要读取系统日程，以便展示今日排期与一键加入线上会议。</string>
</dict>
</plist>
EOF

echo "==> Ad-hoc code signing..."
codesign --force --deep --sign - "$APP_DIR"

echo "==> Done: $APP_DIR"
