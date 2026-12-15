import AppKit
import SwiftUI

// MARK: - 頂部主視圖緊湊膠囊切換器

struct HeaderTabSwitcher: View {
    @Binding var selectedTab: DashboardTab
    @Binding var showingSettings: Bool
    @Environment(\.colorScheme) private var colorScheme

    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(DashboardTab.allCases) { tab in
                let isSelected = !showingSettings && (selectedTab == tab)
                TabItemButton(
                    title: tab.title,
                    isSelected: isSelected,
                    isDark: isDark,
                    shortcutKey: tab == .overview ? "1" : "2"
                ) {
                    withAnimation(.easeOut(duration: 0.15)) {
                        showingSettings = false
                        selectedTab = tab
                    }
                }
            }
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(QuotaPalette.trackBackground(isDark: isDark).opacity(0.85))
        )
    }

    private struct TabItemButton: View {
        let title: String
        let isSelected: Bool
        let isDark: Bool
        let shortcutKey: String
        let action: () -> Void

        @State private var isHovered = false

        var body: some View {
            Button(action: action) {
                Text(title)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(
                        isSelected
                            ? Color.primary
                            : (isHovered ? Color.primary.opacity(0.88) : QuotaPalette.mutedText(isDark: isDark))
                    )
                    .padding(.horizontal, 8.5)
                    .padding(.vertical, 3.5)
                    .background(
                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                            .fill(
                                isSelected
                                    ? (isDark ? Color.white.opacity(0.16) : Color.white.opacity(0.95))
                                    : (isHovered ? Color.primary.opacity(0.05) : Color.clear)
                            )
                    )
            }
            .buttonStyle(.plain)
            .keyboardShortcut(KeyEquivalent(Character(shortcutKey)), modifiers: .command)
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.14)) {
                    isHovered = hovering
                }
            }
            .help("切換至\(title) (⌘\(shortcutKey))")
            .accessibilityLabel("切換至\(title)")
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
    }
}

// MARK: - 捲動偏移量追蹤 PreferenceKey

private struct ProjectScrollMetrics: Equatable {
    var offsetY: CGFloat = 0
    var contentHeight: CGFloat = 1
}

private struct ProjectScrollMetricsKey: PreferenceKey {
    static var defaultValue = ProjectScrollMetrics()
    static func reduce(value: inout ProjectScrollMetrics, nextValue: () -> ProjectScrollMetrics) {
        value = nextValue()
    }
}

// MARK: - 專案 Token 消耗排行榜視圖

struct ProjectLeaderboardView: View {
    @ObservedObject var store: QuotaStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var scrollMetrics = ProjectScrollMetrics()

    private var isDark: Bool { colorScheme == .dark }

    private var records: [ProjectTokenRecord] {
        store.projectUsage?.records(
            for: store.projectTimeRange,
            provider: store.projectProviderFilter
        ) ?? []
    }

    private var grandTotalTokens: Int64 {
        records.reduce(0) { $0 + $1.tokens(for: store.projectProviderFilter) }
    }

    private var totalCodexTokens: Int64 {
        records.reduce(0) { $0 + $1.codexTokens }
    }

    private var totalAgyTokens: Int64 {
        records.reduce(0) { $0 + $1.agyTokens }
    }

