---
name: QuotaStats
description: 原生 macOS 系統列多平台 AI 額度（Codex · Antigravity · Grok Bot）與配速精密監控儀表設計系統
colors:
  pace-healthy: "#2eccb5"
  pace-healthy-light: "#0d8f82"
  accent-badge-text-dark: "#6bf0d9"
  accent-badge-text-light: "#055c52"
  pace-warning: "#f5a624"
  pace-warning-light: "#cc6b05"
  pace-critical: "#f86161"
  pace-critical-light: "#d1262e"
  agy-segment-dark: "#b8b8b8"
  agy-segment-light: "#616161"
  canvas-dark: "#1a1c21"
  canvas-light: "#fafbfd"
  chrome-dark: "#212429"
  chrome-light: "#f0f2f5"
  ink-primary-dark: "#f2f4f7"
  ink-primary-light: "#101214"
  ink-muted-dark: "#bdbdbd"
  ink-muted-light: "#575757"
  ink-subtle-dark: "#a3a3a3"
  ink-subtle-light: "#666666"
  hairline-dark: "rgba(255, 255, 255, 0.10)"
  hairline-light: "rgba(0, 0, 0, 0.09)"
  track-dark: "rgba(255, 255, 255, 0.12)"
  track-light: "rgba(0, 0, 0, 0.085)"
typography:
  headline:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'SF Pro Text', sans-serif"
    fontSize: "13px"
    fontWeight: 600
    lineHeight: 1.3
  title:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'SF Pro Text', sans-serif"
    fontSize: "12px"
    fontWeight: 500
    lineHeight: 1.35
  body:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'SF Pro Text', sans-serif"
    fontSize: "11px"
    fontWeight: 400
    lineHeight: 1.4
  label:
    fontFamily: "'SF Mono', ui-monospace, Menlo, monospace"
    fontSize: "10.5px"
    fontWeight: 600
    lineHeight: 1.2
    letterSpacing: "0.02em"
rounded:
  xs: "3px"
  sm: "4px"
  md: "6px"
  pill: "999px"
spacing:
  xs: "4px"
  sm: "8px"
  md: "13px"
  lg: "15px"
components:
  button-chrome-icon:
    backgroundColor: "transparent"
    textColor: "{colors.ink-muted-dark}"
    rounded: "{rounded.sm}"
    width: "26px"
    height: "24px"
  button-chrome-icon-hover:
    backgroundColor: "{colors.track-dark}"
    textColor: "{colors.ink-primary-dark}"
  button-action-subtle:
    backgroundColor: "rgba(46, 204, 181, 0.22)"
    textColor: "{colors.accent-badge-text-dark}"
    rounded: "{rounded.md}"
    padding: "5px 12px"
  badge-plan-prominent:
    backgroundColor: "rgba(46, 204, 181, 0.16)"
    textColor: "{colors.accent-badge-text-dark}"
    rounded: "{rounded.sm}"
    padding: "2px 6px"
  badge-metric-neutral:
    backgroundColor: "{colors.track-dark}"
    textColor: "{colors.ink-muted-dark}"
    rounded: "{rounded.sm}"
    padding: "2px 6px"
---

# Design System: QuotaStats

## Overview

**Creative North Star: "The Telemetry Vernier"**

QuotaStats 以 macOS 原生硬體監控工具（如 `Stats.app`）與精密游標卡尺為設計北極星。它不把 AI 額度當作行銷儀表板上的巨大英雄數字，而是將其視為開發者工作流中安靜、可信賴的即時遙測讀數。平時在系統列（Menu Bar）以像素對齊的黑白微縮筆觸隱入 macOS 原生環境；點開後則在單一無捲動毛玻璃視窗內，透過同軸的「剩餘額度色棒 vs. 垂直時間基準游標針」直接揭露燃燒速率與回血時程。

系統徹底拒絕鬆散的套娃式圓角卡片、拒絕在區塊標題上方堆疊無意義的裝飾小標（Eyebrows），並拒絕在無語意需求處引入多餘彩色。每一處色彩亮起都代表一個需要開發者知曉的狀態變化：青翠色代表儲備領先時間線或當日即時活動，琥珀色代表超速燃燒或跌破 25% 警戒線，信號紅則專屬於跌破 10% 的撞牆臨界點。

**Key Characteristics:**
- 系統列預設原生黑白單色融入環境，僅於低額度（≤25%／≤10%）自動點亮高辨識琥珀與信號紅。
- 零套娃外框（Zero Nested Cards）：以雙層中性底色與 1px 髮絲分割線組織高密度一頁式儀表。
- 同軸雙重配速量表：將「剩餘額度比例」與「剩餘時間基準刻度」疊合於同一 7px 軌道，一眼判讀領先或落後。
- 嚴格的字體分工：介面文案使用原生 `SF Pro Text`，所有動態百分比、倒數時鐘與 Token 計量一律啟用等寬數字（Tabular Numerals）。

