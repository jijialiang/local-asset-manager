#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="素材管理器"
EXEC_NAME="AssetManager"
BUNDLE_ID="com.local.assetmanager"
BUILD_OUT="$PROJECT_DIR/dist"
APP_BUNDLE="$BUILD_OUT/${APP_NAME}.app"
INSTALL_DIR="/Applications"

echo "==> 1. 编译 Release 版本（arm64 原生）..."
cd "$PROJECT_DIR"
swift build -c release
BIN_PATH="$(swift build -c release --show-bin-path)/${EXEC_NAME}"

if [ ! -f "$BIN_PATH" ]; then
  echo "错误：未找到编译产物 $BIN_PATH" >&2
  exit 1
fi

echo "==> 2. 生成应用图标 AppIcon.icns..."
ICONSET_DIR="$BUILD_OUT/AppIcon.iconset"
rm -rf "$ICONSET_DIR" "$BUILD_OUT/AppIcon.icns"
mkdir -p "$BUILD_OUT"
swift "$PROJECT_DIR/scripts/generate_icon.swift" "$ICONSET_DIR"
iconutil -c icns "$ICONSET_DIR" -o "$BUILD_OUT/AppIcon.icns"

echo "==> 3. 组装 macOS 应用包 ${APP_NAME}.app..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/${EXEC_NAME}"
chmod +x "$APP_BUNDLE/Contents/MacOS/${EXEC_NAME}"
cp "$BUILD_OUT/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"

cat > "$APP_BUNDLE/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleExecutable</key>
    <string>${EXEC_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.productivity</string>
</dict>
</plist>
EOF

echo "==> 4. 执行本地签名（Ad-hoc）..."
codesign --force --deep --sign - "$APP_BUNDLE"

echo "==> 5. 安装到 ${INSTALL_DIR}/${APP_NAME}.app..."
if [ ! -w "$INSTALL_DIR" ]; then
  INSTALL_DIR="$HOME/Applications"
  mkdir -p "$INSTALL_DIR"
fi
rm -rf "${INSTALL_DIR}/${APP_NAME}.app"
cp -R "$APP_BUNDLE" "${INSTALL_DIR}/${APP_NAME}.app"
rm -rf "$ICONSET_DIR"

echo "==> 安装完成：${INSTALL_DIR}/${APP_NAME}.app"