    private var shouldShowNotionStrip: Bool {
        if store.notionConfig != nil { return true }
        if store.notionStatus.isBusy { return true }
        if case .error = store.notionStatus.phase { return true }
        return !store.hideUnconfiguredNotionBanner
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            filterAndSummaryHeader
                .padding(.horizontal, 15)
                .padding(.top, 11)
                .padding(.bottom, 11)

            Rectangle()
                .fill(QuotaPalette.hairline(isDark: isDark))
                .frame(height: 1)

            if shouldShowNotionStrip {
                NotionLeaderboardStatusStrip(store: store)
                    .frame(height: 28)

                Rectangle()
                    .fill(QuotaPalette.hairline(isDark: isDark))
                    .frame(height: 1)
            }

            if store.projectUsage == nil {
                VStack(spacing: 11) {
                    SkeletonMeterRow(titleWidth: 110)
                    SkeletonMeterRow(titleWidth: 90)
                    SkeletonMeterRow(titleWidth: 130)
                }
                .padding(15)
            } else if records.isEmpty {
                emptyProjectState
            } else {
                projectListContent
            }
        }
    }

    // MARK: - 篩選器與雙平台總量構成列

    private var filterAndSummaryHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                CompactPillGroup(
                    items: ProjectTimeRange.allCases,
                    selection: $store.projectTimeRange,
                    labelProvider: \.displayName
                )

                Spacer(minLength: 6)

                CompactPillGroup(
                    items: ProjectProviderFilter.allCases,
                    selection: $store.projectProviderFilter,
                    labelProvider: \.displayName
                )
            }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(QuotaFormatting.compactTokens(grandTotalTokens))
                    .font(.system(size: 16, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)

                Text("Tokens · \(records.count) 個專案")
                    .font(.system(size: 11, weight: .regular))
                    .monospacedDigit()
                    .foregroundStyle(QuotaPalette.mutedText(isDark: isDark))

                Spacer(minLength: 6)

                if store.projectProviderFilter == .all && grandTotalTokens > 0 {
                    let cdxPct = Int((Double(totalCodexTokens) / Double(grandTotalTokens) * 100.0).rounded())
                    let agyPct = max(100 - cdxPct, 0)

                    HStack(spacing: 8) {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(QuotaPalette.healthyFill(isDark: isDark))
                                .frame(width: 6, height: 6)
                            Text("CDX \(cdxPct)%")
                                .font(.system(size: 10.5, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(QuotaPalette.mutedText(isDark: isDark))
                        }

                        HStack(spacing: 4) {
                            Circle()
                                .fill(QuotaPalette.agySegmentFill(isDark: isDark))
                                .frame(width: 6, height: 6)
                            Text("AGY \(agyPct)%")
                                .font(.system(size: 10.5, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(QuotaPalette.mutedText(isDark: isDark))
                        }
                    }
                }
            }
        }
    }

    // MARK: - 專案清單主體（錨定穩定視口高度、避免列腰斬並提供明確捲動軌道與底部漸層遮罩）

    private var grokSectionActiveInOverview: Bool {
        if store.showGrokInMenuBar { return true }
        if let grok = store.grokBot, grok.isInstalled { return true }
        return false
    }

    @ViewBuilder
    private var projectListContent: some View {
        let stripDeduction: CGFloat = shouldShowNotionStrip ? 29.0 : 0.0
        let visibleCap: Int = {
            if grokSectionActiveInOverview {
                return shouldShowNotionStrip ? 8 : 9
            } else {
                return shouldShowNotionStrip ? 7 : 8
            }
        }()
        let isScrollable = records.count > visibleCap
        let rowVerticalPad: CGFloat = {
            guard isScrollable else { return 9.5 }
            if grokSectionActiveInOverview {
                return shouldShowNotionStrip ? 12.8 : 11.1
            } else {
                return shouldShowNotionStrip ? 12.0 : 9.5
            }
        }()

        let rowsStack = VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(records.enumerated()), id: \.element.id) { idx, record in
                ProjectUsageRow(
                    record: record,
                    filter: store.projectProviderFilter,
                    grandTotal: max(grandTotalTokens, 1)
                )
                .padding(.leading, 15)
                .padding(.trailing, isScrollable ? 18 : 15)
                .padding(.vertical, rowVerticalPad)

                if idx < records.count - 1 {
                    Rectangle()
                        .fill(QuotaPalette.hairline(isDark: isDark).opacity(0.75))
                        .frame(height: 1)
                        .padding(.leading, 15)
                        .padding(.trailing, isScrollable ? 12 : 0)
                }
            }
        }

        if isScrollable {
            // 動態對齊首頁「額度總覽」總高度（含 Grok Bot 時面板總高 759pt/1518px，不含時 674pt/1348px），扣除單行 Notion 狀態列 29pt 後維持等高零腰斬
            let baseViewport: CGFloat = grokSectionActiveInOverview ? 609 : 524
            let viewportHeight: CGFloat = baseViewport - stripDeduction

            ZStack(alignment: .bottom) {
                ScrollView(.vertical, showsIndicators: false) {
                    rowsStack
                        .padding(.bottom, 10)
                        .background(
                            GeometryReader { contentGeo in
                                Color.clear.preference(
                                    key: ProjectScrollMetricsKey.self,
                                    value: ProjectScrollMetrics(
                                        offsetY: -contentGeo.frame(in: .named("projectScrollSpace")).minY,
                                        contentHeight: max(contentGeo.size.height, viewportHeight)
                                    )
                                )
                            }
                        )
                }
                .coordinateSpace(name: "projectScrollSpace")
                .frame(height: viewportHeight)
                .onPreferenceChange(ProjectScrollMetricsKey.self) { metrics in
                    scrollMetrics = metrics
                }

                // 右側真實動態綁定偏移量之 3pt 捲動軌（關閉系統重複捲軸避免雙重疊影）
                GeometryReader { geo in
                    let trackH = max(geo.size.height - 16, 40)
                    let contentH = max(scrollMetrics.contentHeight, viewportHeight)
                    let visibleRatio = min(max(viewportHeight / contentH, 0.14), 1.0)
                    let thumbH = max(trackH * visibleRatio, 24)
                    let maxScroll = max(contentH - viewportHeight, 1)
                    let progress = min(max(scrollMetrics.offsetY / maxScroll, 0.0), 1.0)
                    let thumbY = (trackH - thumbH) * progress

                    ZStack(alignment: .top) {
                        Capsule()
                            .fill(QuotaPalette.trackBackground(isDark: isDark).opacity(0.65))
                            .frame(width: 3, height: trackH)
                        Capsule()
                            .fill(QuotaPalette.subtleText(isDark: isDark).opacity(0.60))
                            .frame(width: 3, height: thumbH)
                            .offset(y: thumbY)
                    }
                    .padding(.top, 8)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.trailing, 4.5)
                }
                .frame(height: viewportHeight)
                .allowsHitTesting(false)

                // 底部輕薄邊界漸層提示下方仍有更多專案可捲動
                LinearGradient(
                    colors: [
                        QuotaPalette.canvasFallback(isDark: isDark).opacity(0.0),
                        QuotaPalette.canvasFallback(isDark: isDark).opacity(0.88)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 12)
                .allowsHitTesting(false)
            }
        } else {
            rowsStack
        }
    }

    // MARK: - 空狀態教學引導

    private var emptyProjectState: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: "folder.badge.gearshape")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(QuotaPalette.mutedText(isDark: isDark))
                Text("此時間範圍尚無專案 Token 紀錄")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.primary)
            }

            Text("在專案目錄下執行 Codex，或於 Antigravity 開啟專案資料夾進行對話後，系統會自動依 Git／專案根目錄歸戶統計。")
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(QuotaPalette.mutedText(isDark: isDark))
                .fixedSize(horizontal: false, vertical: true)

            if store.projectTimeRange == .today {
                Button {
                    withAnimation(.easeOut(duration: 0.15)) {
                        store.projectTimeRange = .sevenDays
                    }
                } label: {
                    Text("切換檢視近 7 日紀錄")
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4.5)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(QuotaPalette.healthyFill(isDark: isDark).opacity(isDark ? 0.22 : 0.15))
                        )
                        .foregroundStyle(QuotaPalette.accentBadgeText(isDark: isDark))
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 18)
    }
}

