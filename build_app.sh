#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="KView"
APP_BUNDLE="$PROJECT_DIR/${APP_NAME}.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
SDK_PATH="$(xcrun --show-sdk-path)"
ARCH="$(uname -m)"
MIN_MACOS="13.0"
TARGET_TRIPLE="${ARCH}-apple-macos${MIN_MACOS}"
MODULE_CACHE="${SWIFTC_MODULE_CACHE:-/tmp/kview-swift-module-cache}"

cd "$PROJECT_DIR"

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

echo "Compiling ${APP_NAME} with swiftc (target: ${TARGET_TRIPLE})..."
swiftc \
    -O \
    -module-cache-path "$MODULE_CACHE" \
    -swift-version 5 \
    -target "$TARGET_TRIPLE" \
    -sdk "$SDK_PATH" \
    -parse-as-library \
    -framework SwiftUI \
    -framework AppKit \
    -framework WebKit \
    -framework PDFKit \
    -framework UniformTypeIdentifiers \
    -framework Combine \
    -framework CoreServices \
    "$PROJECT_DIR"/Sources/*.swift \
    -o "$MACOS_DIR/$APP_NAME"

chmod +x "$MACOS_DIR/$APP_NAME"

# Build AppIcon.icns directly from vector renderer (matching Assets/AppIcon.svg)
if [ -f "$PROJECT_DIR/Assets/render_icon.swift" ]; then
    echo "Generating AppIcon.icns..."
    ICON_BIN="$PROJECT_DIR/.render_icon_bin"
    swiftc -O -module-cache-path "$MODULE_CACHE" -target "$TARGET_TRIPLE" -sdk "$SDK_PATH" -framework AppKit -framework CoreGraphics \
        "$PROJECT_DIR/Assets/render_icon.swift" -o "$ICON_BIN"
    "$ICON_BIN" "$PROJECT_DIR/Assets/AppIcon.png" "$RESOURCES_DIR/AppIcon.icns"
    rm -f "$ICON_BIN"
fi

cat > "$CONTENTS_DIR/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>KView</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.kzy.kview</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>KView</string>
    <key>CFBundleDisplayName</key>
    <string>KView</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.2.0</string>
    <key>CFBundleVersion</key>
    <string>3</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSRequiresAquaSystemAppearance</key>
    <false/>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeRole</key>
            <string>Viewer</string>
            <key>CFBundleURLName</key>
            <string>com.kzy.kview.url</string>
            <key>CFBundleURLSchemes</key>
            <array>
                <string>kview</string>
            </array>
        </dict>
    </array>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>
            <string>Supported Document</string>
            <key>CFBundleTypeRole</key>
            <string>Editor</string>
            <key>LSHandlerRank</key>
            <string>Alternate</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>net.daringfireball.markdown</string>
                <string>public.plain-text</string>
                <string>public.source-code</string>
                <string>public.image</string>
                <string>com.adobe.pdf</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
EOF

cat > "$RESOURCES_DIR/kview" << 'EOF'
#!/bin/bash
set -euo pipefail

SCRIPT_PATH="${BASH_SOURCE[0]}"
while [ -L "$SCRIPT_PATH" ]; do
    LINK_DIR="$(cd -P "$(dirname "$SCRIPT_PATH")" && pwd)"
    SCRIPT_PATH="$(readlink "$SCRIPT_PATH")"
    [[ "$SCRIPT_PATH" != /* ]] && SCRIPT_PATH="$LINK_DIR/$SCRIPT_PATH"
done
RES_DIR="$(cd -P "$(dirname "$SCRIPT_PATH")" && pwd)"
BUNDLE_CANDIDATE="$(cd "$RES_DIR/../.." 2>/dev/null && pwd || true)"

if [ -d "$BUNDLE_CANDIDATE" ] && [[ "$BUNDLE_CANDIDATE" == *.app ]]; then
    APP_PATH="$BUNDLE_CANDIDATE"
elif [ -d "/Applications/KView.app" ]; then
    APP_PATH="/Applications/KView.app"
else
    echo "未找到 KView.app，请先将 KView 安装到 /Applications。" >&2
    exit 1
fi

if [ "$#" -eq 0 ]; then
    open "$APP_PATH"
    exit 0
fi

for raw in "$@"; do
    python3 - "$raw" "$PWD" "$APP_PATH" << 'PY'
import os, sys, subprocess, urllib.parse

raw, cwd, app_path = sys.argv[1], sys.argv[2], sys.argv[3]
anchor = ""
line = ""
path_part = raw

full_direct = os.path.expanduser(path_part) if path_part.startswith("~") else os.path.join(cwd, path_part)
if not os.path.exists(full_direct):
    if "#" in path_part:
        path_part, anchor = path_part.split("#", 1)
    if ":" in path_part:
        parts = path_part.split(":")
        if len(parts) >= 2 and parts[1].isdigit():
            path_part = parts[0]
            line = parts[1]

abs_path = os.path.abspath(os.path.expanduser(path_part) if path_part.startswith("~") else os.path.join(cwd, path_part))
params = {"path": abs_path}
if line:
    params["line"] = line
if anchor:
    params["anchor"] = anchor

url = "kview://open?" + urllib.parse.urlencode(params)
subprocess.run(["open", "-a", app_path, url], check=False)
PY
done
EOF
chmod +x "$RESOURCES_DIR/kview"

if command -v codesign >/dev/null 2>&1; then
    codesign --force --deep --sign - "$APP_BUNDLE" 2>/dev/null || true
fi

echo "Built successfully: $APP_BUNDLE"
ls -lh "$MACOS_DIR/$APP_NAME" "$RESOURCES_DIR/AppIcon.icns"