## Colors

色盤以冷調石墨中性灰階為基底，搭配三階嚴格受語意驅動的雙模式校準狀態色。

### Primary
- **Vernier Teal — Dark / Light** (`#2eccb5` / `#0d8f82`): 唯一常駐主強調色，專用於配速安全時的額度進度棒、`PRO` 方案識別徽章、頂部儀表圖示，以及 7 日柱狀圖中的「今日」即時柱體。

### Secondary
- **Overpace Amber — Dark / Light** (`#f5a624` / `#cc6b05`): 當額度跌破 25% 或消耗速度超越時間基準線（Over-pace）時，同步接管進度色棒、落後缺口區段（22% 不透明度）、百分比讀數與預計耗盡預警文字，亦用於內聯恢復橫幅邊框。

### Tertiary
- **Depletion Crimson — Dark / Light** (`#f86161` / `#d1262e`): 專屬於剩餘額度 ≤10% 的危急臨界態，同步套用於系統列微縮電量條與面板內進度軌。

### Neutral
- **Graphite Canvas & Frost Paper** (`#1a1c21` / `#fafbfd`): Popover 主體畫布底色（實機運行時疊合 `NSVisualEffectView(.popover)` 原生毛玻璃材質）。
- **Secondary Chrome Bar** (`#212429` / `#f0f2f5`): 頂部工具列與底部狀態列專用次級中性層，無需陰影即能界定視窗邊界。
- **Instrument Ink Ramp** (`#f2f4f7`, `#bdbdbd`, `#a3a3a3` 於深色；`#101214`, `#575757`, `#666666` 於淺色): 三階文字明度，輔助與次級文字皆經過實測校準確保對比度 ≥ 4.7:1。
- **Hairline & Recessed Track** (`rgba(255,255,255,0.10)` / `rgba(0,0,0,0.09)`): 1px 區塊分隔線、進度底槽與歷史非今日柱體色階（歷史峰值日以 62%／54% 高明度石墨灰突顯，絕不混入色盤外藍紫色）。

### Named Rules
**The Monochrome-At-Rest Rule.** 系統列（Menu Bar）在額度高於 25% 時預設僅使用系統前景黑白單色繪製，將色彩保留給真正的低額度異常，確保日常寫程式時零視覺噪音。
**The Unified Overpace Hue Rule.** 一旦某視窗進入超速燃燒態（剩餘額度落後於時間基準線），其主進度棒、落後缺口底色與預警文字必須同步轉為琥珀警示色（≤10% 轉信號紅），嚴禁出現安全綠棒緊鄰琥珀缺口的語意衝突。

## Typography

**Body & UI Font:** `SF Pro Text` (`-apple-system, BlinkMacSystemFont`)
**Data & Metric Font:** `SF Pro` Tabular Numerals (`monospacedDigit`) / `SF Mono`

**Character:** 緊湊、冷靜且毫無裝飾贅字的原廠儀表字體配對，透過字重（Regular 400 / Medium 500 / Semibold 600）與等寬數字對齊建立清晰秩序，鄰階字級維持 1.08–1.18 的克制比例。

### Hierarchy
- **Headline** (Semibold 600, 13px, line-height 1.3): 視窗標題（`QuotaStats`）與四大頂層區塊標題（`Codex`、`Antigravity`、`Grok Bot`、`Codex 近 7 日 Token 用量`）。
- **Title** (Medium 500 / Semibold 600, 11.5px–12px, line-height 1.35): 子模型池名稱（`Gemini 模型池`、`Claude & GPT 模型池`）與各限額視窗標題（`5 小時限額`、`每週限額`）。
- **Body** (Regular 400, 10.5px–11px, line-height 1.4): 重置倒數與絕對時間、偏好設定選項、空狀態教學引導與錯誤恢復說明。
- **Label / Metric** (Semibold 600, 13px 於面板百分比；Bold 700 7.5px + Semibold 600 8.5px–10px 於系統列微縮雙行): 所有百分比讀數、時間線比例、Credits 點數與緊湊 Token 數量（`58.6M`、`1.2B`）。

### Named Rules
**The Tabular Metric Rule.** 凡涉及百分比、倒數計時、日期座標與 Token 數量的文字節點，一律強制啟用等寬數字（`monospacedDigit`），確保垂直欄位對齊且背景刷新時零水平抖動。

## Layout

