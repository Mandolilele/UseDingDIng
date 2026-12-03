#!/usr/bin/env bash
# DingDing Clicker App 打包脚本
# 用法: bash build_app.sh

set -euo pipefail

APP_NAME="DingDing"
DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$DIR"

PYTHON="${PYTHON:-/opt/anaconda3/bin/python}"

echo "==> 清理旧的打包产物"
rm -rf build dist "${APP_NAME}.spec" "${APP_NAME}.app"

echo "==> 安装依赖"
"$PYTHON" -m pip install pyinstaller rumps psutil Pillow pytesseract 2>&1 | tail -3

echo "==> PyInstaller 打包"
"$PYTHON" -m PyInstaller \
    --noconfirm \
    --windowed \
    --name "$APP_NAME" \
    --hidden-import rumps \
    --hidden-import dingding \
    --add-data "dingding.py:." \
    dingding_app.py

echo "==> 打包完成: dist/${APP_NAME}.app"
ls -lh dist/
echo
echo "手动运行: open dist/${APP_NAME}.app"
echo "开发模式: $PYTHON dingding_app.py"
