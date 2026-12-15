import AppKit
import SwiftUI

struct DashboardPopoverView: View {
    @ObservedObject var store: QuotaStore
    /// 離屏快照渲染時使用實心背景以確保截圖對比度與真實面板一致
    var solidSnapshotBackground: Bool = false

    @Environment(\.colorScheme) private var colorScheme
    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            Rectangle()
                .fill(QuotaPalette.hairline(isDark: isDark))
                .frame(height: 1)

            if store.showingSettings {
                SettingsInlineView(store: store)
                    .transition(.opacity)
            } else if store.selectedTab == .projects {
                ProjectLeaderboardView(store: store)
                    .transition(.opacity)
            } else {
                mainInstrumentBody
                    .transition(.opacity)
            }

            Rectangle()
                .fill(QuotaPalette.hairline(isDark: isDark))
                .frame(height: 1)

            footerBar
        }
        .frame(width: 368)
        .background {
            if solidSnapshotBackground {
                QuotaPalette.canvasFallback(isDark: isDark)
            } else {
                ZStack {
                    PopoverVisualEffectBackground()
                    QuotaPalette.canvasFallback(isDark: isDark).opacity(isDark ? 0.35 : 0.25)
                }
            }
        }
    }

    // MARK: - 頂部次級工具列

    private var headerBar: some View {
        HStack(spacing: 7) {
            Image(systemName: "gauge.with.dots.needle.67percent")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(QuotaPalette.healthyFill(isDark: isDark))

            Text("QuotaStats")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary)
                .help(lastSyncHelpText)

            Spacer(minLength: 4)

            HeaderTabSwitcher(
                selectedTab: $store.selectedTab,
                showingSettings: $store.showingSettings
            )

            HStack(spacing: 2) {
                ChromeIconButton(
                    systemName: "arrow.clockwise",
                    label: "立即重新同步額度 (\(lastSyncHelpText) · ⌘R)",
                    isSpinning: store.isRefreshing,
                    isDisabled: store.isRefreshing
                ) {
                    Task { await store.refreshAll(force: true) }
                }
                .keyboardShortcut("r", modifiers: .command)

                ChromeIconButton(
                    systemName: store.showingSettings ? "xmark" : "slider.horizontal.3",
                    label: store.showingSettings ? "返回儀表板 (⌘,)" : "開啟顯示與預警設定 (⌘,)",
                    isActive: store.showingSettings
                ) {
                    withAnimation(.easeOut(duration: 0.16)) {
                        store.showingSettings.toggle()
                    }
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8.5)
        .background(QuotaPalette.chromeSurface(isDark: isDark))
    }

    private var lastSyncHelpText: String {
        if store.isRefreshing {
            return "同步中…"
        }
        if let last = store.lastUpdatedDate {
            return QuotaFormatting.relativeUpdatedText(from: last, now: store.now)
        }
        return "等待同步"
    }

    private var syncStatusInlineText: String {
        if store.isRefreshing {
            return "同步中…"
        }
        if let last = store.lastUpdatedDate {
            return QuotaFormatting.relativeUpdatedText(from: last, now: store.now)
        }
        return "等待同步"
    }

    // MARK: - 主儀表板內容（零套娃卡片，純粹水平分隔與精密階層）

    private var mainInstrumentBody: some View {
        VStack(alignment: .leading, spacing: 0) {
            codexSection
                .padding(.horizontal, 15)
                .padding(.top, 11)
                .padding(.bottom, 11)

            sectionDivider

            antigravitySection
                .padding(.horizontal, 15)
                .padding(.top, 11)
                .padding(.bottom, 11)

            if shouldShowGrokSectionInOverview {
                sectionDivider

                grokBotSection
                    .padding(.horizontal, 15)
                    .padding(.top, 11)
                    .padding(.bottom, 11)
            }

            sectionDivider

            tokenChartSection
                .padding(.horizontal, 15)
                .padding(.top, 10.5)
                .padding(.bottom, 11.5)
        }
    }

    private var shouldShowGrokSectionInOverview: Bool {
        if store.showGrokInMenuBar { return true }
        if let grok = store.grokBot, grok.isInstalled { return true }
        return false
    }

    // MARK: - Codex 儀表區

    private var codexSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center, spacing: 6) {
                Text("Codex")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)

                if let codex = store.codex {
                    if !(codex.buckets.isEmpty && codex.errorMessage != nil) {
                        MetricTagBadge(text: codex.planType, prominent: true)
                    }

                    if codex.isFromOfflineCache && codex.errorMessage == nil {
                        MetricTagBadge(text: "本地快取")
                    }
                }

                Spacer(minLength: 4)

                if let codex = store.codex {
                    if codex.creditsUnlimited {
                        MetricTagBadge(text: "無限點數")
                    } else if let balance = codex.creditsBalance {
                        MetricTagBadge(text: "\(QuotaFormatting.formattedCredits(balance)) 點")
                    }

                    if codex.resetCreditsAvailable > 0 {
                        MetricTagBadge(text: "重置券 ×\(codex.resetCreditsAvailable)")
                    }
                }
            }

            if store.codexCLIHealth.isInstalling {
                let sub: String = {
                    if case .installing(let detail) = store.codexCLIHealth.phase { return detail }
                    return "正在下載並設定官方套件，完成後自動讀取額度"
                }()
                InlineBootstrapProgressBanner(
                    title: "正在自動安裝必要元件 Codex CLI (codex)…",
                    subtitle: sub
                )
            } else if let codex = store.codex {
                if let err = codex.errorMessage, codex.buckets.isEmpty {
                    cliRecoveryBanner(for: .codex, message: err, kind: codex.recoveryKind)
                } else {
                    if let err = codex.errorMessage {
                        cliRecoveryBanner(
                            for: .codex,
                            message: "離線顯示上次快照（\(err)）",
                            kind: codex.recoveryKind
                        )
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(codex.buckets) { bucket in
                            PaceQuotaMeterRow(bucket: bucket, now: store.now)
                        }
                    }
                }
            } else {
                SkeletonMeterRow(titleWidth: 74)
            }
        }
    }

    // MARK: - Antigravity 雙模型池儀表區

    private var antigravitySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("Antigravity")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)

                if let agy = store.antigravity, agy.isFromOfflineCache && agy.errorMessage == nil {
                    MetricTagBadge(text: "快取")
                }

                Spacer()

                Text("雙模型池獨立計費")
                    .font(.system(size: 10.5, weight: .regular))
                    .foregroundStyle(QuotaPalette.subtleText(isDark: isDark))
            }

            if store.agyCLIHealth.isInstalling {
                let sub: String = {
                    if case .installing(let detail) = store.agyCLIHealth.phase { return detail }
                    return "首次下載官方套件約需 20–40 秒，完成後自動讀取額度"
                }()
                InlineBootstrapProgressBanner(
                    title: "正在自動安裝必要元件 Antigravity CLI (agy)…",
                    subtitle: sub
                )
            } else if let agy = store.antigravity {
                if let err = agy.errorMessage, agy.groups.isEmpty {
                    cliRecoveryBanner(for: .agy, message: err, kind: agy.recoveryKind)
                } else {
                    if let err = agy.errorMessage {
                        cliRecoveryBanner(
                            for: .agy,
                            message: "離線顯示上次快照（\(err)）",
                            kind: agy.recoveryKind
                        )
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(Array(agy.groups.enumerated()), id: \.element.id) { index, group in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text(group.title)
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(.primary.opacity(0.9))

                                    Spacer(minLength: 6)

                                    Text(group.modelsHint)
                                        .font(.system(size: 10, weight: .regular))
                                        .foregroundStyle(QuotaPalette.subtleText(isDark: isDark))
                                        .lineLimit(1)
                                }

                                VStack(alignment: .leading, spacing: 9) {
                                    ForEach(group.buckets) { bucket in
                                        PaceQuotaMeterRow(bucket: bucket, now: store.now)
                                    }
                                }
                            }

                            if index < agy.groups.count - 1 {
                                Rectangle()
                                    .fill(QuotaPalette.hairline(isDark: isDark).opacity(0.75))
                                    .frame(height: 1)
                                    .padding(.top, 2)
                            }
                        }
                    }
                }
            } else {
                VStack(spacing: 10) {
                    SkeletonMeterRow(titleWidth: 88)
                    SkeletonMeterRow(titleWidth: 96)
                }
            }
        }
    }

    @ViewBuilder
    private func cliRecoveryBanner(
        for tool: ManagedCLITool,
        message: String,
        kind: CLIRecoveryKind?
    ) -> some View {
        let effectiveKind = kind ?? inferRecoveryKind(from: message)
        switch effectiveKind {
        case .missingBinary:
            InlineRecoveryBanner(
                message: message,
                recoveryCommand: "",
                customActionTitle: "一鍵安裝 \(tool.shortBinaryName)",
                prominentCustomAction: true
            ) {
                Task { await store.installOrRepairCLI(tool) }
            }
        case .outdatedBinary:
            InlineRecoveryBanner(
                message: message,
                recoveryCommand: "",
                customActionTitle: "一鍵更新 \(tool.shortBinaryName)",
                prominentCustomAction: true
            ) {
                Task { await store.installOrRepairCLI(tool) }
            }
        case .authRequired:
            InlineRecoveryBanner(
                message: message,
                recoveryCommand: tool.loginCommand,
                customActionTitle: "一鍵登入",
                prominentCustomAction: true,
                showCopyFallback: true
            ) {
                store.startInteractiveLogin(for: tool)
            }
        case .generalError:
            InlineRecoveryBanner(
                message: message,
                recoveryCommand: tool.loginCommand,
                customActionTitle: "立即重試",
                prominentCustomAction: false,
                showCopyFallback: true
            ) {
                Task { await store.refreshAll(force: true) }
            }
        }
    }

    private func inferRecoveryKind(from message: String) -> CLIRecoveryKind {
        let lower = message.lowercased()
        if lower.contains("尚未安裝") || lower.contains("找不到") || lower.contains("安裝") {
            return .missingBinary
        }
        if lower.contains("過舊") || lower.contains("unknown command") {
            return .outdatedBinary
        }
        if lower.contains("登入") || lower.contains("sign in") || lower.contains("login") {
            return .authRequired
        }
        return .generalError
    }

    // MARK: - Grok Bot 儀表區

    private var grokBotSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center, spacing: 6) {
                Text("Grok Bot")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)

                if let grok = store.grokBot, grok.isInstalled, !grok.buckets.isEmpty {
                    MetricTagBadge(text: grok.planName, prominent: !grok.isTrial)

                    if grok.isTeamSeat {
                        MetricTagBadge(text: "TEAM")
                    }
                }

                Spacer(minLength: 4)

                if let grok = store.grokBot {
                    if grok.prepaidBalanceCents > 0 {
                        let usd = Double(grok.prepaidBalanceCents) / 100.0
                        MetricTagBadge(text: String(format: "$%.2f 儲值", usd))
                    } else if let readAt = grok.cacheReadAt {
                        Text("快取於 \(QuotaFormatting.relativeUpdatedText(from: readAt, now: store.now))")
                            .font(.system(size: 10, weight: .regular))
                            .monospacedDigit()
                            .foregroundStyle(QuotaPalette.subtleText(isDark: isDark))
                    }
                }
            }

            if let grok = store.grokBot {
                if !grok.isInstalled {
                    InlineAppActionBanner(
                        message: "本機尚未安裝 Grok Bot.app",
                        buttonTitle: "於系統列隱藏"
                    ) {
                        store.showGrokInMenuBar = false
                    }
                } else if let err = grok.errorMessage, grok.buckets.isEmpty {
                    InlineRecoveryBanner(
                        message: err,
                        recoveryCommand: "開啟 Grok Bot",
                        customActionTitle: GrokBotService.installedAppURL() != nil ? "開啟 Grok Bot" : nil
                    ) {
                        if let url = GrokBotService.installedAppURL() {
                            NSWorkspace.shared.open(url)
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 9) {
                        ForEach(grok.buckets) { bucket in
                            PaceQuotaMeterRow(bucket: bucket, now: store.now)
                        }
                    }
                }
            } else {
                SkeletonMeterRow(titleWidth: 82)
            }
        }
    }

    // MARK: - 近 7 日 Token 圖表區

    private var tokenChartSection: some View {
        Group {
            if let codex = store.codex {
                SevenDayTokenChartSection(
                    dailyBuckets: codex.dailyBuckets,
                    todayStats: codex.todaySessionStats,
                    lifetimeTokens: codex.lifetimeTokens,
                    streakDays: codex.streakDays
                )
            } else {
                SkeletonMeterRow(titleWidth: 110)
            }
        }
    }

    // MARK: - 底部狀態與快速操作列

    private var footerBar: some View {
        HStack(spacing: 10) {
            if store.showingSettings {
                Text("QuotaStats v1.5")
                    .font(.system(size: 10.5, weight: .medium))
                    .monospacedDigit()
                    .lineLimit(1)
                    .foregroundStyle(QuotaPalette.subtleText(isDark: isDark))
            } else {
                Button {
                    store.launchAtLogin.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: store.launchAtLogin ? "checkmark.square.fill" : "square")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(
                                store.launchAtLogin
                                    ? QuotaPalette.healthyFill(isDark: isDark)
                                    : QuotaPalette.subtleText(isDark: isDark)
                            )
                        Text("登入時自動啟動")
                            .font(.system(size: 11, weight: .regular))
                            .foregroundStyle(QuotaPalette.mutedText(isDark: isDark))
                    }
                }
                .buttonStyle(.plain)
            }

            Spacer()

            Text("\(syncStatusInlineText) · 每 \(store.refreshIntervalMinutes) 分鐘更新")
                .font(.system(size: 10.5, weight: .regular))
                .monospacedDigit()
                .foregroundStyle(QuotaPalette.subtleText(isDark: isDark))

            Text("·")
                .foregroundStyle(QuotaPalette.subtleText(isDark: isDark))

            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Text("結束")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(QuotaPalette.mutedText(isDark: isDark))
            }
            .buttonStyle(.plain)
            .keyboardShortcut("q", modifiers: .command)
            .accessibilityLabel("結束 QuotaStats")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7.5)
        .background(QuotaPalette.chromeSurface(isDark: isDark))
    }

    private var sectionDivider: some View {
        Rectangle()
            .fill(QuotaPalette.hairline(isDark: isDark))
            .frame(height: 1)
    }
}

// MARK: - 設計系統統一青翠核取框樣式

private struct VernierCheckboxStyle: ToggleStyle {
    let isDark: Bool

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(alignment: .center, spacing: 6) {
                Image(systemName: configuration.isOn ? "checkmark.square.fill" : "square")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(
                        configuration.isOn
                            ? QuotaPalette.healthyFill(isDark: isDark)
                            : QuotaPalette.subtleText(isDark: isDark)
                    )
                configuration.label
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 內聯偏好設定頁（免彈窗直接調整頂部外觀與預警行為）

struct SettingsInlineView: View {
    @ObservedObject var store: QuotaStore
    @Environment(\.colorScheme) private var colorScheme

    @State private var notionSecretInput: String = ""
    @State private var notionTargetInput: String = ""
    @State private var draftAutoInterval: NotionSyncInterval = .thirtyMinutes
    @State private var draftIncludeUnassigned: Bool = true
    @State private var draftDistinguishDevice: Bool = false
    @State private var isEditingNotionBinding: Bool = false
    @FocusState private var focusedNotionField: NotionField?

    private enum NotionField: Hashable {
        case secret
        case target
    }

    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        VStack(alignment: .leading, spacing: 11.5) {
            // 1. 頂部 Menu Bar 顯示樣式與平台勾選
            VStack(alignment: .leading, spacing: 6.5) {
                Text("系統列（Menu Bar）外觀")
                    .font(.system(size: 12.5, weight: .semibold))

                HStack(spacing: 13) {
                    Toggle("Codex (CDX)", isOn: $store.showCodexInMenuBar)
                    Toggle("Antigravity (AGY)", isOn: $store.showAgyInMenuBar)
                    Toggle("Grok Bot (GRK)", isOn: $store.showGrokInMenuBar)
                }
                .toggleStyle(VernierCheckboxStyle(isDark: isDark))
                .font(.system(size: 11, weight: .medium))
                .padding(.bottom, 2)

                VStack(alignment: .leading, spacing: 5) {
                    ForEach(MenuBarWidgetStyle.allCases) { style in
                        let selected = (store.menuBarStyle == style)
                        Button {
                            store.menuBarStyle = style
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(
                                        selected
                                            ? QuotaPalette.healthyFill(isDark: isDark)
                                            : QuotaPalette.subtleText(isDark: isDark)
                                    )
                                Text(style.displayName)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.primary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    Toggle(isOn: $store.alwaysColorizeMenuBar) {
                        Text("平時亦顯示青翠狀態色")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .toggleStyle(VernierCheckboxStyle(isDark: isDark))

                    Text("關閉時保持 macOS 原生黑白單色，僅於 ≤25%／≤10% 亮起黃紅燈")
                        .font(.system(size: 10, weight: .regular))
                        .foregroundStyle(QuotaPalette.subtleText(isDark: isDark))
                        .padding(.leading, 19)
                }
                .padding(.top, 3)
            }

            Rectangle()
                .fill(QuotaPalette.hairline(isDark: isDark))
                .frame(height: 1)

            // 1b. 選單列滿載突圍：黑瀏海動態島／懸浮微膠囊 HUD 與全域快捷鍵
            VStack(alignment: .leading, spacing: 6.5) {
                HStack(alignment: .firstTextBaseline) {
                    Text("選單列滿載補位（瀏海動態島）")
                        .font(.system(size: 12.5, weight: .semibold))

                    Spacer()

                    if store.isHUDUndocked {
                        Button {
                            store.onResetHUDPositionRequested?()
                        } label: {
                            Text("貼回瀏海正下方")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(QuotaPalette.accentBadgeText(isDark: isDark))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .fill(QuotaPalette.healthyFill(isDark: isDark).opacity(isDark ? 0.20 : 0.14))
                                )
                        }
                        .buttonStyle(.plain)
                    } else if store.isMenuBarCurrentlyOccluded && store.floatingHUDMode == .autoWhenOccluded {
                        MetricTagBadge(text: "已自動浮出補位", prominent: true)
                    }
                }

                VStack(alignment: .leading, spacing: 5) {
                    ForEach(FloatingHUDMode.allCases) { mode in
                        let selected = (store.floatingHUDMode == mode)
                        Button {
                            store.floatingHUDMode = mode
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(
                                        selected
                                            ? QuotaPalette.healthyFill(isDark: isDark)
                                            : QuotaPalette.subtleText(isDark: isDark)
                                    )
                                Text(mode.displayName)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.primary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }

                Toggle(isOn: $store.globalHotKeyEnabled) {
                    Text("啟用 ⌥⌘Q 全域快捷鍵隨時開關面板")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .toggleStyle(VernierCheckboxStyle(isDark: isDark))
                .padding(.top, 2)

                Text("按住動態島可自由拖曳至雙螢幕任意處；按住 ⌥ Option 可穿透點擊底層視窗。")
                    .font(.system(size: 10, weight: .regular))
                    .foregroundStyle(QuotaPalette.subtleText(isDark: isDark))
            }

            Rectangle()
                .fill(QuotaPalette.hairline(isDark: isDark))
                .frame(height: 1)

            // 2. 頂部短板濃縮取值範圍
            VStack(alignment: .leading, spacing: 7) {
                Text("頂部濃縮百分比取值規則")
                    .font(.system(size: 12.5, weight: .semibold))

                VStack(alignment: .leading, spacing: 4) {
                    Text("Codex 顯示指標")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(QuotaPalette.mutedText(isDark: isDark))
                    Picker("Codex 指標", selection: $store.codexScope) {
                        ForEach(CodexBottleneckScope.allCases) { scope in
                            Text(scope.displayName).tag(scope)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Antigravity 顯示指標")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(QuotaPalette.mutedText(isDark: isDark))
                    Picker("Antigravity 指標", selection: $store.agyScope) {
                        ForEach(AgyBottleneckScope.allCases) { scope in
                            Text(scope.displayName).tag(scope)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                }

                Text("Grok Bot 固定採用「每週共享限額」剩餘百分比。")
                    .font(.system(size: 10, weight: .regular))
                    .foregroundStyle(QuotaPalette.subtleText(isDark: isDark))
            }

            Rectangle()
                .fill(QuotaPalette.hairline(isDark: isDark))
                .frame(height: 1)

            // 3. 同步頻率與系統通知
            VStack(alignment: .leading, spacing: 8) {
                Text("同步頻率與預警通知")
                    .font(.system(size: 12.5, weight: .semibold))

                VStack(alignment: .leading, spacing: 5) {
                    Text("背景自動更新間隔")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(QuotaPalette.mutedText(isDark: isDark))

                    HStack(spacing: 3) {
                        ForEach([1, 3, 5, 15], id: \.self) { mins in
                            let active = (store.refreshIntervalMinutes == mins)
                            Button {
                                store.refreshIntervalMinutes = mins
                            } label: {
                                Text("\(mins) 分鐘")
                                    .font(.system(size: 11, weight: active ? .semibold : .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(
                                        active
                                            ? QuotaPalette.accentBadgeText(isDark: isDark)
                                            : QuotaPalette.mutedText(isDark: isDark)
                                    )
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 4)
                                    .background(
                                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                            .fill(
                                                active
                                                    ? QuotaPalette.healthyFill(isDark: isDark).opacity(isDark ? 0.22 : 0.16)
                                                    : Color.clear
                                            )
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(active ? .isSelected : [])
                        }
                    }
                    .padding(2.5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(QuotaPalette.badgeBackground(isDark: isDark))
                    )
                }

                Toggle(isOn: $store.notificationsEnabled) {
                    Text("啟用低額度（≤10%）告警與滿血回血系統通知")
                        .font(.system(size: 11.5))
                }
                .toggleStyle(VernierCheckboxStyle(isDark: isDark))

                HStack {
                    Toggle(isOn: $store.launchAtLogin) {
                        Text("登入時自動啟動")
                            .font(.system(size: 11.5))
                    }
                    .toggleStyle(VernierCheckboxStyle(isDark: isDark))

                    Spacer()

                    Button {
                        LaunchAtLoginManager.openSystemSettings()
                    } label: {
                        Text("於系統設定檢視…")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(QuotaPalette.mutedText(isDark: isDark))
                    }
                    .buttonStyle(.plain)
                }
            }

            Rectangle()
                .fill(QuotaPalette.hairline(isDark: isDark))
                .frame(height: 1)

            // 3b. 必要 CLI 程式自動安裝與健康檢查
            cliDependenciesSettingsSection

            Rectangle()
                .fill(QuotaPalette.hairline(isDark: isDark))
                .frame(height: 1)

            // 4. Notion 專案排行同步整合
            notionSettingsSection

            HStack {
                Spacer()
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        store.focusNotionInSettings = false
                        store.showingSettings = false
                    }
                } label: {
                    Text("完成並返回儀表板")
                        .font(.system(size: 11.5, weight: .medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(QuotaPalette.healthyFill(isDark: isDark).opacity(isDark ? 0.22 : 0.15))
                        )
                        .foregroundStyle(QuotaPalette.accentBadgeText(isDark: isDark))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
            }
            .padding(.top, 1)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 12)
        .onAppear {
            Task { await store.refreshCLIHealthStatuses() }
            if let cfg = store.notionConfig {
                draftAutoInterval = cfg.autoSyncInterval
                draftIncludeUnassigned = cfg.includeUnassigned
                draftDistinguishDevice = cfg.distinguishDevice
            }
            if store.focusNotionInSettings {
                if store.notionConfig == nil {
                    focusedNotionField = .secret
                }
                store.focusNotionInSettings = false
            }
        }
    }

    // MARK: - 必要 CLI 元件自動補齊與健康檢查分區

    private var cliDependenciesSettingsSection: some View {
        VStack(alignment: .leading, spacing: 6.5) {
            HStack(alignment: .firstTextBaseline) {
                Text("必要 CLI 元件自動補齊")
                    .font(.system(size: 12.5, weight: .semibold))

                Spacer()

                Button {
                    Task { await store.refreshCLIHealthStatuses() }
                } label: {
                    Text("重新檢測")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(QuotaPalette.mutedText(isDark: isDark))
                }
                .buttonStyle(.plain)
            }

            Toggle(isOn: $store.autoInstallMissingCLIs) {
                Text("缺少 agy / codex 時自動下載安裝官方套件")
                    .font(.system(size: 11.5, weight: .medium))
            }
            .toggleStyle(VernierCheckboxStyle(isDark: isDark))

            VStack(alignment: .leading, spacing: 4.5) {
                cliHealthRow(tool: .agy, status: store.agyCLIHealth)
                cliHealthRow(tool: .codex, status: store.codexCLIHealth)
            }
            .padding(.top, 1)
        }
    }

    @ViewBuilder
    private func cliHealthRow(tool: ManagedCLITool, status: CLIToolHealthStatus) -> some View {
        HStack(alignment: .center, spacing: 6) {
            Text(tool.displayName)
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(QuotaPalette.mutedText(isDark: isDark))

            Spacer(minLength: 6)

            switch status.phase {
            case .checking:
                Text("檢測中…")
                    .font(.system(size: 10.5, weight: .regular))
                    .foregroundStyle(QuotaPalette.subtleText(isDark: isDark))

            case .installed(let version, let path):
                HStack(spacing: 4) {
                    Circle()
                        .fill(QuotaPalette.healthyFill(isDark: isDark))
                        .frame(width: 5.5, height: 5.5)
                    Text("已就緒 \(version)")
                        .font(.system(size: 10.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(QuotaPalette.accentBadgeText(isDark: isDark))
                }
                .help("執行檔位置：\(path)")

            case .outdated(let version, _):
                HStack(spacing: 6) {
                    Text("過舊 (\(version))")
                        .font(.system(size: 10, weight: .regular))
                        .monospacedDigit()
                        .foregroundStyle(QuotaPalette.warningFill(isDark: isDark))
                    miniInstallButton(title: "一鍵更新", tool: tool)
                }

            case .missing:
                HStack(spacing: 6) {
                    Text("尚未安裝")
                        .font(.system(size: 10, weight: .regular))
                        .foregroundStyle(QuotaPalette.warningFill(isDark: isDark))
                    miniInstallButton(title: "一鍵安裝", tool: tool)
                }

            case .installing:
                Text("正在下載安裝…")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(QuotaPalette.accentBadgeText(isDark: isDark))

            case .failed:
                HStack(spacing: 6) {
                    Text("安裝失敗")
                        .font(.system(size: 10, weight: .regular))
                        .foregroundStyle(QuotaPalette.warningFill(isDark: isDark))
                    miniInstallButton(title: "重試安裝", tool: tool)
                }
            }
        }
    }

    private func miniInstallButton(title: String, tool: ManagedCLITool) -> some View {
        Button {
            Task { await store.installOrRepairCLI(tool) }
        } label: {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(QuotaPalette.accentBadgeText(isDark: isDark))
                .padding(.horizontal, 6.5)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(QuotaPalette.healthyFill(isDark: isDark).opacity(isDark ? 0.22 : 0.14))
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Notion 專案排行同步設定分區

    @ViewBuilder
    private var notionSettingsSection: some View {
        VStack(alignment: .leading, spacing: 7.5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("Notion 專案排行同步")
                    .font(.system(size: 12.5, weight: .semibold))

                Spacer()

                if let cfg = store.notionConfig, !isEditingNotionBinding {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(QuotaPalette.healthyFill(isDark: isDark))
                            .frame(width: 6, height: 6)
                        Text("已連結")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(QuotaPalette.accentBadgeText(isDark: isDark))
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(QuotaPalette.healthyFill(isDark: isDark).opacity(isDark ? 0.16 : 0.12))
                    )
                    .help("已綁定資料庫：\(cfg.databaseTitle)")
                } else {
                    Button {
                        if let url = URL(string: "https://www.notion.so/profile/integrations") {
                            NSWorkspace.shared.open(url)
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Text("取得金鑰")
                                .font(.system(size: 10, weight: .medium))
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 8.5, weight: .semibold))
                        }
                        .foregroundStyle(QuotaPalette.mutedText(isDark: isDark))
                    }
                    .buttonStyle(.plain)
                    .help("開啟 Notion Integrations 頁面建立 Internal Integration Secret")
                }
            }

            if let cfg = store.notionConfig, !isEditingNotionBinding {
                connectedNotionControls(config: cfg)
            } else {
                unconnectedNotionBindingForm
            }
        }
    }

    @ViewBuilder
    private func connectedNotionControls(config: NotionSyncConfig) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: "tablecells")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(QuotaPalette.healthyFill(isDark: isDark))

                Text(config.databaseTitle)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer(minLength: 4)

                Button {
                    store.openNotionDatabaseInBrowser()
                } label: {
                    Text("開啟")
                        .font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2.5)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(QuotaPalette.badgeBackground(isDark: isDark))
                        )
                        .foregroundStyle(QuotaPalette.mutedText(isDark: isDark))
                }
                .buttonStyle(.plain)

                Button {
                    isEditingNotionBinding = true
                    notionTargetInput = config.databaseURL ?? config.databaseId
                } label: {
                    Text("更換")
                        .font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2.5)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(QuotaPalette.badgeBackground(isDark: isDark))
                        )
                        .foregroundStyle(QuotaPalette.mutedText(isDark: isDark))
                }
                .buttonStyle(.plain)

                Button {
                    store.disconnectNotion()
                    notionSecretInput = ""
                    notionTargetInput = ""
                    isEditingNotionBinding = false
                } label: {
                    Text("解綁")
                        .font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2.5)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(QuotaPalette.badgeBackground(isDark: isDark))
                        )
                        .foregroundStyle(QuotaPalette.subtleText(isDark: isDark))
                }
                .buttonStyle(.plain)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("背景差異同步頻率（跨日與喚醒亦自動補齊）")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(QuotaPalette.mutedText(isDark: isDark))

                HStack(spacing: 3) {
                    ForEach(NotionSyncInterval.allCases) { interval in
                        let active = (config.autoSyncInterval == interval)
                        Button {
                            store.updateNotionAutoSyncInterval(interval)
                        } label: {
                            Text(interval.displayName)
                                .font(.system(size: 10.5, weight: active ? .semibold : .medium))
                                .monospacedDigit()
                                .foregroundStyle(
                                    active
                                        ? QuotaPalette.accentBadgeText(isDark: isDark)
                                        : QuotaPalette.mutedText(isDark: isDark)
                                )
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 3.5)
                                .background(
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .fill(
                                            active
                                                ? QuotaPalette.healthyFill(isDark: isDark).opacity(isDark ? 0.22 : 0.16)
                                                : Color.clear
                                        )
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(active ? .isSelected : [])
                    }
                }
                .padding(2)
                .background(
                    RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                        .fill(QuotaPalette.badgeBackground(isDark: isDark))
                )
            }

            Toggle(
                isOn: Binding(
                    get: { config.includeUnassigned },
                    set: { store.updateNotionIncludeUnassigned($0) }
                )
            ) {
                Text("包含未綁定專案目錄之「全域對話」")
                    .font(.system(size: 11))
            }
            .toggleStyle(VernierCheckboxStyle(isDark: isDark))

            Toggle(
                isOn: Binding(
                    get: { config.distinguishDevice },
                    set: { store.updateNotionDistinguishDevice($0) }
                )
            ) {
                Text("多台 Mac 共用區分（附加裝置標籤：\(config.deviceLabel)）")
                    .font(.system(size: 11))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .toggleStyle(VernierCheckboxStyle(isDark: isDark))

            notionInlineFeedbackRow(showManualActions: true)
        }
    }

    @ViewBuilder
    private var unconnectedNotionBindingForm: some View {
        VStack(alignment: .leading, spacing: 6.5) {
            Text("在 Notion 目標頁面右上角「⋯ → Connections」授權你的 Integration 後，貼上金鑰與頁面連結即可一鍵建立每日排行表並回填近 30 日紀錄。")
                .font(.system(size: 10, weight: .regular))
                .foregroundStyle(QuotaPalette.subtleText(isDark: isDark))
                .fixedSize(horizontal: false, vertical: true)

            // 1. Integration Secret 密碼欄位
            HStack(spacing: 5) {
                SecureField("Notion Integration Secret (ntn_...)", text: $notionSecretInput)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
                    .focused($focusedNotionField, equals: .secret)

                Button {
                    if let pasted = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !pasted.isEmpty {
                        notionSecretInput = pasted
                    }
                } label: {
                    Text("貼上")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(QuotaPalette.mutedText(isDark: isDark))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                .fill(QuotaPalette.badgeBackground(isDark: isDark))
                        )
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(QuotaPalette.trackBackground(isDark: isDark))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(
                        focusedNotionField == .secret
                            ? QuotaPalette.healthyFill(isDark: isDark).opacity(0.65)
                            : QuotaPalette.hairline(isDark: isDark),
                        lineWidth: 1
                    )
            )

            // 2. Notion 父頁面或既有資料庫連結欄位
            HStack(spacing: 5) {
                TextField("Notion 父頁面或既有資料庫連結 (https://notion.so/...)", text: $notionTargetInput)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
                    .focused($focusedNotionField, equals: .target)

                Button {
                    if let pasted = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !pasted.isEmpty {
                        notionTargetInput = pasted
                    }
                } label: {
                    Text("貼上")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(QuotaPalette.mutedText(isDark: isDark))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                .fill(QuotaPalette.badgeBackground(isDark: isDark))
                        )
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(QuotaPalette.trackBackground(isDark: isDark))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(
                        focusedNotionField == .target
                            ? QuotaPalette.healthyFill(isDark: isDark).opacity(0.65)
                            : QuotaPalette.hairline(isDark: isDark),
                        lineWidth: 1
                    )
            )

            HStack(spacing: 6) {
                let canSubmit = !store.notionStatus.isBusy
                    && !notionTargetInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    && (!notionSecretInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isEditingNotionBinding)

                Button {
                    let effectiveSecret: String = {
                        let typed = notionSecretInput.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !typed.isEmpty { return typed }
                        return NotionCredentialStore.load()?.secret ?? ""
                    }()
                    Task {
                        let ok = await store.connectAndProvisionNotion(
                            secret: effectiveSecret,
                            targetInput: notionTargetInput,
                            autoSyncInterval: draftAutoInterval,
                            includeUnassigned: draftIncludeUnassigned,
                            distinguishDevice: draftDistinguishDevice
                        )
                        if ok {
                            notionSecretInput = ""
                            isEditingNotionBinding = false
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: store.notionStatus.isBusy ? "arrow.triangle.2.circlepath" : "link.badge.plus")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(store.notionStatus.isBusy ? "正在連接並同步…" : "連接並建立每日排行表（自動回填 30 日）")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4.5)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(
                                canSubmit
                                    ? QuotaPalette.healthyFill(isDark: isDark).opacity(isDark ? 0.22 : 0.16)
                                    : QuotaPalette.badgeBackground(isDark: isDark)
                            )
                    )
                    .foregroundStyle(
                        canSubmit
                            ? QuotaPalette.accentBadgeText(isDark: isDark)
                            : QuotaPalette.mutedText(isDark: isDark).opacity(0.82)
                    )
                }
                .buttonStyle(.plain)
                .disabled(!canSubmit)

                if isEditingNotionBinding {
                    Button {
                        isEditingNotionBinding = false
                    } label: {
                        Text("取消")
                            .font(.system(size: 11, weight: .regular))
                            .foregroundStyle(QuotaPalette.mutedText(isDark: isDark))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                }

                Spacer()
            }

            notionInlineFeedbackRow(showManualActions: false)
        }
    }

    @ViewBuilder
    private func notionInlineFeedbackRow(showManualActions: Bool) -> some View {
        switch store.notionStatus.phase {
        case .error(let msg):
            HStack(alignment: .top, spacing: 5) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(QuotaPalette.warningFill(isDark: isDark))
                    .padding(.top, 1)
                Text(msg)
                    .font(.system(size: 10, weight: .regular))
                    .foregroundStyle(QuotaPalette.statusTextColor(for: .warning, isOverPace: true, isDark: isDark))
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .connecting:
            Text("正在驗證 Notion 權限並檢查資料庫欄位…")
                .font(.system(size: 10, weight: .regular))
                .foregroundStyle(QuotaPalette.mutedText(isDark: isDark))
        case .syncing(let done, let total):
            Text(total > 0 ? "正在寫入 Notion 明細（\(done) / \(total) 筆）…" : "正在比對近 30 日專案差異明細…")
                .font(.system(size: 10, weight: .regular))
                .monospacedDigit()
                .foregroundStyle(QuotaPalette.accentBadgeText(isDark: isDark))
        case .idle, .unconfigured:
            if showManualActions {
                HStack(spacing: 6) {
                    Button {
                        Task { await store.syncNotionNow(forceFullReconcile: false) }
                    } label: {
                        HStack(spacing: 3.5) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 9.5, weight: .semibold))
                            Text("立即差異同步")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(
                            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                .fill(QuotaPalette.healthyFill(isDark: isDark).opacity(isDark ? 0.20 : 0.14))
                        )
                        .foregroundStyle(QuotaPalette.accentBadgeText(isDark: isDark))
                    }
                    .buttonStyle(.plain)

                    Button {
                        Task { await store.syncNotionNow(forceFullReconcile: true) }
                    } label: {
                        Text("重新對齊近 30 日明細")
                            .font(.system(size: 10.5, weight: .regular))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(
                                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                    .fill(QuotaPalette.badgeBackground(isDark: isDark))
                            )
                            .foregroundStyle(QuotaPalette.mutedText(isDark: isDark))
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 4)

                    if let synced = store.notionStatus.lastSyncedAt {
                        Text("\(QuotaFormatting.relativeUpdatedText(from: synced, now: store.now))")
                            .font(.system(size: 10, weight: .regular))
                            .monospacedDigit()
                            .foregroundStyle(QuotaPalette.subtleText(isDark: isDark))
                    }
                }
            }
        }
    }
}
