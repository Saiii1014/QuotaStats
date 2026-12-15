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

# 納入常見 CLI 安裝路徑（含 standalone、Homebrew、nvm、fnm、Volta、Bun、pnpm）
mkdir -p "$HOME/.local/bin"
export PATH="$HOME/.local/bin:$HOME/.codex/packages/standalone/current/bin:/opt/homebrew/bin:/usr/local/bin:$HOME/.volta/bin:$HOME/.bun/bin:$HOME/Library/pnpm:$PATH"
if [[ -d "$HOME/.nvm/versions/node" ]]; then
  LATEST_NVM_BIN="$(ls -1d "$HOME/.nvm/versions/node"/*/bin 2>/dev/null | sort -V | tail -n 1 || true)"
  if [[ -n "$LATEST_NVM_BIN" ]]; then
    export PATH="$LATEST_NVM_BIN:$PATH"
  fi
fi

echo "================================================================"
echo "  QuotaStats 一鍵安裝與必要元件自動補齊程序"
echo "================================================================"

# 1. 確保 Antigravity CLI (agy) 已安裝且版本支援 `agy usage --json` (v1.5.22+)
echo "▸ [1/3] 檢查必要元件 Antigravity CLI (agy)..."
AGY_BIN="$(command -v agy 2>/dev/null || true)"
if [[ -z "$AGY_BIN" ]]; then
  echo "  ↳ 尚未安裝 agy，正在自動下載並安裝 Google Antigravity 官方 CLI..."
  if curl -fsSL https://antigravity.google/cli/install.sh | bash; then
    AGY_BIN="$HOME/.local/bin/agy"
    echo "  ✓ 已完成安裝 Antigravity CLI ($("$AGY_BIN" --version 2>/dev/null | head -n 1 || echo 'latest'))"
  else
    echo "  ⚠ agy 自動安裝暫時失敗（開啟 QuotaStats 後仍會在面板內自動補齊或提供一鍵安裝）"
  fi
elif ! "$AGY_BIN" usage --help >/dev/null 2>&1; then
  echo "  ↳ 偵測到舊版 agy 尚未支援額度查詢，正在自動更新至最新版..."
  if ! ("$AGY_BIN" update >/dev/null 2>&1 && "$AGY_BIN" usage --help >/dev/null 2>&1); then
    mv -f "$HOME/.local/bin/agy" "$HOME/.local/bin/agy.bak.$$" 2>/dev/null || true
    if curl -fsSL https://antigravity.google/cli/install.sh | bash; then
      rm -f "$HOME/.local/bin/agy.bak.$$" 2>/dev/null || true
    elif [[ -f "$HOME/.local/bin/agy.bak.$$" && ! -f "$HOME/.local/bin/agy" ]]; then
      mv -f "$HOME/.local/bin/agy.bak.$$" "$HOME/.local/bin/agy" 2>/dev/null || true
    fi
  fi
  AGY_BIN="$(command -v agy 2>/dev/null || true)"
  echo "  ✓ 已更新 Antigravity CLI 至支援額度查詢之最新版本"
else
  echo "  ✓ 已就緒：$AGY_BIN ($("$AGY_BIN" --version 2>/dev/null | head -n 1 || echo 'ready'))"
fi

# 2. 確保 OpenAI Codex CLI (codex) 已安裝
echo "▸ [2/3] 檢查必要元件 OpenAI Codex CLI (codex)..."
CODEX_BIN="$(command -v codex 2>/dev/null || true)"
if [[ -z "$CODEX_BIN" ]]; then
  echo "  ↳ 尚未安裝 codex，正在自動下載並安裝 OpenAI Codex 官方獨立版 CLI..."
  if CODEX_NON_INTERACTIVE=true curl -fsSL https://chatgpt.com/codex/install.sh | sh; then
    CODEX_BIN="$HOME/.local/bin/codex"
    echo "  ✓ 已完成安裝 Codex CLI ($("$CODEX_BIN" --version 2>/dev/null | head -n 1 || echo 'latest'))"
  else
    echo "  ⚠ codex 自動安裝暫時失敗（開啟 QuotaStats 後仍可在面板內一鍵補齊）"
  fi
else
  echo "  ✓ 已就緒：$CODEX_BIN ($("$CODEX_BIN" --version 2>/dev/null | head -n 1 || echo 'ready'))"
fi

# 3. 下載並安裝最新 QuotaStats.app
echo "▸ [3/3] 正在取得 $REPO 最新版本資訊..."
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
echo "▸ 正在下載 QuotaStats 安裝包..."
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

echo ""
echo "✓ 安裝完成！請查看螢幕右上角 Menu Bar（若選單列已滿，將自動於黑瀏海正下緣浮出動態島，亦可隨時按 ⌥⌘Q 開啟面板）。"
if [[ -n "$AGY_BIN" && -x "$AGY_BIN" ]]; then
  if "$AGY_BIN" login --status >/dev/null 2>&1; then
    echo "✓ Antigravity 登入憑證已就緒，開箱即可直接讀取額度！"
  else
    echo "💡 提示：若您尚未登入 Antigravity，只需在桌面版 Antigravity.app 登入，或點擊 QuotaStats 面板內的「一鍵登入」按鈕即可。"
  fi
fi