面板固定寬度為 `368px`，專為一頁式無捲動（Zero-Scroll Single Viewport）完整呈現三大平台額度與 7 日柱狀圖而校準：
- **頂部與底部次級列**：左右內距 `14px`，垂直內距分別為 `9px` 與 `7.5px`，以 `1px` 滿版髮絲線與主體區隔。
- **主體四大儀表區**：左右內距 `15px`，區塊上下內距 `11px`，以滿版 `1px` 髮絲線垂直串聯 `Codex` → `Antigravity`（內含兩組模型池，以淡化髮絲線區隔）→ `Grok Bot`（每週共享限額與快取時效）→ `Codex 近 7 日 Token 用量`（柱高 `34px`）。
- **Menu Bar 系統列多欄幾何與黑瀏海動態島補位（Notch Chin & Floating Capsule HUD）**：高度固定 `22px`（拖離為獨立膠囊時 `24px`），支援 1–3 欄（`CDX` · `AGY` · `GRK`）動態並排，三欄時左右邊距 `3.5px`、欄間距 `7.5px` 並置中繪製 `1px × 12px` 垂直微分隔線；每欄寬度依標籤與三位數百分比（如 `AGY 100%`）動態量測並保留至少 `5.5px` 安全呼吸間距（最小欄寬 `46px`）。當選單列因滿載被黑瀏海遮擋或設為永遠常駐時，貼齊實體黑瀏海正下緣的動態島採用上緣直角無頂邊描線、下緣 `9.5px` 圓角之純黑底色（`#050508`）與三邊 `16%` 微光髮絲框，達成與硬體黑瀏海的一體化延伸；拖離瀏海後則自動轉為四邊 `9.5px` 連續圓角深石墨微膠囊（`#171a1f` 94% 不透明度 + `18%` 微光描邊），按住 `⌥ Option` 鍵自動降至 `20%` 不透明度並開啟滑鼠穿透。

## Elevation & Depth

本系統在面板內部採用 **純色調分層（Tonal Layering）與零內部陰影** 策略。視窗整體的懸浮深度完全交由 macOS 原生 `NSPopover` 視窗陰影與 `NSVisualEffectView(.popover)` 背景毛玻璃承擔；面板內部所有區塊、徽章、柱狀圖與進度軌一律保持平坦銳利，僅透過 `chromeSurface` 次級底色與 `1px` 髮絲線區分層級。唯一具有層疊對比的元件為進度軌上的「時間基準游標針」，以 `4px` 寬反向底襯包裹 `2px` 寬高對比指針，確保壓在任何色棒上皆清晰可辨。

### Named Rules
**The Zero-Nested-Card Rule.** Popover 本身已是懸浮卡片容器，內部嚴禁再包裹圓角背景卡片或帶陰影方盒；所有群組一律以空間節奏與 `1px` 髮絲線劃分。

## Shapes

全系統採用連續曲率圓角（Continuous Squircle）：
- **進度軌與游標針**：`7px` 高軌道搭配全圓角膠囊端點（`3.5px` radius）；系統列微縮電量條為 `3.6px` 高搭配 `1.8px` 全圓角；時間基準游標針為 `2px × 11.5px` 垂直膠囊。
- **柱狀圖與微型徽章**：7 日柱狀圖柱體採用 `3px` 微圓角（高度上限 `38px`，非零數值保底高度 `6.5px`）；方案與點數徽章採用 `4px` 圓角；工具按鈕與內聯恢復橫幅採用 `5px–6px` 圓角。

## Components

### Chrome Icon Buttons
- **Shape & Size:** `26px × 24px` 緊湊矩形，圓角 `5px`。
- **States:** 預設透明底配次級文字色；Hover 時於 `150ms ease-out` 浮現微灰底塊（`track-dark` / `track-light`）並提亮圖示；啟用態（如開啟設定頁時）轉為 15% 青翠底襯與青翠圖示；同步中刷新鈕以 `0.9s` 線性旋轉回饋並自動鎖定防連點；支援 `⌘R` 與 `⌘,` 鍵盤快捷鍵。

### Metric Tag Badges
- **Style:** 單行緊湊膠囊（圓角 `4px`，內距 `2px 6px`，`10px` 等寬字）。
- **Variants:** Prominent 變體（`PRO` 方案標籤）使用 16%／12% 青翠底襯配青翠字；Neutral 變體（Credits 點數、重置券數量、快取標記）使用中性微灰底配次級文字色。

### Inline Recovery Banners
- **Behavior:** 當 CLI 未登入或憑證過期時，於該平台區塊內聯展開（圓角 `6px`，琥珀色 13%／10% 底襯與 `1px` 28% 琥珀描邊），左側為 `exclamationmark.triangle.fill` 警示圖示與兩行內問題說明，右側附帶一鍵複製恢復指令按鈕（如 `複製 codex login` / `複製 agy login`，點擊後即時切換為「已複製」狀態回饋），絕不彈出阻斷式 Modal。

