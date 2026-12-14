#!/bin/zsh
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_DIR"

APP_NAME="QuotaStats"
BUNDLE_DIR="$PROJECT_DIR/dist/$APP_NAME.app"
CONTENTS_DIR="$BUNDLE_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

echo "▸ 正在編譯 $APP_NAME (Release)..."
if swift build -c release --arch arm64 --arch x86_64; then
  BIN_DIR="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"
  BUILD_BIN="$BIN_DIR/$APP_NAME"
  echo "  ✓ 已建置 Universal Binary (Apple Silicon + Intel): $BUILD_BIN"
else
  swift build -c release
  BIN_DIR="$(swift build -c release --show-bin-path)"
  BUILD_BIN="$BIN_DIR/$APP_NAME"
  echo "  ✓ 已建置原生架構執行檔: $BUILD_BIN"
fi

rm -rf "$BUNDLE_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BUILD_BIN" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"

# 產生高解析度原生 .icns 圖示
ICON_WORK="$PROJECT_DIR/.build/icon_work"
ICONSET_DIR="$ICON_WORK/AppIcon.iconset"
rm -rf "$ICON_WORK"
mkdir -p "$ICONSET_DIR"

swift "$PROJECT_DIR/scripts/generate_icon.swift" "$ICON_WORK/base_1024.png"

for sz in 16 32 128 256 512; do
  sips -z $sz $sz "$ICON_WORK/base_1024.png" --out "$ICONSET_DIR/icon_${sz}x${sz}.png" >/dev/null
  dbl=$((sz * 2))
  sips -z $dbl $dbl "$ICON_WORK/base_1024.png" --out "$ICONSET_DIR/icon_${sz}x${sz}@2x.png" >/dev/null
done

iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns"

# 寫入標準 Menu Bar Agent Info.plist（LSUIElement = true 不佔用 Dock）
cat > "$CONTENTS_DIR/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_TW</string>
    <key>CFBundleDisplayName</key>
    <string>QuotaStats</string>
    <key>CFBundleExecutable</key>
    <string>QuotaStats</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>app.quotastats.macos</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>QuotaStats</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.1.0</string>
    <key>CFBundleVersion</key>
    <string>3</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

codesign --force --deep --sign - "$BUNDLE_DIR"
echo "✓ PACKAGED_OK: $BUNDLE_DIR"
