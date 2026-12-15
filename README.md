# QuotaStats

**QuotaStats** 是一款受 [Stats.app](https://github.com/exelban/stats) 啟發的原生 macOS Menu Bar 常駐小工具（Universal Binary，同時支援 Apple Silicon 與 Intel Mac），專為同時使用 **OpenAI Codex CLI**、**Google Antigravity (`agy`)** 與 **xAI Grok Bot (`Grok Bot.app`)** 的開發者打造。

全程僅透過本機官方帳號查詢介面與本地 Session 日誌讀取額度，**0 額外模型 Token 消耗、0 第三方伺服器轉發**。

![Menu Bar Styles](docs/preview-menubar.png)

<p align="center">
  <img src="docs/preview-popover-dark.png" width="350" alt="QuotaStats Dark Popover" />
  &nbsp;&nbsp;
  <img src="docs/preview-projects-dark.png" width="350" alt="QuotaStats Per-Project Token Leaderboard" />
</p>

---

## 核心特色

- **Stats 風格緊湊多欄 Menu Bar (`CDX · AGY · GRK`)**
  - **可自由開關各平台欄位**：預設自動偵測已安裝工具並排顯示，亦可於偏好設定隨時勾選／隱藏任一平台。
  - **智慧短板優先**：自動在各平台的「5 小時限額」、「每週限額」與多模型池中取**剩餘最低（最吃緊）**的百分比顯示，快撞牆前絕不漏看。
  - **平時隱形、危時亮燈**：額度充足（`> 25%`）時自動適應深淺色桌布維持 macOS 原生黑白單色；跌破 `25%` 轉為琥珀黃、跌破 `10%` 轉為警示紅。
  - **三種樣式即時切換**：支援「雙行標籤＋迷你進度條」、「極簡雙行百分比（最省筆電瀏海空間）」與「迷你圓環＋百分比」。
- **開箱零漏裝：必要 CLI 元件（`agy` / `codex`）全自動偵測與補齊**
  - **雙重自動安裝保障**：不論是執行一行安裝指令（`install.sh`）還是直接雙擊開啟 `QuotaStats.app`，系統都會自動檢查本機是否已具備支援額度查詢的 **`Antigravity CLI (agy v1.5.22+)`** 與 **`Codex CLI (codex)`**；若同事只裝了桌面版 `Antigravity.app` 而未裝 CLI，會自動在背景下載安裝官方套件並直接共用本機登入憑證，開箱即顯示額度！
  - **全域路徑探索與一鍵登入**：自動相容 `~/.local/bin`、Homebrew、`nvm`、`fnm`、`Volta`、`Bun`、`pnpm`、`mise` 與 `asdf` 等所有常見開發環境路徑；若同事尚未登入帳號，面板內提供 **「一鍵登入」** 按鈕直接開啟瀏覽器完成 OAuth 授權並在登入後自動刷新額度。
- **選單列滿載突圍：智慧「黑瀏海動態島 ／ 可拖曳微膠囊 HUD」＋ `⌥⌘Q` 全域快捷鍵**
  - **遮擋自動偵測補位**：MacBook 選單列圖示太多被黑瀏海（Notch）吞沒看不見時，系統會自動偵測並於**黑瀏海正下緣無縫浮出一體化純黑動態島**；當選單列恢復足夠空間時自動收起不重複（偏好設定亦可切為「永遠常駐顯示動態島」，主動隱藏右上角圖示把寶貴系統列讓給其他軟體）。
  - **自由拖曳與磁吸歸位**：按住動態島即可拖離瀏海，自動變身為四邊圓角微膠囊自由擺放至雙螢幕任意角落並自動記憶座標；拖回黑瀏海附近（或點右鍵「貼回黑瀏海正下方」）即自動磁吸歸位。
  - **零干擾穿透與全螢幕禮讓**：進入 macOS 原生全螢幕觀影或簡報時自動隱藏；需要點擊膠囊正下方的底層按鈕時，**按住 `⌥ Option` 鍵即自動變半透明並讓滑鼠直接穿透點擊**；隨時按 **`⌥⌘Q`**（免輔助使用權限）即可一秒開關完整儀表板。
- **同軸「雙重配速」進度軌（Pace-Aware Meter）**
  - 每條額度進度軌上皆標繪當前週期的**垂直時間基準游標針（剩餘時間比例）**：
    - **色棒在游標針右側** → 額度儲備領先時間流逝（`儲備充裕` / `配速正常`）。
    - **色棒落後於游標針左側** → 消耗速度高於平均配速，自動轉為琥珀警示色並推算 **`超速 · 約 Xh Ym 後耗盡`**。
- **完整三平台明細與近 7 日 Token 趨勢**
  - **Codex**：顯示方案等級（如 `PRO`）、滾動視窗剩餘額度與重置倒數、Credits 點數餘額、可用重置券數量、近 7 日每日 Token 消耗柱狀圖，以及今日即時對話快取命中率。
  - **Antigravity**：完整拆解 `Gemini 模型池` 與 `Claude & GPT 模型池` 各自的 5 小時與每週剩餘額度及精確回血時間。
  - **Grok Bot**：純本地唯讀並即時監聽 `Grok Bot.app` 快取，顯示方案（如 `PREMIUM`）、預付儲值、每週共享限額剩餘 %、回血倒數與配速預警。
- **跨平台「專案 Token 排行」追蹤（`⌘2` 一鍵切換）**
  - 自動掃描本機 **Codex (`~/.codex/sessions`)** 與 **Antigravity IDE / CLI** 對話紀錄，智慧向上收斂至 Git Repo／專案根目錄歸戶。
  - 支援 **今日 ／ 7 日 ／ 30 日** 與 **全部 ／ Codex ／ AGY** 即時篩選，以雙段比例條同時呈現各專案的總消耗量、雙平台佔比、對話場次、快取命中率與一鍵於 Finder 開啟專案資料夾。
- **Notion「每日 × 專案」Token 排行自動歸檔**
  - **一鍵自動建表並回填近 30 日歷史**：於偏好設定貼上 Notion Internal Integration Secret 與任一 Notion 父頁面連結（亦相容既有 Database 連結），即自動建立包含 **日期、專案標籤、當日排名、總 Tokens、當日佔比%、雙平台明細、輸入／快取／輸出 Tokens、快取命中率%、對話場次與 `~/...` 隱私遮罩路徑** 等完整分析欄位的資料庫，並永久保存突破本機 30 天日誌限制。
  - **零冗餘指紋差異同步（Diff Sync）**：日常預設每 30 分鐘（可自訂手動／15 分／30 分／1 小時／每日）、Mac 休眠喚醒及跨日換日時自動比對內容指紋，僅針對數值有變動的項目發送 Upsert 更新（無變動 0 API 請求），亦可於「專案排行」面板一鍵立即同步或直接開啟 Notion 排行榜。
  - **彈性過濾與多機支援**：可選擇是否納入未綁定目錄之「全域對話」，並支援開啟「多台 Mac 共用區分」附加裝置標籤避免多機互蓋。
- **系統通知與登入自啟**
  - 支援低額度（`≤ 10%`）告警與滿血回血重置完成通知（可於面板內隨時開關），以及一鍵設定登入 macOS 時自動啟動。

---

## 快速安裝（推薦同事使用）

### 方式一：一行指令自動下載安裝（免編譯）

打開「終端機（Terminal）」，貼上以下指令並按 Enter，即會自動下載最新預編譯版本、解除 macOS 下載隔離限制、安裝至 `/Applications/QuotaStats.app` 並立即啟動：

```bash
curl -fsSL https://raw.githubusercontent.com/Saiii1014/QuotaStats/main/scripts/install.sh | zsh
```

### 方式二：手動從 GitHub Releases 下載 `.zip`

1. 前往 [**Releases 頁面**](https://github.com/Saiii1014/QuotaStats/releases/latest) 下載 `QuotaStats-v1.5.0-macos-universal.zip`。
2. 解壓縮後將 `QuotaStats.app` 拖曳至 `/Applications`（應用程式）資料夾。
3. 由於本工具為內部／開源免費發佈（未經 Apple 付費公證），首次開啟前請於終端機執行一次以下指令移除下載隔離標籤，即可正常雙擊啟動：
   ```bash
   xattr -cr /Applications/QuotaStats.app && open /Applications/QuotaStats.app
   ```

---

## 前置需求

- **macOS 14.0 (Sonoma)** 或更新版本（Apple Silicon / Intel 皆支援）。
- **免手動預裝 CLI**：`install.sh` 與 `QuotaStats.app` 皆內建官方 **`agy`（Antigravity CLI）** 與 **`codex`（OpenAI Codex CLI）** 自動補齊與更新機制（若您已在桌面版 `Antigravity.app` 登入 Google 帳號，自動補齊 `agy` 後即會直接共用憑證免重複登入；尚未登入時亦可直接點擊面板內的「一鍵登入」按鈕）。

---

## 從原始碼自行編譯

需要 macOS 已安裝 Command Line Tools 或 Xcode（Swift 5.10+）：

```bash
git clone https://github.com/Saiii1014/QuotaStats.git
cd QuotaStats
chmod +x scripts/package_app.sh
./scripts/package_app.sh
cp -R dist/QuotaStats.app /Applications/
open /Applications/QuotaStats.app
```

---

## 快捷鍵與操作小撇步

- **`⌥⌘Q`（全域快捷鍵，免輔助權限）**：無論在任何軟體中或選單列圖示被擠掉時，隨時一鍵喚出／收起 QuotaStats 儀表板。
- **左鍵點擊系統列圖示或黑瀏海動態島**：展開／收起一頁式雙重配速儀表板（按住動態島可自由拖曳位置；按住 **`⌥ Option`** 可穿透點擊底層視窗）。
- **右鍵（或 Control + 左鍵）點擊系統列圖示或動態島**：開啟快速選單（立即同步、貼回黑瀏海正下方、偏好設定、AirDrop 分享、結束）。
- **`⌘1` / `⌘2`**：快速切換「額度總覽」與「專案排行」分頁。
- **`⌘R`**：面板開啟時立即強制重新同步雙平台額度與專案統計。
- **`⌘,`**：切換內聯偏好設定頁（可鎖定特定模型池、調整 1/3/5/15 分鐘同步間隔與通知開關）。

## 授權條款

MIT License
