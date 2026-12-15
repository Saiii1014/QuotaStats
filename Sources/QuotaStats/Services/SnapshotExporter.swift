import AppKit
import Foundation
import SwiftUI

@MainActor
enum SnapshotExporter {
    /// 供開源倉庫 README 展示使用：100% 合成示範數據，不洩漏任何本機個人帳號點數與紀錄
    static func exportPublicDemoDocs(to outputDirPath: String) throws {
        let outDir = URL(fileURLWithPath: outputDirPath, isDirectory: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let demoHealthyStore = makePublicDemoHealthyStore()
        let alertStore = makeStressScenarioStore()

        try renderPopoverView(
            DashboardPopoverView(store: demoHealthyStore, solidSnapshotBackground: true)
                .environment(\.colorScheme, .dark),
            appearanceName: .darkAqua,
            to: outDir.appendingPathComponent("preview-popover-dark.png")
        )

        try renderPopoverView(
            DashboardPopoverView(store: demoHealthyStore, solidSnapshotBackground: true)
                .environment(\.colorScheme, .light),
            appearanceName: .aqua,
            to: outDir.appendingPathComponent("preview-popover-light.png")
        )

        let demoProjectsStore = makePublicDemoHealthyStore()
        demoProjectsStore.selectedTab = .projects
        try renderPopoverView(
            DashboardPopoverView(store: demoProjectsStore, solidSnapshotBackground: true)
                .environment(\.colorScheme, .dark),
            appearanceName: .darkAqua,
            to: outDir.appendingPathComponent("preview-projects-dark.png")
        )

        try renderMenuBarShowcase(
            liveStore: demoHealthyStore,
            alertStore: alertStore,
            to: outDir.appendingPathComponent("preview-menubar.png")
        )
    }

    private static func makePublicDemoHealthyStore() -> QuotaStore {
        let now = Date()
        let store = QuotaStore(mockMode: true)
        store.now = now
        store.launchAtLogin = true

        store.codex = CodexSnapshot(
            planType: "PRO",
            buckets: [
                QuotaWindowBucket(
                    id: "codex-primary",
                    label: "每週限額",
                    shortLabel: "7d",
                    remainingFraction: 0.72,
                    windowDurationSeconds: 7 * 24 * 3600,
                    resetDate: now.addingTimeInterval(7 * 24 * 3600 * 0.58)
                )
            ],
            creditsBalance: 25000,
            creditsUnlimited: false,
            resetCreditsAvailable: 1,
            dailyBuckets: [
                DailyTokenBucket(dateString: "2026-12-08", shortDayLabel: "12/08", tokens: 120_000_000),
                DailyTokenBucket(dateString: "2026-12-09", shortDayLabel: "12/09", tokens: 245_000_000),
                DailyTokenBucket(dateString: "2026-12-10", shortDayLabel: "12/10", tokens: 190_000_000),
                DailyTokenBucket(dateString: "2026-12-11", shortDayLabel: "12/11", tokens: 310_000_000),
                DailyTokenBucket(dateString: "2026-12-12", shortDayLabel: "12/12", tokens: 480_000_000),
                DailyTokenBucket(dateString: "2026-12-13", shortDayLabel: "12/13", tokens: 275_000_000),
                DailyTokenBucket(dateString: "2026-12-14", shortDayLabel: "今日", tokens: 164_000_000)
            ],
            todaySessionStats: LocalSessionTokenStats(
                inputTokens: 158_000_000,
                cachedInputTokens: 150_100_000,
                outputTokens: 6_000_000,
                reasoningTokens: 1_200_000,
                totalTokens: 164_000_000,
                sessionCount: 9
            ),
            lifetimeTokens: 8_420_000_000,
            streakDays: 12,
            isFromOfflineCache: false,
            errorMessage: nil,
            updatedAt: now.addingTimeInterval(-8)
        )

        store.antigravity = AntigravitySnapshot(
            groups: [
                AntigravityGroupSnapshot(
                    id: "gemini",
                    title: "Gemini 模型池",
                    modelsHint: "Gemini 4 Neon, Gemini 4 Carbon 等 6 款",
                    buckets: [
                        QuotaWindowBucket(
                            id: "agy-gemini-5h",
                            label: "5 小時限額",
                            shortLabel: "5h",
                            remainingFraction: 0.84,
                            windowDurationSeconds: 5 * 3600,
                            resetDate: now.addingTimeInterval(5 * 3600 * 0.62)
                        ),
                        QuotaWindowBucket(
                            id: "agy-gemini-weekly",
                            label: "每週限額",
                            shortLabel: "7d",
                            remainingFraction: 0.91,
                            windowDurationSeconds: 7 * 24 * 3600,
                            resetDate: now.addingTimeInterval(7 * 24 * 3600 * 0.78)
                        )
                    ]
                ),
                AntigravityGroupSnapshot(
                    id: "3p",
                    title: "Claude & GPT 模型池",
                    modelsHint: "Claude Opus 5.5, Claude Sonnet 5.5",
                    buckets: [
                        QuotaWindowBucket(
                            id: "agy-3p-5h",
                            label: "5 小時限額",
                            shortLabel: "5h",
                            remainingFraction: 0.36,
                            windowDurationSeconds: 5 * 3600,
                            resetDate: now.addingTimeInterval(5 * 3600 * 0.64)
                        ),
                        QuotaWindowBucket(
                            id: "agy-3p-weekly",
                            label: "每週限額",
                            shortLabel: "7d",
                            remainingFraction: 0.82,
                            windowDurationSeconds: 7 * 24 * 3600,
                            resetDate: now.addingTimeInterval(7 * 24 * 3600 * 0.78)
                        )
                    ]
                )
            ],
            isFromOfflineCache: false,
            errorMessage: nil,
            updatedAt: now.addingTimeInterval(-8)
        )

        store.grokBot = GrokBotSnapshot(
            isInstalled: true,
            isSignedIn: true,
            planName: "PREMIUM",
            isTrial: false,
            isTeamSeat: false,
            prepaidBalanceCents: 0,
            buckets: [
                QuotaWindowBucket(
                    id: "grokbot-weekly",
                    label: "每週共享限額",
                    shortLabel: "7d",
                    remainingFraction: 0.94,
                    windowDurationSeconds: 7 * 24 * 3600,
                    resetDate: now.addingTimeInterval(7 * 24 * 3600 * 0.72)
                )
            ],
            cacheReadAt: now.addingTimeInterval(-420),
            appVersion: "1.11.1",
            errorMessage: nil,
            updatedAt: now.addingTimeInterval(-8)
        )

        let sampleProjects: [ProjectTokenRecord] = [
            ProjectTokenRecord(
                id: "demo-1",
                projectName: "core-api-gateway",
                displayPath: "~/Workspace/core-api-gateway",
                fullPath: nil,
                isUnassigned: false,
                codexTokens: 482_000_000,
                agyTokens: 238_000_000,
                codexInputTokens: 472_000_000,
                codexCachedTokens: 453_120_000,
                codexOutputTokens: 10_000_000,
                agyInputTokens: 232_000_000,
                agyCachedTokens: 215_760_000,
                agyOutputTokens: 6_000_000,
                codexSessions: 18,
                agySessions: 9,
                lastActiveAt: now.addingTimeInterval(-120)
            ),
            ProjectTokenRecord(
                id: "demo-2",
                projectName: "ios-mobile-app",
                displayPath: "~/Workspace/ios-mobile-app",
                fullPath: nil,
                isUnassigned: false,
                codexTokens: 145_000_000,
                agyTokens: 315_000_000,
                codexInputTokens: 141_000_000,
                codexCachedTokens: 132_540_000,
                codexOutputTokens: 4_000_000,
                agyInputTokens: 306_000_000,
                agyCachedTokens: 287_640_000,
                agyOutputTokens: 9_000_000,
                codexSessions: 6,
                agySessions: 14,
                lastActiveAt: now.addingTimeInterval(-1800)
            ),
            ProjectTokenRecord(
                id: "demo-3",
                projectName: "QuotaStats",
                displayPath: "~/Workspace/QuotaStats",
                fullPath: nil,
                isUnassigned: false,
                codexTokens: 0,
                agyTokens: 194_000_000,
                codexInputTokens: 0,
                codexCachedTokens: 0,
                codexOutputTokens: 0,
                agyInputTokens: 189_000_000,
                agyCachedTokens: 175_770_000,
                agyOutputTokens: 5_000_000,
                codexSessions: 0,
                agySessions: 5,
                lastActiveAt: now.addingTimeInterval(-30)
            ),
            ProjectTokenRecord(
                id: "demo-4",
                projectName: "analytics-worker",
                displayPath: "~/Workspace/analytics-worker",
                fullPath: nil,
                isUnassigned: false,
                codexTokens: 128_000_000,
                agyTokens: 0,
                codexInputTokens: 125_000_000,
                codexCachedTokens: 115_000_000,
                codexOutputTokens: 3_000_000,
                agyInputTokens: 0,
                agyCachedTokens: 0,
                agyOutputTokens: 0,
                codexSessions: 7,
                agySessions: 0,
                lastActiveAt: now.addingTimeInterval(-7200)
            ),
            ProjectTokenRecord(
                id: "__unassigned__",
                projectName: "全域對話",
                displayPath: "未綁定特定專案目錄",
                fullPath: nil,
                isUnassigned: true,
                codexTokens: 34_000_000,
                agyTokens: 52_000_000,
                codexInputTokens: 33_000_000,
                codexCachedTokens: 29_700_000,
                codexOutputTokens: 1_000_000,
                agyInputTokens: 50_000_000,
                agyCachedTokens: 44_000_000,
                agyOutputTokens: 2_000_000,
                codexSessions: 3,
                agySessions: 4,
                lastActiveAt: now.addingTimeInterval(-14400)
            )
        ]

        store.projectUsage = ProjectUsageSnapshot(
            todayRecords: Array(sampleProjects.prefix(3)),
            sevenDayRecords: sampleProjects,
            thirtyDayRecords: sampleProjects,
            updatedAt: now
        )

        store.notionConfig = NotionSyncConfig(
            databaseId: "00000000-0000-0000-0000-000000000000",
            databaseTitle: "QuotaStats 專案 Token 每日排行",
            databaseURL: "https://www.notion.so/",
            titlePropertyName: "紀錄標題",
            autoSyncInterval: .thirtyMinutes,
            includeUnassigned: true,
            distinguishDevice: false,
            deviceLabel: "MacBook-Pro"
        )
        store.notionStatus = NotionSyncStatus(
            phase: .idle,
            lastSyncedAt: now.addingTimeInterval(-180),
            lastSyncedRowCount: 5,
            totalTrackedRows: 34
        )
        store.agyCLIHealth = CLIToolHealthStatus(phase: .installed(version: "v1.5.31", path: "~/.local/bin/agy"))
        store.codexCLIHealth = CLIToolHealthStatus(phase: .installed(version: "v0.177.4", path: "~/.local/bin/codex"))
        return store
    }

    /// 供 `--render-snapshots <dir>` 使用：擷取真實本機數據與各邊界狀態的 2x 視網膜 PNG 快照
    static func exportAllSnapshots(to outputDirPath: String) async throws {
        let outDir = URL(fileURLWithPath: outputDirPath, isDirectory: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        // 1. 先抓取使用者本機真實即時資料
        let liveStore = QuotaStore(mockMode: false)
        await liveStore.refreshAll(force: true)

        // 2. 渲染真實資料 — 深色模式與淺色模式
        try renderPopoverView(
            DashboardPopoverView(store: liveStore, solidSnapshotBackground: true)
                .environment(\.colorScheme, .dark),
            appearanceName: .darkAqua,
            to: outDir.appendingPathComponent("macos-popover-dark.png")
        )

        try renderPopoverView(
            DashboardPopoverView(store: liveStore, solidSnapshotBackground: true)
                .environment(\.colorScheme, .light),
            appearanceName: .aqua,
            to: outDir.appendingPathComponent("macos-popover-light.png")
        )

        // 2b. 渲染真實本機專案排行（深色與淺色）
        liveStore.selectedTab = .projects
        try renderPopoverView(
            DashboardPopoverView(store: liveStore, solidSnapshotBackground: true)
                .environment(\.colorScheme, .dark),
            appearanceName: .darkAqua,
            to: outDir.appendingPathComponent("macos-popover-projects-dark.png")
        )
        try renderPopoverView(
            DashboardPopoverView(store: liveStore, solidSnapshotBackground: true)
                .environment(\.colorScheme, .light),
            appearanceName: .aqua,
            to: outDir.appendingPathComponent("macos-popover-projects-light.png")
        )
        liveStore.selectedTab = .overview

        // 3. 渲染壓力與超速吃緊警示態（驗證 ≤25% 琥珀色、≤10% 警示紅與時間基準落後缺口）
        let alertStore = makeStressScenarioStore()
        try renderPopoverView(
            DashboardPopoverView(store: alertStore, solidSnapshotBackground: true)
                .environment(\.colorScheme, .dark),
            appearanceName: .darkAqua,
            to: outDir.appendingPathComponent("macos-popover-alert-states.png")
        )

        // 4. 渲染內聯偏好設定頁（未綁定表單態與已綁定管理態）與錯誤恢復態
        let settingsStore = makeStressScenarioStore()
        settingsStore.isMenuBarCurrentlyOccluded = true
        settingsStore.showingSettings = true
        try renderPopoverView(
            DashboardPopoverView(store: settingsStore, solidSnapshotBackground: true)
                .environment(\.colorScheme, .dark),
            appearanceName: .darkAqua,
            to: outDir.appendingPathComponent("macos-popover-settings.png")
        )

        let settingsConnectedStore = makePublicDemoHealthyStore()
        settingsConnectedStore.showingSettings = true
        try renderPopoverView(
            DashboardPopoverView(store: settingsConnectedStore, solidSnapshotBackground: true)
                .environment(\.colorScheme, .dark),
            appearanceName: .darkAqua,
            to: outDir.appendingPathComponent("macos-popover-settings-connected.png")
        )

        let errorStore = makeErrorRecoveryStore()
        try renderPopoverView(
            DashboardPopoverView(store: errorStore, solidSnapshotBackground: true)
                .environment(\.colorScheme, .dark),
            appearanceName: .darkAqua,
            to: outDir.appendingPathComponent("macos-popover-error-recovery.png")
        )

        // 5. 渲染 Menu Bar 三種頂部樣式 ×（平時單色 vs 低額度警示色）對照條
        try renderMenuBarShowcase(
            liveStore: liveStore,
            alertStore: alertStore,
            to: outDir.appendingPathComponent("macos-menubar-variants.png")
        )
    }

    private static func renderPopoverView<V: View>(
        _ view: V,
        appearanceName: NSAppearance.Name,
        to fileURL: URL
    ) throws {
        let appearance = NSAppearance(named: appearanceName)
        let hosting = NSHostingView(rootView: view)
        hosting.appearance = appearance

        let fitting = hosting.fittingSize
        let size = NSSize(width: max(fitting.width, 368), height: max(fitting.height, 200))
        hosting.frame = NSRect(origin: .zero, size: size)

        // 放入無邊框離屏視窗確保 AppKit 完整完成排版與字體光柵化
        let offscreenWindow = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        offscreenWindow.appearance = appearance
        offscreenWindow.contentView = hosting
        hosting.layoutSubtreeIfNeeded()

        let scale: CGFloat = 2.0
        let pixelW = Int(size.width * scale)
        let pixelH = Int(size.height * scale)

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelW,
            pixelsHigh: pixelH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            throw NSError(domain: "SnapshotExporter", code: 1, userInfo: [NSLocalizedDescriptionKey: "建立 Bitmap 失敗"])
        }
        rep.size = size

        if let appearance {
            appearance.performAsCurrentDrawingAppearance {
                hosting.cacheDisplay(in: hosting.bounds, to: rep)
            }
        } else {
            hosting.cacheDisplay(in: hosting.bounds, to: rep)
        }

        guard let pngData = rep.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "SnapshotExporter", code: 2, userInfo: [NSLocalizedDescriptionKey: "編碼 PNG 失敗"])
        }
        try pngData.write(to: fileURL, options: .atomic)
        offscreenWindow.orderOut(nil)
    }

    private static func renderMenuBarShowcase(
        liveStore: QuotaStore,
        alertStore: QuotaStore,
        to fileURL: URL
    ) throws {
        struct StripRow: Identifiable {
            let id = UUID()
            let caption: String
            let isDarkBar: Bool
            let image: NSImage
        }

        let fullHundredAgy = QuotaStore.MenuBarMetricSummary(
            tag: "AGY",
            percent: 100,
            fraction: 1.0,
            severity: .healthy,
            hasError: false
        )

        let rows: [StripRow] = [
            StripRow(
                caption: "預設三欄並排（雙行＋進度條 · 深色系統列 · 含 100% 寬度驗證）",
                isDarkBar: true,
                image: StatusBarRenderer.renderStatusImage(
                    items: [liveStore.codexMenuSummary, fullHundredAgy, liveStore.grokMenuSummary],
                    style: .barWithText,
                    alwaysColorize: false,
                    isDarkMenuBar: true
                )
            ),
            StripRow(
                caption: "預設三欄並排（雙行＋進度條 · 淺色系統列 · 額度健康原生單色）",
                isDarkBar: false,
                image: StatusBarRenderer.renderStatusImage(
                    items: liveStore.activeMenuBarSummaries,
                    style: .barWithText,
                    alwaysColorize: false,
                    isDarkMenuBar: false
                )
            ),
            StripRow(
                caption: "低額度預警（≤25% 琥珀黃 & ≤10% 警示紅自動亮燈）",
                isDarkBar: true,
                image: StatusBarRenderer.renderStatusImage(
                    items: alertStore.activeMenuBarSummaries,
                    style: .barWithText,
                    alwaysColorize: false,
                    isDarkMenuBar: true
                )
            ),
            StripRow(
                caption: "樣式切換：極簡雙行百分比（最省瀏海右側寬度）",
                isDarkBar: true,
                image: StatusBarRenderer.renderStatusImage(
                    items: liveStore.activeMenuBarSummaries,
                    style: .compactText,
                    alwaysColorize: false,
                    isDarkMenuBar: true
                )
            ),
            StripRow(
                caption: "樣式切換：迷你圓環量表（支援平時常駐狀態色）",
                isDarkBar: true,
                image: StatusBarRenderer.renderStatusImage(
                    items: [liveStore.codexMenuSummary, alertStore.agyMenuSummary, alertStore.grokMenuSummary],
                    style: .ringWithText,
                    alwaysColorize: true,
                    isDarkMenuBar: true
                )
            )
        ]

        let hudDockedImg = StatusBarRenderer.renderStatusImage(
            items: [liveStore.codexMenuSummary, fullHundredAgy, liveStore.grokMenuSummary],
            style: .barWithText,
            alwaysColorize: false,
            isDarkMenuBar: true
        )
        let hudCapsuleImg = StatusBarRenderer.renderStatusImage(
            items: alertStore.activeMenuBarSummaries,
            style: .compactText,
            alwaysColorize: false,
            isDarkMenuBar: true
        )

        let showcaseView = VStack(alignment: .leading, spacing: 10) {
            Text("QuotaStats 系統列與黑瀏海動態島實繪檢視")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)

            // 新增：選單列滿載突圍 — 黑瀏海下緣一體化動態島 vs 自由拖曳微膠囊 HUD
            VStack(alignment: .leading, spacing: 4) {
                Text("選單列滿載補位：黑瀏海動態島（左）與可拖曳微膠囊（右）")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color(white: 0.72))

                ZStack(alignment: .top) {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.16, green: 0.19, blue: 0.24),
                                    Color(red: 0.11, green: 0.13, blue: 0.17)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                    HStack(alignment: .top, spacing: 8) {
                        // 左：模擬 MacBook 185pt 實體黑瀏海正下緣無縫延伸動態島
                        VStack(spacing: 0) {
                            NotchChinShape(earRadius: 4, bottomRadius: 6)
                                .fill(Color(red: 0.02, green: 0.02, blue: 0.03))
                                .frame(width: 196, height: 14)
                                .overlay(
                                    Circle()
                                        .fill(Color(red: 0.08, green: 0.10, blue: 0.14))
                                        .frame(width: 5, height: 5)
                                )
                            NotchHUDContentView(renderedImage: hudDockedImg, dockedToNotch: true)
                                .offset(y: -1)
                        }

                        Spacer(minLength: 2)

                        // 右：拖離瀏海後的四邊圓角懸浮微膠囊 HUD
                        VStack(alignment: .trailing, spacing: 0) {
                            Spacer(minLength: 13)
                            NotchHUDContentView(renderedImage: hudCapsuleImg, dockedToNotch: false)
                        }
                    }
                    .padding(.horizontal, 8)
                }
                .frame(height: 46)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }

            ForEach(rows) { row in
                VStack(alignment: .leading, spacing: 4) {
                    Text(row.caption)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color(white: 0.72))

                    HStack {
                        Spacer()
                        Image(nsImage: row.image)
                        Image(systemName: "wifi")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(row.isDarkBar ? Color.white.opacity(0.9) : Color.black.opacity(0.85))
                        Text("12:09")
                            .font(.system(size: 12, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(row.isDarkBar ? Color.white.opacity(0.9) : Color.black.opacity(0.85))
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(row.isDarkBar ? Color(red: 0.14, green: 0.16, blue: 0.20) : Color(red: 0.90, green: 0.92, blue: 0.95))
                    )
                }
            }
        }
        .padding(16)
        .frame(width: 368)
        .background(Color(red: 0.09, green: 0.10, blue: 0.12))

        try renderPopoverView(showcaseView, appearanceName: .darkAqua, to: fileURL)
    }

    // MARK: - 壓力與邊界測試情境建構

    private static func makeStressScenarioStore() -> QuotaStore {
        let now = Date()
        let store = QuotaStore(mockMode: true)
        store.now = now

        // Codex：剩餘 21%（琥珀黃），但時間還剩 65%（嚴重超速燃燒）
        store.codex = CodexSnapshot(
            planType: "PRO",
            buckets: [
                QuotaWindowBucket(
                    id: "codex-primary",
                    label: "每週限額",
                    shortLabel: "7d",
                    remainingFraction: 0.21,
                    windowDurationSeconds: 7 * 24 * 3600,
                    resetDate: now.addingTimeInterval(7 * 24 * 3600 * 0.65)
                )
            ],
            creditsBalance: 14250,
            creditsUnlimited: false,
            resetCreditsAvailable: 1,
            dailyBuckets: [
                DailyTokenBucket(dateString: "2026-12-08", shortDayLabel: "12/08", tokens: 185_000_000),
                DailyTokenBucket(dateString: "2026-12-09", shortDayLabel: "12/09", tokens: 320_000_000),
                DailyTokenBucket(dateString: "2026-12-10", shortDayLabel: "12/10", tokens: 410_000_000),
                DailyTokenBucket(dateString: "2026-12-11", shortDayLabel: "12/11", tokens: 295_000_000),
                DailyTokenBucket(dateString: "2026-12-12", shortDayLabel: "12/12", tokens: 809_000_000),
                DailyTokenBucket(dateString: "2026-12-13", shortDayLabel: "12/13", tokens: 512_000_000),
                DailyTokenBucket(dateString: "2026-12-14", shortDayLabel: "今日", tokens: 640_000_000)
            ],
            todaySessionStats: LocalSessionTokenStats(
                inputTokens: 628_000_000,
                cachedInputTokens: 596_600_000,
                outputTokens: 12_000_000,
                reasoningTokens: 3_400_000,
                totalTokens: 640_000_000,
                sessionCount: 14
            ),
            lifetimeTokens: 12_850_000_000,
            streakDays: 6,
            isFromOfflineCache: false,
            errorMessage: nil,
            updatedAt: now.addingTimeInterval(-25)
        )

        // Antigravity：Gemini 5h 僅剩 8%（警示紅），每週剩 74%（儲備充裕）；Claude/GPT 5h 剩 42%（時間僅剩 15%，配速極充裕）
        store.antigravity = AntigravitySnapshot(
            groups: [
                AntigravityGroupSnapshot(
                    id: "gemini",
                    title: "Gemini 模型池",
                    modelsHint: "Gemini 4 Neon, Gemini 4 Carbon 等 6 款",
                    buckets: [
                        QuotaWindowBucket(
                            id: "agy-gemini-5h",
                            label: "5 小時限額",
                            shortLabel: "5h",
                            remainingFraction: 0.08,
                            windowDurationSeconds: 5 * 3600,
                            resetDate: now.addingTimeInterval(5 * 3600 * 0.52)
                        ),
                        QuotaWindowBucket(
                            id: "agy-gemini-weekly",
                            label: "每週限額",
                            shortLabel: "7d",
                            remainingFraction: 0.74,
                            windowDurationSeconds: 7 * 24 * 3600,
                            resetDate: now.addingTimeInterval(7 * 24 * 3600 * 0.55)
                        )
                    ]
                ),
                AntigravityGroupSnapshot(
                    id: "3p",
                    title: "Claude & GPT 模型池",
                    modelsHint: "Claude Opus 5.5, Claude Sonnet 5.5",
                    buckets: [
                        QuotaWindowBucket(
                            id: "agy-3p-5h",
                            label: "5 小時限額",
                            shortLabel: "5h",
                            remainingFraction: 0.42,
                            windowDurationSeconds: 5 * 3600,
                            resetDate: now.addingTimeInterval(5 * 3600 * 0.12)
                        ),
                        QuotaWindowBucket(
                            id: "agy-3p-weekly",
                            label: "每週限額",
                            shortLabel: "7d",
                            remainingFraction: 0.88,
                            windowDurationSeconds: 7 * 24 * 3600,
                            resetDate: now.addingTimeInterval(7 * 24 * 3600 * 0.70)
                        )
                    ]
                )
            ],
            isFromOfflineCache: false,
            errorMessage: nil,
            updatedAt: now.addingTimeInterval(-25)
        )

        store.grokBot = GrokBotSnapshot(
            isInstalled: true,
            isSignedIn: true,
            planName: "PREMIUM",
            isTrial: false,
            isTeamSeat: false,
            prepaidBalanceCents: 1500,
            buckets: [
                QuotaWindowBucket(
                    id: "grokbot-weekly",
                    label: "每週共享限額",
                    shortLabel: "7d",
                    remainingFraction: 0.19,
                    windowDurationSeconds: 7 * 24 * 3600,
                    resetDate: now.addingTimeInterval(7 * 24 * 3600 * 0.50)
                )
            ],
            cacheReadAt: now.addingTimeInterval(-120),
            appVersion: "1.11.1",
            errorMessage: nil,
            updatedAt: now.addingTimeInterval(-25)
        )
        store.agyCLIHealth = CLIToolHealthStatus(phase: .installed(version: "v1.5.31", path: "~/.local/bin/agy"))
        store.codexCLIHealth = CLIToolHealthStatus(phase: .installed(version: "v0.177.4", path: "~/.local/bin/codex"))
        return store
    }

    private static func makeErrorRecoveryStore() -> QuotaStore {
        let now = Date()
        let store = QuotaStore(mockMode: true)
        store.now = now
        store.codex = CodexSnapshot(
            planType: "CODEX",
            buckets: [],
            creditsBalance: nil,
            creditsUnlimited: false,
            resetCreditsAvailable: 0,
            dailyBuckets: [],
            todaySessionStats: LocalSessionTokenStats(),
            lifetimeTokens: nil,
            streakDays: nil,
            isFromOfflineCache: true,
            errorMessage: "codex 尚未登入或憑證已過期，請點擊右側一鍵登入帳號",
            recoveryKind: .authRequired,
            updatedAt: now
        )
        store.antigravity = AntigravitySnapshot(
            groups: [],
            isFromOfflineCache: true,
            errorMessage: "本機尚未安裝必要元件 Antigravity CLI (agy)",
            recoveryKind: .missingBinary,
            updatedAt: now
        )
        store.grokBot = GrokBotSnapshot(
            isInstalled: true,
            isSignedIn: false,
            planName: "GROK",
            isTrial: false,
            isTeamSeat: false,
            prepaidBalanceCents: 0,
            buckets: [],
            cacheReadAt: nil,
            appVersion: "1.11.1",
            errorMessage: "Grok Bot 尚未登入帳號，請開啟 Grok Bot 完成登入",
            updatedAt: now
        )
        return store
    }
}