### Pace-Aware Quota Meter (Signature Component)
同軸整合額度存量與時間流逝的核心視覺元件，由三層垂直緊湊列組成（間距 `5px`）：
1. **讀數列**：左側為視窗名稱（`12px Medium`）與動態配速判讀文案（`10.5px`，如 `儲備充裕 +74%`、`配速正常`、`滿額待命`，或超速時以琥珀／紅粗體顯示 `超速 · 約 1d 18h 後耗盡`）；右側為等寬粗體剩餘百分比（`13px Semibold`）。
2. **雙軸軌道（`7px` 高）**：底層為內凹感中性槽；中層由左至右填塗剩餘額度實心色棒；當視窗已觸發倒數計時，於 `x = 剩餘時間比例` 處垂直貫穿繪製高 `13px` 的雙層高對比時間基準游標針。若色棒短於游標針（超速落後），兩者之間的缺口區段自動鋪上與警示等級同色系的半透明警示底色。
3. **時間軸註腳列（`10.5px` 等寬字）**：左側顯示相對倒數與絕對重置時間（如 `5d 13h 後重置 · 12/20 02:12`），右側以微型垂直針圖示標明 `時間線 79%`，讓游標針意義不言自明。

### Seven-Day Token Column Chart
- **Structure:** 頂部明確標示資料歸屬（`Codex 近 7 日 Token 用量`）與 7 日總計；中央為 7 根等寬 `38px` 高槽位柱體，每柱上方標註緊湊數值、下方標註日期（當日標為 `今日`），滑鼠懸停可檢視當日精確至個位數的完整 Token 消耗；底部單行呈現今日快取命中率、輸出量與生涯累計 Token 數。

### Header View Switcher & Per-Project Leaderboard
- **Header Segmented Pill:** 位於頂部 `chromeSurface` 工具列內，以 `6px` 外圓角微槽包覆 `額度總覽`（`⌘1`）與 `專案排行`（`⌘2`）雙視圖切換鈕，維持首頁零捲動的同時提供深度專案歸戶分析；即時同步時間戳則常駐顯示於底部狀態列。
- **Notion Leaderboard Status Strip:** 嵌入於「專案排行」篩選摘要區下方的 `28px` 單行次級狀態列（含 `1px` 髮絲分隔線共 `29px`）。未綁定時提供可關閉的單行「連結設定」引導；綁定後左側以青翠圓點／旋轉同步圖示／琥珀警示圖示呈現同步進度與累計追蹤筆數，右側提供「立即同步」與「開啟 Notion 表」微按鈕。
- **Dual-Provider Segmented Project Row:** 每一專案列由資料夾語意圖示（含 Codex 用量時為 Vernier Teal 青翠色，純 Antigravity 專案為冷銀石墨色 `agy-segment`）、專案名稱（常駐可聚焦 Finder 快速開啟鈕與右鍵複製路徑）、`6px` 高真實總池佔比雙段構成進度軌（色棒總長對應佔全體總池比例 `0%–100%`，左段青翠與右段冷銀石墨之間保留 `1.5px` 卡尺分界微縫與 `3.5px` 最小可見寬度），以及底行對話場次、快取命中率與輸出 Token 明細組成。超長清單依 Grok Bot 區塊與 Notion 狀態列顯示狀態動態錨定 `580px`／`609px` 或 `495px`／`524px` 穩定視口高度（使面板總高與首頁 `759px` / `674px` 精準對齊，一頁完整呈現 8 列或 9 列整數專案零腰斬）並提供綁定真實捲動偏移量的 `3px` 動態比例捲動軌與底部漸層遮罩。

## Do's and Don'ts

### Do:
- **Do** 在新增任何平台的額度軌時，同時提供「剩餘額度比例」與「剩餘時間基準刻度」，維持同軸配速判讀的一致性。
- **Do** 在頂層統計區塊標題中明確標示資料來源平台（如 `Codex 近 7 日 Token 用量`），避免多平台並陳時產生範圍誤導。
- **Do** 將所有布林核取控制項（包含底部快速開關與設定頁選項）統一為方形核取語彙（Checkbox / `checkmark.square.fill`），將圓形圖示保留給互斥單選（Radio Group）。
- **Do** 為系統列微縮欄位保留動態字串寬度計算，確保 `100%` 三位數與平台縮寫標籤之間保有至少 `5px` 清晰間距。

### Don't:
- **Don't** 在 Popover 內部的區塊外圍再包裹圓角卡片背景或陰影外框。
- **Don't** 在柱狀圖或輔助徽章中引入青翠、琥珀、信號紅與石墨灰以外的額外彩色（如亮藍或紫色峰值柱）。
- **Don't** 在額度尚未登入或無有效視窗桶時顯示假造的方案徽章或重複的空狀態提示句。
