---
version: 1
slug: "sources-quotastats-ui-dashboardpopoverview-swift"
primary_target: "Sources/QuotaStats/UI/DashboardPopoverView.swift"
related_targets: ["Sources/QuotaStats/UI/StatusBarRenderer.swift"]
---

# QuotaStats Menu Bar & Dashboard Surface Brief

- **Scope:** macOS Menu Bar Status Item (`Sources/QuotaStats/UI/StatusBarRenderer.swift`) 與 Popover 儀表板面板 (`Sources/QuotaStats/UI/DashboardPopoverView.swift`)
- **Visitor Mode:** Operate

## Audience & Job

同時操作 Codex CLI 與 Google Antigravity 的開發者。日常工作時以眼角餘光掃視系統列掌握兩邊最吃緊的剩餘額度；點開面板時在 2 秒內確認各模型池（Codex、AGY Gemini、AGY Claude/GPT）的 5 小時與每週剩餘百分比、回血倒數、是否超速燃燒，以及 Codex Credits 與近 7 日 Token 消耗分布。

## Constraints & Anti-Goals

- 禁止在任何標題上方放置 eyebrow / kicker 小字標籤。
- 禁止卡片包卡片的套娃式容器（No nested cards）；採用原生雙層中性底色與 1px 精密分割線組織高密度儀表列。
- 禁止使用 Emoji 充當 UI 圖示；全面採用一致線寬的原生 SF Symbols 與 CoreGraphics / SwiftUI 向量繪製。
- 額度充足（>25%）時 Menu Bar 採用 macOS 原生 template / label 單色繪製，跌破 25% 轉為琥珀色、跌破 10% 轉為警示紅。

## Direction contract

THESIS: 以 macOS 原生硬體監控器（Stats.app）的精密儀表語彙呈現雙 AI 平台額度，拒絕鬆散的 SaaS 大卡片與大字英雄指標模板，用「剩餘額度色棒 vs. 剩餘時間基準刻度」同軸對照一眼揭露真實消耗配速。

OWN-WORLD: 原生 macOS 雙層毛玻璃與石墨中性色階（系統材質底層搭配微調冷灰次級頂底工具列），配速充裕時為沉穩單色／青翠狀態色，≤25% 琥珀黃（#D97706 / #F59E0B）、≤10% 或超速撞牆警示紅（#DC2626 / #EF4444）；SF Pro Text 負責緊湊階層標籤，SF Mono / 等寬數字專責百分比、倒數計時與 Token 計量，搭配像素對齊的 6pt 圓角雙軌量表與垂直時間基準游標。

STORY: 開發者瞥見右上角 `CDX 56% · AGY 99%` 即知當下安全無虞；點開 356pt 寬的一頁式無捲動儀表板後，立即看清每一條 5h / 每週額度棒相對於時間基準刻度的領先或落後幅度、精確回血時間，以及底部近 7 日 Token 消耗柱狀圖與 Credits 餘額，隨即安心回到編輯器或一鍵刷新／調整預警設定。

FIRST VIEWPORT: 頂部 38pt 工具列左側為產品標題與即時同步狀態時間戳，右側為手動刷新與偏好設定切換鈕；主體由上至下依序為 Codex 儀表區（含 PRO 標籤、Credits 與重置券摘要、主滾動視窗雙重配速進度軌）與 Antigravity 儀表區（Gemini Models 與 Claude & GPT 兩組 5h / 每週雙重配速進度軌，零套娃外框，以 1px 髮絲線分隔）；下半部為近 7 日 Token 消耗迷你柱狀圖（含今日快取命中率與生涯累計摘要）；底部 28pt 狀態列提供登入自啟狀態與結束按鈕。

FORM: Stats.app 原生精密雙軸儀表板（一頁式緊湊垂直分區結構），seed: none (pinned) "我想做一個可以在我的MENU BAR看到CODEX，ANTIGRAVITY的TOKEN剩餘量的功能，像是STATE的功能。"

FINISH: unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance
