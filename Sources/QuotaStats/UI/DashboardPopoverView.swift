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

            if let codex = store.codex {
                if let err = codex.errorMessage, codex.buckets.isEmpty {
                    InlineRecoveryBanner(message: err, recoveryCommand: "codex login")
                } else {
                    if let err = codex.errorMessage {
                        InlineRecoveryBanner(message: "離線顯示上次快照（\(err)）", recoveryCommand: "codex login")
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

            if let agy = store.antigravity {
                if let err = agy.errorMessage, agy.groups.isEmpty {
                    InlineRecoveryBanner(message: err, recoveryCommand: "agy login")
                } else {
                    if let err = agy.errorMessage {
                        InlineRecoveryBanner(message: "離線顯示上次快照（\(err)）", recoveryCommand: "agy login")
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
                Text("QuotaStats v1.2")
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

    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            // 1. 頂部 Menu Bar 顯示樣式與平台勾選
            VStack(alignment: .leading, spacing: 7) {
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

                Toggle(isOn: $store.launchAtLogin) {
                    Text("登入時自動啟動")
                        .font(.system(size: 11.5))
                }
                .toggleStyle(VernierCheckboxStyle(isDark: isDark))
            }

            HStack {
                Spacer()
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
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
            .padding(.top, 2)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 13)
    }
}
