#!/usr/bin/env bash
# 编译并打包 DingDingNative.app
# 用法:
#   bash build.sh            # 编译 + 打包 + 安装到 ~/Applications
#   bash build.sh --run      # 打包后立刻启动

set -euo pipefail

APP_NAME="DingDingNative"
ROOT="$(cd "$(dirname "$0")" && pwd)"
BUILD_DIR="$ROOT/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
BIN_PATH="$BUILD_DIR/target/$APP_NAME"
INSTALL_DIR="$HOME/Applications"

echo "==> 清理旧产物"
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR/target"

echo "==> 收集源码"
SOURCES=$(find "$ROOT/Sources" -name '*.swift' | sort)
echo "$SOURCES" | sed "s|$ROOT/||"

echo "==> 编译（Swift, arm64, macOS 13+）"
xcrun swiftc \
    -O \
    -swift-version 5 \
    -target arm64-apple-macos13.0 \
    -o "$BIN_PATH" \
    $SOURCES \
    -framework AppKit \
    -framework SwiftUI \
    -framework Vision \
    -framework UserNotifications \
    -framework ServiceManagement

echo "==> 组装 .app bundle"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"
cp "$ROOT/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
chmod +x "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

echo "==> ad-hoc 签名（通知与开机自启需要有效签名）"
codesign --force --deep --sign - "$APP_BUNDLE"
codesign --verify --verbose "$APP_BUNDLE" 2>&1 | tail -2 || true

echo "==> 安装到 $INSTALL_DIR"
mkdir -p "$INSTALL_DIR"
pkill -f "$APP_NAME.app/Contents/MacOS/$APP_NAME" 2>/dev/null || true
rm -rf "$INSTALL_DIR/$APP_NAME.app"
cp -R "$APP_BUNDLE" "$INSTALL_DIR/$APP_NAME.app"

echo
echo "完成：$INSTALL_DIR/$APP_NAME.app"
echo "菜单栏会出现锤子图标；点开可打开设置窗口。"
echo "数据目录：$HOME/Library/Application Support/DingDingNative"

if [[ "${1:-}" == "--run" ]]; then
    echo "==> 启动 App"
    open "$INSTALL_DIR/$APP_NAME.app"
fi
