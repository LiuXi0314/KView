#!/bin/bash
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
APP_SRC="$DIR/KView.app"
APP_DST="/Applications/KView.app"
OLD_APP="/Applications/KMark.app"

if [ ! -d "$APP_SRC" ]; then
    echo "未找到 $APP_SRC，请先运行 build_app.sh 编译。"
    exit 1
fi

if [ -d "$OLD_APP" ]; then
    rm -rf "$OLD_APP"
fi

rm -rf "$APP_DST"
cp -R "$APP_SRC" "$APP_DST"
xattr -dr com.apple.quarantine "$APP_DST" 2>/dev/null || true

CLI_SRC="$APP_DST/Contents/Resources/kview"
if [ -x "$CLI_SRC" ]; then
    if [ -d "/usr/local/bin" ] && [ -w "/usr/local/bin" ]; then
        ln -sf "$CLI_SRC" "/usr/local/bin/kview"
        echo "✅ 已配置终端命令行工具：/usr/local/bin/kview"
    else
        mkdir -p "$HOME/.local/bin"
        ln -sf "$CLI_SRC" "$HOME/.local/bin/kview"
        echo "✅ 已配置终端命令行工具：$HOME/.local/bin/kview（请确保 ~/.local/bin 在 PATH 中）"
    fi
fi

echo "✅ KView 已安装到 /Applications/KView.app，正在启动..."
open "$APP_DST"
