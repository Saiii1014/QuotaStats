# Product

<!-- impeccable:product-schema 1 -->

## Platform

adaptive

## Stack

delegated: 原生 macOS 獨立應用程式（Swift 6 + AppKit `NSStatusItem` / `NSPopover` + SwiftUI，透過 Swift Package Manager 建置並封裝為 `.app` bundle）

## Users

日常高頻同時使用 OpenAI Codex CLI、Google Antigravity (`agy` / Antigravity IDE) 與 xAI Grok Bot (`Grok Bot.app`) 進行軟體開發與多代理協作的重度開發者（macOS Apple Silicon 環境，已習慣 `Stats.app` 的系統列即時硬體監控工作流）。在長時間重構或代理密集執行期間，需要隨時掌握三大平台的滾動額度剩餘比例與回血重置時機，避免在關鍵開發中途無預警撞上限流牆。

## Product Purpose

`QuotaStats` 是一款常駐於 macOS 右上角 Menu Bar（並在選單列被黑瀏海擠滿時自動浮出「黑瀏海下緣一體化動態島 HUD」）的原生 AI 額度與 Token 儀表板工具。
核心目標：
1. **不點開即掌握瓶頸**：在系統列以 `Stats.app` 風格緊湊並排顯示 `CDX`、`AGY` 與 `GRK` 的短板剩餘百分比與迷你進度條（設定內可自由勾選要顯示哪些平台），平時保持原生單色低調融入系統列，低於警戒值（≤25% 琥珀黃、≤10% 警示紅）才亮色提醒。
2. **一秒判讀配速安全**：點開原生毛玻璃面板即可同時檢視 Codex、Antigravity（Gemini 模型池、Claude/GPT 模型池）與 Grok Bot（每週共享限額）的剩餘額度、精確回血倒數，並透過軌道上的「時間基準刻度」直觀比對剩餘額度與剩餘時間（落後刻度時自動推算預計耗盡時間）。
3. **零額外 Token 消耗**：全程僅透過官方 `agy usage --json`、`codex app-server --stdio` 帳號介面、本地 `~/.codex/sessions` 日誌與 `Grok Bot` 本地持久快取讀取額度、Credits 餘額及近 7 日 Token 用量，絕不觸發任何模型推論計費。

## Positioning

結合三大 AI 平台零消耗額度同步與「剩餘額度 vs. 剩餘時間基準刻度」雙重配速視覺化的原生 macOS 系統列儀表板——不只告訴你還剩幾 %，更直接回答「照現在的速度在下次重置前會不會見底」。

## Operating Context

- 運行於 macOS Menu Bar 與黑瀏海下緣動態島 HUD（支援 MacBook Notch 遮擋自動補位、雙螢幕自由拖曳與深淺色系統外觀自動切換）。
- 直接對接開發者本機已登入的 `~/.local/bin/codex`（含 `~/.codex/sessions` 本地日誌即時檔案監聽）、`~/.local/bin/agy` CLI 與 `Grok Bot.app` 本地持久快取。
- 安裝於 `/Applications/QuotaStats.app`，支援系統原生登入自動啟動（`SMAppService.mainApp`）、免輔助權限全域快捷鍵（`⌥⌘Q`）與休眠喚醒自動刷新。

## Capabilities and Constraints

