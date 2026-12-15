---
version: 1
slug: "sources-quotastats-ui-dashboardpopoverview-swift"
primary_target: "Sources/QuotaStats/UI/DashboardPopoverView.swift"
related_targets: ["Sources/QuotaStats/UI/StatusBarRenderer.swift","Sources/QuotaStats/UI/NotchHUDWindowController.swift","Sources/QuotaStats/UI/ProjectLeaderboardView.swift"]
---

# QuotaStats Menu Bar & Dashboard Surface Brief

- **Scope:** macOS Menu Bar Status Item (`Sources/QuotaStats/UI/StatusBarRenderer.swift`)、黑瀏海下緣動態島／微膠囊 HUD (`Sources/QuotaStats/UI/NotchHUDWindowController.swift`)、Popover 儀表板主面板 (`Sources/QuotaStats/UI/DashboardPopoverView.swift`) 與跨平台專案排行視圖 (`Sources/QuotaStats/UI/ProjectLeaderboardView.swift`)
- **Visitor Mode:** Operate

## Audience & Job

同時操作 Codex CLI、Google Antigravity 與 xAI Grok Bot 的開發者。日常工作時以眼角餘光掃視系統列（預設 `CDX · AGY · GRK` 三欄並排，可自由勾選開關）掌握各平台最吃緊的剩餘額度；點開面板預設於「額度總覽」在 2 秒內確認三平台的剩餘百分比、回血倒數、是否超速燃燒與近 7 日趨勢；切換至「專案排行」（`⌘2`）即可檢視今日／7 日／30 日跨平台各專案的 Token 總池佔比、快取命中率與雙平台構成。

## Constraints & Anti-Goals

- 禁止在任何標題上方放置 eyebrow / kicker 小字標籤。
- 禁止卡片包卡片的套娃式容器（No nested cards）；採用原生雙層中性底色與 1px 精密分割線組織高密度儀表列。
- 禁止使用 Emoji 充當 UI 圖示；全面採用一致線寬的原生 SF Symbols 與 CoreGraphics / SwiftUI 向量繪製。
- 額度充足（>25%）時 Menu Bar 採用 macOS 原生單色繪製，跌破 25% 轉為琥珀色、跌破 10% 轉為警示紅。

## Direction contract

THESIS: 以 macOS 原生硬體監控器（Stats.app）的精密儀表語彙呈現三大 AI 平台額度與專案歸戶用量，拒絕鬆散的 SaaS 大卡片與大字英雄指標模板，用「剩餘額度色棒 vs. 剩餘時間基準刻度」與「雙段總池佔比卡尺」一眼揭露真實消耗配速與專案成本結構。

OWN-WORLD: 原生 macOS 雙層毛玻璃與石墨中性色階（系統材質底層搭配微調冷灰次級頂底工具列），配速充裕與 Codex 佔比段為沉穩青翠色（搭配高對比深青墨／亮青翠徽章文字確保 ≥4.5:1 對比度），Antigravity 專案佔比段為冷銀石墨灰階，≤25% 或超速燃燒為琥珀黃、≤10% 為警示紅；SF Pro Text 負責緊湊階層標籤，SF Mono / 等寬數字專責百分比、倒數計時與 Token 計量。

STORY: 開發者瞥見右上角 `CDX 44% · AGY 97% · GRK 98%` 即知當下安全無虞；點開 `368pt` 寬的一頁式無捲動「額度總覽」後，立即看清每一條 5h / 每週額度棒相對於時間基準刻度的領先或落後幅度、精確回血時間與 Codex 7 日柱狀圖；點擊頂部切換至「專案排行」即可檢視各 Git／工作區專案佔總池的真實比例與雙平台構成。

FIRST VIEWPORT: 頂部工具列左側為產品標題，中央為 `額度總覽 ｜ 專案排行` 緊湊雙視圖切換膠囊，右側為手動刷新與偏好設定切換鈕；主體預設「額度總覽」由上至下依序為 Codex 儀表區、Antigravity 雙模型池儀表區、Grok Bot 每週共享額度儀表區與 Codex 近 7 日 Token 柱狀圖；切換「專案排行」則呈現時間與平台微膠囊篩選列、總 Token 與雙平台佔比摘要及總池佔比雙段構成列；底部狀態列常駐呈現登入自啟核取框、可見即時同步狀態時間戳與更新頻率，以及結束按鈕。

FORM: Stats.app 原生精密雙軸儀表板（三欄系統列＋頂部雙視圖緊湊垂直分區結構），seed: none (pinned) "我想做一個可以在我的MENU BAR看到CODEX，ANTIGRAVITY的TOKEN剩餘量的功能，像是STATE的功能。"

FINISH: unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance
