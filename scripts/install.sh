#!/bin/zsh
set -euo pipefail

REPO="Saiii1014/QuotaStats"
APP_NAME="QuotaStats.app"
DEST_DIR="/Applications"
TMP_DIR="$(mktemp -d)"

cleanup() {
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

echo "▸ 正在取得 $REPO 最新版本資訊..."
DOWNLOAD_URL="$(curl -fsSL "https://api.github.com/repos/$REPO/releases/latest" | python3 -c '
import sys, json
data = json.load(sys.stdin)
for asset in data.get("assets", []):
    if asset.get("name", "").endswith(".zip"):
        print(asset["browser_download_url"])
        sys.exit(0)
sys.exit(1)
')"

if [[ -z "$DOWNLOAD_URL" ]]; then
  echo "✗ 找不到可下載的 Release 安裝包，請改從原始碼執行 ./scripts/package_app.sh" >&2
  exit 1
fi

ZIP_PATH="$TMP_DIR/QuotaStats.zip"
echo "▸ 正在下載安裝包..."
curl -fL --progress-bar "$DOWNLOAD_URL" -o "$ZIP_PATH"

echo "▸ 正在解壓縮並移除 macOS 隔離屬性..."
ditto -x -k "$ZIP_PATH" "$TMP_DIR/extracted"
xattr -cr "$TMP_DIR/extracted/$APP_NAME" 2>/dev/null || true

pkill -x QuotaStats 2>/dev/null || true
sleep 0.3

echo "▸ 正在安裝至 $DEST_DIR/$APP_NAME..."
rm -rf "$DEST_DIR/$APP_NAME"
cp -R "$TMP_DIR/extracted/$APP_NAME" "$DEST_DIR/$APP_NAME"

echo "▸ 正在啟動 QuotaStats..."
env -i HOME="$HOME" USER="${USER:-$(id -un)}" LOGNAME="${LOGNAME:-$(id -un)}" PATH="/usr/bin:/bin:/usr/sbin:/sbin" open "$DEST_DIR/$APP_NAME"

echo "✓ 安裝完成！請查看螢幕右上角 Menu Bar（若選單列已滿，將自動於黑瀏海正下緣浮出動態島，亦可隨時按 ⌥⌘Q 開啟面板）。"