- **Menu Bar 常駐顯示與黑瀏海動態島自動補位（Notch Chin HUD）**：單一緊湊 `NSStatusItem` 預設並排呈現 `CDX`、`AGY` 與 `GRK` 三欄（可於偏好設定自由勾選要顯示哪些平台，各自取該平台所有模型池與 5h/每週視窗中剩餘最低的短板百分比；設定內可切換「雙行微縮＋迷你進度條」、「純雙行數字」、「迷你圓環」三種樣式）。當選單列圖示過滿導致 `NSStatusItem` 被擠入 MacBook 黑瀏海而不可見（`!window.occlusionState.contains(.visible)`）時，自動於黑瀏海正下緣無縫浮出一體化純黑動態島（亦可切換為「永遠常駐顯示動態島」主動讓出系統列空間）；按住動態島可拖離變為四邊圓角微膠囊自由擺放於雙螢幕任意位置（拖回瀏海 `28pt` 內自動磁吸歸位），進入全螢幕影片／簡報時自動隱藏，按住 `⌥ Option` 鍵即轉為 `20%` 半透明供滑鼠穿透點擊底層視窗，並支援 `⌥⌘Q` 全域快捷鍵隨時喚出完整面板。
- **雙重配速進度軌（Pace-Aware Meter）**：每條進度軌由左至右顯示剩餘額度（0–100%），並標繪當前視窗的「剩餘時間基準刻度」；色棒位於刻度右側代表配速充裕，落後於刻度左側代表超速燃燒並提示預計耗盡時間。
- **Codex 深度數據**：顯示方案等級（如 `PRO`）、滾動額度剩餘 % 與重置時間、Credits 點數餘額、可用免費重置券數量，以及近 7 日每日 Token 消耗迷你柱狀圖與今日快取命中率明細。
- **Antigravity 雙池明細**：完整呈現 `Gemini Models` 與 `Claude & GPT Models` 各自的 5 小時滾動限額與每週限額剩餘 %、重置倒數與配速狀態。
- **Grok Bot 每週共享額度**：零網路開銷即時監聽讀取本機 `Grok Bot.app` 本地快取，呈現方案等級（如 `PREMIUM`／`TRIAL`）、預付儲值餘額、每週共享限額剩餘 %、重置倒數與雙重配速指標；未安裝時可於系統列自動或手動隱藏。
- **跨平台專案 Token 排行（`額度總覽 ｜ 專案排行` 雙視圖）**：自動掃描近 30 日 Codex 本地 Sessions 與 Antigravity（IDE / CLI）對話 Transcripts，智慧收斂至 Git Repo／專案根目錄歸戶（支援跨目錄軟連結自動合併），支援「今日／7 日／30 日」與「全部／Codex／AGY」即時篩選、雙段構成比例條、快取命中率與一鍵於 Finder 開啟專案資料夾。
- **Notion 每日專案排行同步（Daily Project Ledger）**：內建官方 Notion REST API 整合（憑證採本機 `0600` 權限隔離儲存），貼上父頁面網址即可一鍵建立含 14+ 分析欄位（日期、專案、當日排名、總 Tokens、當日佔比%、雙平台明細、輸入／快取／輸出、快取命中率%、對話場次與 `~/...` 隱私遮罩路徑）的資料庫並自動回填近 30 日歷史；日常採用本地 SHA-256 指紋差異同步（預設每 30 分鐘、跨日換日與休眠喚醒自動補齊，無變動 0 API 呼叫），支援排除全域對話與多台 Mac 裝置標籤區分。
- **智慧通知、必要元件自動補齊與離線韌性**：內建 `DependencyBootstrapService` 與一鍵安裝腳本雙重保障，若使用者只裝了桌面版 `Antigravity.app` 而缺少 `agy` CLI（或舊版不支援 `agy usage --json`）或缺少 `codex` CLI，會自動從官方來源下載安裝／更新並相容 `nvm`/`fnm`/`Volta`/`Bun`/`pnpm` 全路徑，未登入時提供「一鍵登入」自動輪詢刷新；同時支援 ≤10% 低額度預警與滿血重置完成系統通知（可開關）及離線降級快照。

## Brand Commitments

- 產品名稱：`QuotaStats`（應用程式套件 `QuotaStats.app`）。
- 體驗標竿：致敬 macOS `Stats.app`（`exelban/stats`）的原生高密度工具感、克制單色日常表現與零廢話工程師語言。

## Evidence on Hand

- 本機已驗證 `~/.local/bin/agy usage --json` 結構化回傳 `Gemini Models` 與 `Claude and GPT models` 之 `5h` 與 `weekly` `remaining_fraction` 及 ISO8601 `reset_time`。
- 本機已驗證 `~/.local/bin/codex app-server --stdio` 之 `account/rateLimits/read` 與 `account/usage/read` 回傳即時 `usedPercent`、`windowDurationMins`、`resetsAt`、`credits.balance`、`rateLimitResetCredits` 與 `dailyUsageBuckets`，並可搭配 `~/.codex/sessions/YYYY/MM/DD/*.jsonl` 取得即時 Input / Cached / Output / Reasoning Token 細分。

## Product Principles

1. **短板優先、絕不漏報**：頂部濃縮指標永遠反映最接近耗盡的瓶頸池，而非粉飾太平的平均值。
2. **平時隱形、危時醒目**：額度健康時融入 macOS 原生黑白系統列不搶奪注意力；唯有跌破閾值或超速燃燒時才動用琥珀色與警示紅。
3. **時間與額度同軸對照**：沒有時間脈絡的百分比毫無意義，每一條額度都必須與重置時間軸同框呈現配速關係。
4. **原生輕量與零消耗**：純原生 AppKit/SwiftUI 繪製、零背景推論成本、檔案變更事件驅動搭配低頻靜默輪詢。
