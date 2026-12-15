#!/bin/bash
# 编译「语境词典」并打包成 .app（只需要安装了命令行工具 / Xcode Command Line Tools）
set -euo pipefail

cd "$(dirname "$0")"

APP_NAME="ContextDict"
BUILD_DIR="build"
APP="$BUILD_DIR/$APP_NAME.app"
ARCH="$(uname -m)"
TARGET="${ARCH}-apple-macos26.0"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

echo "==> 正在编译 (target: $TARGET)…"
swiftc \
  -O \
  -swift-version 5 \
  -parse-as-library \
  -target "$TARGET" \
  -framework SwiftUI \
  -framework AppKit \
  -framework Carbon \
  -framework CoreServices \
  -framework ApplicationServices \
  -framework Security \
  -framework Translation \
  -o "$APP/Contents/MacOS/$APP_NAME" \
  Sources/*.swift

echo "==> 进行 ad-hoc 签名…"
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true

echo "==> 构建完成：$APP"
echo "    运行：open $APP"
echo "    安装到 /Applications：./install.sh"