// MARK: - 單一專案雙段構成量表列

private struct ProjectUsageRow: View {
    let record: ProjectTokenRecord
    let filter: ProjectProviderFilter
    let grandTotal: Int64

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false
    @FocusState private var finderButtonFocused: Bool

    private var isDark: Bool { colorScheme == .dark }

    private var displayedTokens: Int64 {
        record.tokens(for: filter)
    }

    private var shareFraction: Double {
        min(max(Double(displayedTokens) / Double(max(grandTotal, 1)), 0.0), 1.0)
    }

    private var sharePercent: Int {
        let pct = shareFraction * 100.0
        if pct > 0 && pct < 1.0 { return 1 }
        return Int(pct.rounded())
    }

    private var canRevealInFinder: Bool {
        guard let fullPath = record.fullPath, !record.isUnassigned else { return false }
        return FileManager.default.fileExists(atPath: fullPath)
    }

    private var folderIconColor: Color {
        if record.isUnassigned {
            return QuotaPalette.subtleText(isDark: isDark)
        }
        if filter == .antigravity || (record.codexTokens == 0 && record.agyTokens > 0) {
            return QuotaPalette.agySegmentFill(isDark: isDark)
        }
        return QuotaPalette.healthyFill(isDark: isDark)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5.5) {
            // 1. 首行：資料夾圖示 ＋ 專案名稱 ＋ 常駐可聚焦 Finder 快捷鈕 ＋ Token 總量與總池佔比
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: record.isUnassigned ? "sparkles.rectangle.stack" : "folder.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(folderIconColor)
                    .accessibilityHidden(true)

                Text(record.projectName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if canRevealInFinder {
                    Button {
                        if let fullPath = record.fullPath {
                            NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: fullPath)
                        }
                    } label: {
                        Image(systemName: "arrow.up.forward.square")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(QuotaPalette.mutedText(isDark: isDark))
                    }
                    .buttonStyle(.plain)
                    .focused($finderButtonFocused)
                    .opacity((isHovered || finderButtonFocused) ? 1.0 : 0.0)
                    .help("在 Finder 中開啟 \(record.projectName)")
                    .accessibilityLabel("在 Finder 中開啟 \(record.projectName)")
                }

                Spacer(minLength: 6)

                Text(QuotaFormatting.compactTokens(displayedTokens))
                    .font(.system(size: 12.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)

                Text("\(sharePercent)%")
                    .font(.system(size: 10.5, weight: .regular))
                    .monospacedDigit()
                    .foregroundStyle(QuotaPalette.subtleText(isDark: isDark))
                    .frame(width: 30, alignment: .trailing)
            }

            // 2. 中行：6pt 真實總池佔比雙段構成軌（色棒長度 = 佔全體總池比例 shareFraction，雙段間保留 1.5pt 卡尺微縫與 3.5pt 最小可見寬度）
            GeometryReader { geo in
                let totalW = max(geo.size.width, 1)
                let barW = displayedTokens > 0 ? max(totalW * CGFloat(shareFraction), 6.0) : 0

                let hasBoth = (filter == .all && record.codexTokens > 0 && record.agyTokens > 0)
                let cdxRawRatio: CGFloat = {
                    switch filter {
                    case .codex: return 1.0
                    case .antigravity: return 0.0
                    case .all:
                        guard displayedTokens > 0 else { return 0 }
                        return CGFloat(Double(record.codexTokens) / Double(displayedTokens))
                    }
                }()

                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(QuotaPalette.trackBackground(isDark: isDark))
                        .frame(width: totalW, height: 6)

                    if barW > 0 {
                        if hasBoth {
                            let gap: CGFloat = 1.5
                            let effectiveBarW = max(barW, 8.5)
                            let usableW = max(effectiveBarW - gap, 7.0)
                            let minSeg: CGFloat = 3.5
                            let rawCdxW = usableW * cdxRawRatio
                            let cdxW = min(max(rawCdxW, minSeg), usableW - minSeg)
                            let agyW = max(usableW - cdxW, minSeg)

                            HStack(spacing: gap) {
                                Rectangle()
                                    .fill(QuotaPalette.healthyFill(isDark: isDark))
                                    .frame(width: cdxW, height: 6)
                                Rectangle()
                                    .fill(QuotaPalette.agySegmentFill(isDark: isDark))
                                    .frame(width: agyW, height: 6)
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                        } else {
                            let singleColor = (cdxRawRatio > 0)
                                ? QuotaPalette.healthyFill(isDark: isDark)
                                : QuotaPalette.agySegmentFill(isDark: isDark)
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(singleColor)
                                .frame(width: min(barW, totalW), height: 6)
                        }
                    }
                }
            }
            .frame(height: 6)
            .accessibilityHidden(true)

            // 3. 底行：雙平台組成或路徑提示 ＋ 快取命中率與輸出量
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(leftDetailCaption)
                    .font(.system(size: 10, weight: .regular))
                    .monospacedDigit()
                    .foregroundStyle(QuotaPalette.mutedText(isDark: isDark))
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer(minLength: 6)

                Text(rightDetailCaption)
                    .font(.system(size: 10, weight: .regular))
                    .monospacedDigit()
                    .foregroundStyle(QuotaPalette.subtleText(isDark: isDark))
                    .lineLimit(1)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
        .contextMenu {
            if let fullPath = record.fullPath, !record.isUnassigned {
                if canRevealInFinder {
                    Button("在 Finder 中顯示") {
                        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: fullPath)
                    }
                }
                Button("複製專案路徑") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(fullPath, forType: .string)
                }
            }
        }
        .help(tooltipText)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(record.projectName)，共消耗 \(QuotaFormatting.compactTokens(displayedTokens)) Tokens，佔總量百分之 \(sharePercent)，\(leftDetailCaption)，\(rightDetailCaption)")
    }

    private var leftDetailCaption: String {
        let sessions = record.sessionCount(for: filter)
        if filter == .all && record.codexTokens > 0 && record.agyTokens > 0 {
            return "CDX \(QuotaFormatting.compactTokens(record.codexTokens)) · AGY \(QuotaFormatting.compactTokens(record.agyTokens)) · \(sessions) 場"
        }
        let providerTag: String
        if filter == .codex || (record.codexTokens > 0 && record.agyTokens == 0) {
            providerTag = "CDX"
        } else {
            providerTag = "AGY"
        }
        if let path = record.displayPath, !path.isEmpty {
            return "\(providerTag) · \(path) · \(sessions) 場"
        }
        return "\(providerTag) · \(sessions) 場對話"
    }

    private var rightDetailCaption: String {
        let outStr = "輸出 \(QuotaFormatting.compactTokens(record.outputTokens(for: filter)))"
        if let cachePct = record.cacheHitPercent(for: filter) {
            return "快取 \(cachePct)% · \(outStr)"
        }
        return outStr
    }

    private var tooltipText: String {
        var lines: [String] = [record.projectName]
        if let path = record.fullPath ?? record.displayPath {
            lines.append("路徑：\(path)")
        }
        lines.append("總計：\(QuotaFormatting.formattedExactTokens(displayedTokens)) Tokens (\(sharePercent)%)")
        if record.codexTokens > 0 {
            lines.append("Codex：\(QuotaFormatting.formattedExactTokens(record.codexTokens)) (\(record.codexSessions) 場)")
        }
        if record.agyTokens > 0 {
            lines.append("Antigravity：\(QuotaFormatting.formattedExactTokens(record.agyTokens)) (\(record.agySessions) 場)")
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - 輕量微膠囊篩選組件

private struct NotionLeaderboardStatusStrip: View {
    @ObservedObject var store: QuotaStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var spinAngle: Double = 0

    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        HStack(spacing: 6) {
            statusLeadingIcon

            Text(statusMessageText)
                .font(.system(size: 10.5, weight: statusIsError ? .medium : .regular))
                .monospacedDigit()
                .foregroundStyle(statusTextColor)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(statusTooltipText)

            Spacer(minLength: 6)

            trailingActions
        }
        .padding(.horizontal, 15)
        .background(QuotaPalette.chromeSurface(isDark: isDark).opacity(0.45))
    }

    private var statusIsError: Bool {
        if case .error = store.notionStatus.phase { return true }
        return false
    }

    private var statusTextColor: Color {
        switch store.notionStatus.phase {
        case .error:
            return QuotaPalette.statusTextColor(for: .warning, isOverPace: true, isDark: isDark)
        case .connecting, .syncing:
            return .primary
        case .idle:
            return QuotaPalette.mutedText(isDark: isDark)
        case .unconfigured:
            return QuotaPalette.mutedText(isDark: isDark)
        }
    }

    @ViewBuilder
    private var statusLeadingIcon: some View {
        switch store.notionStatus.phase {
        case .connecting, .syncing:
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(QuotaPalette.healthyFill(isDark: isDark))
                .rotationEffect(.degrees(spinAngle))
                .onAppear {
                    withAnimation(.linear(duration: 0.95).repeatForever(autoreverses: false)) {
                        spinAngle = 360
                    }
                }
                .onDisappear {
                    spinAngle = 0
                }
        case .error:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(QuotaPalette.warningFill(isDark: isDark))
        case .idle:
            if store.notionConfig != nil {
                Circle()
                    .fill(QuotaPalette.healthyFill(isDark: isDark))
                    .frame(width: 6, height: 6)
            } else {
                Image(systemName: "square.and.arrow.up.on.square")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(QuotaPalette.subtleText(isDark: isDark))
            }
        case .unconfigured:
            Image(systemName: "square.and.arrow.up.on.square")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(QuotaPalette.subtleText(isDark: isDark))
        }
    }

    private var statusMessageText: String {
        switch store.notionStatus.phase {
        case .connecting:
            return "正在連接並初始化 Notion 資料庫…"
        case .syncing(let done, let total):
            if total > 0 {
                return "Notion 同步中 · \(done)/\(total) 筆"
            }
            return "Notion 正在比對差異明細…"
        case .error(let msg):
            return msg
        case .idle:
            if store.notionConfig != nil {
                if let syncedAt = store.notionStatus.lastSyncedAt {
                    let rel = QuotaFormatting.relativeUpdatedText(from: syncedAt, now: store.now)
                    if store.notionStatus.totalTrackedRows > 0 {
                        return "Notion 已同步 · \(rel)（\(store.notionStatus.totalTrackedRows) 筆）"
                    }
                    return "Notion 已同步 · \(rel)"
                }
                return "Notion 已連結 · 待同步每日排行"
            }
            return "自動將每日專案 Token 排行歸檔至 Notion"
        case .unconfigured:
            return "自動將每日專案 Token 排行歸檔至 Notion"
        }
    }

    private var statusTooltipText: String {
        if case .error(let msg) = store.notionStatus.phase {
            return msg
        }
        if let cfg = store.notionConfig {
            return "已綁定 Notion 資料庫：\(cfg.databaseTitle)"
        }
        return "點擊右側「連結設定」綁定 Notion Internal Integration"
    }

    @ViewBuilder
    private var trailingActions: some View {
        if store.notionConfig != nil {
            HStack(spacing: 5) {
                if !store.notionStatus.isBusy {
                    StripMicroButton(
                        title: statusIsError ? "重試" : "立即同步",
                        systemImage: "arrow.triangle.2.circlepath",
                        prominent: statusIsError,
                        isDark: isDark
                    ) {
                        Task { await store.syncNotionNow(forceFullReconcile: false) }
                    }
                    .help("立即差異同步近 30 日專案排行明細至 Notion")
                }

                StripMicroIconButton(
                    systemImage: "arrow.up.right.square",
                    isDark: isDark,
                    accessibilityLabel: "開啟 Notion 排行榜資料庫"
                ) {
                    store.openNotionDatabaseInBrowser()
                }
                .help("在瀏覽器／Notion 開啟此排行榜資料庫")

                if statusIsError {
                    StripMicroIconButton(
                        systemImage: "slider.horizontal.3",
                        isDark: isDark,
                        accessibilityLabel: "開啟 Notion 同步設定"
                    ) {
                        withAnimation(.easeOut(duration: 0.15)) {
                            store.focusNotionInSettings = true
                            store.showingSettings = true
                        }
                    }
                    .help("檢查 Notion 連線設定")
                }
            }
        } else if !store.notionStatus.isBusy {
            HStack(spacing: 4) {
                StripMicroButton(
                    title: "連結設定",
                    systemImage: "link.badge.plus",
                    prominent: true,
                    isDark: isDark
                ) {
                    withAnimation(.easeOut(duration: 0.15)) {
                        store.focusNotionInSettings = true
                        store.showingSettings = true
                    }
                }
                .help("前往偏好設定綁定 Notion 頁面並自動建立排行榜資料庫")

                StripMicroIconButton(
                    systemImage: "xmark",
                    isDark: isDark,
                    accessibilityLabel: "隱藏 Notion 提示列"
                ) {
                    withAnimation(.easeOut(duration: 0.14)) {
                        store.hideUnconfiguredNotionBanner = true
                    }
                }
                .help("隱藏此提示（仍可隨時於右上角偏好設定綁定 Notion）")
            }
        }
    }

    private struct StripMicroButton: View {
        let title: String
        let systemImage: String
        let prominent: Bool
        let isDark: Bool
        let action: () -> Void

        @State private var isHovered = false

        var body: some View {
            Button(action: action) {
                HStack(spacing: 3.5) {
                    Image(systemName: systemImage)
                        .font(.system(size: 9.5, weight: .semibold))
                    Text(title)
                        .font(.system(size: 10, weight: .medium))
                }
                .padding(.horizontal, 6.5)
                .padding(.vertical, 2.5)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(backgroundFill)
                )
                .foregroundStyle(foregroundFill)
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.12)) {
                    isHovered = hovering
                }
            }
        }

        private var backgroundFill: Color {
            if prominent {
                return QuotaPalette.healthyFill(isDark: isDark).opacity(isHovered ? (isDark ? 0.28 : 0.22) : (isDark ? 0.20 : 0.14))
            }
            return isHovered ? QuotaPalette.trackBackground(isDark: isDark) : QuotaPalette.badgeBackground(isDark: isDark)
        }

        private var foregroundFill: Color {
            if prominent {
                return QuotaPalette.accentBadgeText(isDark: isDark)
            }
            return isHovered ? .primary : QuotaPalette.mutedText(isDark: isDark)
        }
    }

    private struct StripMicroIconButton: View {
        let systemImage: String
        let isDark: Bool
        let accessibilityLabel: String
        let action: () -> Void

        @State private var isHovered = false

        var body: some View {
            Button(action: action) {
                Image(systemName: systemImage)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(isHovered ? Color.primary : QuotaPalette.mutedText(isDark: isDark))
                    .frame(width: 20, height: 19)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(isHovered ? QuotaPalette.trackBackground(isDark: isDark) : Color.clear)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(accessibilityLabel)
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.12)) {
                    isHovered = hovering
                }
            }
        }
    }
}

private struct CompactPillGroup<Item: Identifiable & Equatable>: View {
    let items: [Item]
    @Binding var selection: Item
    let labelProvider: (Item) -> String

    @Environment(\.colorScheme) private var colorScheme
    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items) { item in
                let active = (selection == item)
                Button {
                    withAnimation(.easeOut(duration: 0.14)) {
                        selection = item
                    }
                } label: {
                    Text(labelProvider(item))
                        .font(.system(size: 10.5, weight: active ? .semibold : .medium))
                        .monospacedDigit()
                        .foregroundStyle(
                            active
                                ? QuotaPalette.accentBadgeText(isDark: isDark)
                                : QuotaPalette.mutedText(isDark: isDark)
                        )
                        .padding(.horizontal, 7.5)
                        .padding(.vertical, 3)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(
                                    active
                                        ? QuotaPalette.healthyFill(isDark: isDark).opacity(isDark ? 0.20 : 0.15)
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
}
