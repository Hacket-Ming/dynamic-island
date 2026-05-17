#!/usr/bin/env bash
# Build DynamicIsland.app — a proper macOS .app bundle.
# The bare CLI binary works too, but a real .app bundle is what supports
# Launch-at-Login (future) and shows up correctly in System Settings → Login Items.
set -euo pipefail

cd "$(dirname "$0")/.."

APP_NAME="DynamicIsland"
DISPLAY_NAME="Dynamic Island"
BUNDLE_ID="com.local.dynamic-island"
VERSION="0.1.0"
BUILD="1"
MIN_OS="13.0"

OUT_DIR="build"
APP_DIR="${OUT_DIR}/${APP_NAME}.app"
BIN_SRC=".build/release/${APP_NAME}"

echo "==> swift build -c release"
swift build -c release

if [[ ! -f "${BIN_SRC}" ]]; then
    echo "Error: binary not found at ${BIN_SRC}" >&2
    exit 1
fi

echo "==> Assembling ${APP_DIR}"
rm -rf "${APP_DIR}"
mkdir -p "${APP_DIR}/Contents/MacOS"
mkdir -p "${APP_DIR}/Contents/Resources"
cp "${BIN_SRC}" "${APP_DIR}/Contents/MacOS/${APP_NAME}"

cat > "${APP_DIR}/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key>
    <string>${DISPLAY_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD}</string>
    <key>LSMinimumSystemVersion</key>
    <string>${MIN_OS}</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

echo "==> Ad-hoc codesign"
codesign --force --deep --sign - "${APP_DIR}"

echo
echo "Built: ${APP_DIR}"
echo "Run:     open ${APP_DIR}"
echo "Install: cp -R ${APP_DIR} /Applications/ && open /Applications/${APP_NAME}.app"
