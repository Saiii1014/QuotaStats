import AppKit
import SwiftUI

// MARK: - 雙重配速進度軌列（Signature Mechanism）

struct PaceQuotaMeterRow: View {
    let bucket: QuotaWindowBucket
    let now: Date
    @Environment(\.colorScheme) private var colorScheme

    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        let pace = bucket.evaluatePace(at: now)
        let severity = bucket.meterSeverity(at: now)
        let remFrac = bucket.clampedRemaining
        let statusColor = QuotaPalette.statusTextColor(
            for: severity,
            isOverPace: pace.isOverPace,
            isDark: isDark
        )
        let barColor = QuotaPalette.meterFill(for: severity, isDark: isDark)

        VStack(alignment: .leading, spacing: 5) {
            // 第一行：視窗名稱 ＋ 配速狀態 ＋ 剩餘百分比
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(bucket.label)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.primary)

                Text(pace.statusText)
                    .font(.system(size: 10.5, weight: pace.isOverPace ? .semibold : .medium))
                    .foregroundStyle(statusColor)
                    .lineLimit(1)

                Spacer(minLength: 6)

                Text("\(bucket.remainingPercentInt)%")
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(severity == .healthy ? Color.primary : statusColor)
            }

            // 中央：7pt 雙重配速進度軌 ＋ 剩餘時間基準刻度針
            GeometryReader { geo in
                let totalW = max(geo.size.width, 1)
                let trackH: CGFloat = 7.0
                let fillW = remFrac > 0 ? max(totalW * CGFloat(remFrac), 4.0) : 0

                ZStack(alignment: .leading) {
                    // 1. 底槽
                    RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                        .fill(QuotaPalette.trackBackground(isDark: isDark))
                        .frame(width: totalW, height: trackH)

                    // 2. 若超速消耗（剩餘額度 < 剩餘時間基準），由 0 至時間線繪製底層半透明警示膠囊，上疊實心棒後即無縫呈現落後缺口（避免 offset+clipShape 座標裁切）
                    if let tFrac = pace.timeRemainingFraction, tFrac > remFrac + 0.015 {
                        let targetW = min(max(totalW * CGFloat(tFrac), 4.0), totalW)
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .fill(QuotaPalette.overPaceGapFill(severity: severity, isDark: isDark))
                            .frame(width: targetW, height: trackH)
                    }

                    // 3. 剩餘額度實心色棒
                    if fillW > 0 {
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .fill(barColor)
                            .frame(width: min(fillW, totalW), height: trackH)
                    }

                    // 4. 剩餘時間基準游標針（Time Pace Marker）
                    if let tFrac = pace.timeRemainingFraction, tFrac > 0.01 && tFrac < 0.995 {
                        let markerX = min(max(totalW * CGFloat(tFrac), 2), totalW - 2)
                        ZStack {
                            Capsule()
                                .fill(isDark ? Color.black.opacity(0.75) : Color.white.opacity(0.92))
                                .frame(width: 4.0, height: 13.0)
                            Capsule()
                                .fill(isDark ? Color.white.opacity(0.92) : Color(white: 0.14))
                                .frame(width: 2.0, height: 11.5)
                        }
                        .position(x: markerX, y: 6.5)
                        .help("時間基準線：當前週期時間還剩 \(Int((tFrac * 100).rounded()))%")
                    }
                }
                .frame(height: 13)
            }
            .frame(height: 13)

            // 底行：精確回血倒數 ＋ 絕對時間 ＋ 時間線基準比例
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                if let absTime = bucket.resetAbsoluteTimeText() {
                    Text("\(bucket.resetCountdownText(at: now)) · \(absTime)")
                        .font(.system(size: 10.5, weight: .regular))
                        .monospacedDigit()
                        .foregroundStyle(QuotaPalette.mutedText(isDark: isDark))
                } else {
                    Text(bucket.resetCountdownText(at: now))
                        .font(.system(size: 10.5, weight: .regular))
                        .monospacedDigit()
                        .foregroundStyle(QuotaPalette.subtleText(isDark: isDark))
                }

                Spacer(minLength: 6)

                if let tFrac = pace.timeRemainingFraction {
                    HStack(spacing: 3.5) {
                        Capsule()
                            .fill(isDark ? Color.white.opacity(0.75) : Color(white: 0.25))
                            .frame(width: 1.8, height: 7.5)
                        Text("時間線 \(Int((tFrac * 100).rounded()))%")
                            .font(.system(size: 10.5, weight: .regular))
                            .monospacedDigit()
                            .foregroundStyle(QuotaPalette.subtleText(isDark: isDark))
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(bucket.label)，剩餘百分之 \(bucket.remainingPercentInt)，\(pace.statusText)，\(bucket.resetCountdownText(at: now))")
    }
}

// MARK: - 近 7 日 Token 消耗迷你柱狀圖區塊

struct SevenDayTokenChartSection: View {
    let dailyBuckets: [DailyTokenBucket]
    let todayStats: LocalSessionTokenStats
    let lifetimeTokens: Int64?
    let streakDays: Int?
    @Environment(\.colorScheme) private var colorScheme

    private var isDark: Bool { colorScheme == .dark }

    private var sevenDayTotal: Int64 {
        dailyBuckets.reduce(0) { $0 + $1.tokens }
    }

    private var peakTokens: Int64 {
        max(dailyBuckets.map(\.tokens).max() ?? 0, 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            // 標題列：明確標示為 Codex 專屬 Token 統計，消除雙平台合計誤讀
            HStack(alignment: .firstTextBaseline) {
                Text("Codex 近 7 日 Token 用量")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.primary)

                Spacer()

                Text("7 日合計 \(QuotaFormatting.compactTokens(sevenDayTotal))")
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(QuotaPalette.mutedText(isDark: isDark))
            }

            if dailyBuckets.isEmpty {
                Text("執行一次 Codex 對話後，此處將自動繪製每日 Token 消耗趨勢。")
                    .font(.system(size: 11))
                    .foregroundStyle(QuotaPalette.mutedText(isDark: isDark))
                    .padding(.vertical, 4)
            } else {
                // 7 根等寬對齊柱狀圖
                HStack(alignment: .bottom, spacing: 7) {
                    ForEach(dailyBuckets) { item in
                        let isToday = item.shortDayLabel == "今日"
                        let isPeak = item.tokens == peakTokens && item.tokens > 0
                        let ratio = Double(item.tokens) / Double(peakTokens)
                        let barHeight = item.tokens > 0 ? max(CGFloat(ratio) * 34.0, 6.0) : 2.0

                        VStack(spacing: 3.5) {
                            Text(item.tokens > 0 ? QuotaFormatting.compactTokens(item.tokens) : "—")
                                .font(.system(size: 9.5, weight: (isToday || isPeak) ? .semibold : .regular))
                                .monospacedDigit()
                                .foregroundStyle(
                                    (isToday || isPeak)
                                        ? Color.primary
                                        : QuotaPalette.subtleText(isDark: isDark)
                                )
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)

                            ZStack(alignment: .bottom) {
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(QuotaPalette.trackBackground(isDark: isDark).opacity(0.55))
                                    .frame(height: 34)

                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(barFillColor(isToday: isToday, isPeak: isPeak, hasValue: item.tokens > 0))
                                    .frame(height: barHeight)
                            }

                            Text(item.shortDayLabel)
                                .font(.system(size: 10, weight: isToday ? .semibold : .regular))
                                .monospacedDigit()
                                .foregroundStyle(
                                    isToday
                                        ? Color.primary
                                        : QuotaPalette.subtleText(isDark: isDark)
                                )
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                        .help("\(item.dateString)：Codex 消耗 \(QuotaFormatting.formattedExactTokens(item.tokens)) Tokens")
                    }
                }
                .padding(.top, 2)
            }

            // 底部單行摘要：僅於有歷史資料時呈現，避免與空狀態教學文案重複
            if !dailyBuckets.isEmpty {
                HStack(spacing: 8) {
                    if todayStats.totalTokens > 0 {
                        Label {
                            if let cachePct = todayStats.cacheHitPercent {
                                Text("今日快取命中 \(cachePct)% · 輸出 \(QuotaFormatting.compactTokens(todayStats.outputTokens))")
                                    .monospacedDigit()
                            } else {
                                Text("今日對話 \(todayStats.sessionCount) 場 · 共 \(QuotaFormatting.compactTokens(todayStats.totalTokens))")
                                    .monospacedDigit()
                            }
                        } icon: {
                            Image(systemName: "bolt.horizontal.fill")
                                .font(.system(size: 9.5, weight: .semibold))
                        }
                    } else if let streak = streakDays, streak > 0 {
                        Label {
                            Text("連續活躍 \(streak) 天")
                                .monospacedDigit()
                        } icon: {
                            Image(systemName: "waveform.path.ecg")
                                .font(.system(size: 9.5, weight: .semibold))
                        }
                    } else {
                        Text("今日尚無本地對話紀錄")
                    }

                    Spacer(minLength: 4)

                    if let lifetime = lifetimeTokens, lifetime > 0 {
                        Text("累計 \(QuotaFormatting.compactTokens(lifetime))")
                            .monospacedDigit()
                    }
                }
                .font(.system(size: 10.5, weight: .regular))
                .foregroundStyle(QuotaPalette.mutedText(isDark: isDark))
            }
        }
    }

    private func barFillColor(isToday: Bool, isPeak: Bool, hasValue: Bool) -> Color {
        guard hasValue else {
            return QuotaPalette.trackBackground(isDark: isDark)
        }
        if isToday {
            return QuotaPalette.healthyFill(isDark: isDark)
        }
        if isPeak {
            // 維持 OWN-WORLD 石墨中性色階，以較高明度對比突顯峰值日，不引入色盤外亮藍
            return isDark
                ? Color.white.opacity(0.62)
                : Color.black.opacity(0.54)
        }
        return isDark
            ? Color.white.opacity(0.30)
            : Color.black.opacity(0.24)
    }
}

// MARK: - 初次載入骨架列（取代中央轉圈 Spinner）

struct SkeletonMeterRow: View {
    let titleWidth: CGFloat
    @Environment(\.colorScheme) private var colorScheme
    @State private var pulse = false

    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                RoundedRectangle(cornerRadius: 3)
                    .fill(QuotaPalette.trackBackground(isDark: isDark))
                    .frame(width: titleWidth, height: 11)
                Spacer()
                RoundedRectangle(cornerRadius: 3)
                    .fill(QuotaPalette.trackBackground(isDark: isDark))
                    .frame(width: 34, height: 12)
            }
            RoundedRectangle(cornerRadius: 3.5)
                .fill(QuotaPalette.trackBackground(isDark: isDark))
                .frame(height: 7)
            RoundedRectangle(cornerRadius: 2.5)
                .fill(QuotaPalette.trackBackground(isDark: isDark).opacity(0.7))
                .frame(width: 120, height: 9)
        }
        .opacity(pulse ? 0.55 : 1.0)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
    }
}

// MARK: - 內聯必要 CLI 自動安裝進度列（青翠語意色、零彈窗打擾）

struct InlineBootstrapProgressBanner: View {
    let title: String
    let subtitle: String
    @Environment(\.colorScheme) private var colorScheme
    @State private var spinning = false

    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(QuotaPalette.healthyFill(isDark: isDark))
                .rotationEffect(.degrees(spinning ? 360 : 0))
                .animation(.linear(duration: 1.0).repeatForever(autoreverses: false), value: spinning)

            VStack(alignment: .leading, spacing: 1.5) {
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 10, weight: .regular))
                    .foregroundStyle(QuotaPalette.subtleText(isDark: isDark))
                    .lineLimit(1)
            }

            Spacer(minLength: 4)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(QuotaPalette.healthyFill(isDark: isDark).opacity(isDark ? 0.13 : 0.10))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(QuotaPalette.healthyFill(isDark: isDark).opacity(0.28), lineWidth: 1)
                )
        )
        .onAppear {
            spinning = true
        }
    }
}

// MARK: - 內聯錯誤與一鍵恢復列（零 Modal 打擾）

struct InlineRecoveryBanner: View {
    let message: String
    let recoveryCommand: String
    var customActionTitle: String? = nil
    var prominentCustomAction: Bool = false
    var showCopyFallback: Bool = false
    var customAction: (() -> Void)? = nil
    @Environment(\.colorScheme) private var colorScheme
    @State private var copied = false

    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(QuotaPalette.warningFill(isDark: isDark))

            Text(message)
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            if let customActionTitle, let customAction {
                HStack(spacing: 5) {
                    Button(action: customAction) {
                        Text(customActionTitle)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(
                                prominentCustomAction
                                    ? QuotaPalette.accentBadgeText(isDark: isDark)
                                    : Color.primary
                            )
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(
                                        prominentCustomAction
                                            ? QuotaPalette.healthyFill(isDark: isDark).opacity(isDark ? 0.24 : 0.16)
                                            : QuotaPalette.badgeBackground(isDark: isDark)
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(customActionTitle)

                    if showCopyFallback && !recoveryCommand.isEmpty {
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(recoveryCommand, forType: .string)
                            copied = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                                copied = false
                            }
                        } label: {
                            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(
                                    copied
                                        ? QuotaPalette.healthyFill(isDark: isDark)
                                        : QuotaPalette.mutedText(isDark: isDark)
                                )
                                .frame(width: 22, height: 22)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(QuotaPalette.badgeBackground(isDark: isDark))
                                )
                        }
                        .buttonStyle(.plain)
                        .help("複製指令：\(recoveryCommand)")
                        .accessibilityLabel("複製指令 \(recoveryCommand)")
                    }
                }
            } else {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(recoveryCommand, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                        copied = false
                    }
                } label: {
                    Text(copied ? "已複製" : "複製 \(recoveryCommand)")
                        .font(.system(size: 10.5, weight: .medium))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3.5)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(QuotaPalette.badgeBackground(isDark: isDark))
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("複製恢復指令 \(recoveryCommand)")
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(QuotaPalette.warningFill(isDark: isDark).opacity(isDark ? 0.13 : 0.10))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(QuotaPalette.warningFill(isDark: isDark).opacity(0.28), lineWidth: 1)
                )
        )
    }
}

// MARK: - 桌面 App 狀態提示與一鍵開啟列（供 Grok Bot 等桌面應用使用）

struct InlineAppActionBanner: View {
    let message: String
    let buttonTitle: String?
    let action: (() -> Void)?
    @Environment(\.colorScheme) private var colorScheme

    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: "info.circle.fill")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(QuotaPalette.mutedText(isDark: isDark))

            Text(message)
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(QuotaPalette.mutedText(isDark: isDark))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            if let buttonTitle, let action {
                Button(action: action) {
                    Text(buttonTitle)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(QuotaPalette.badgeBackground(isDark: isDark))
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(QuotaPalette.trackBackground(isDark: isDark).opacity(0.55))
        )
    }
}

// MARK: - 工具列細膩互動按鈕

struct ChromeIconButton: View {
    let systemName: String
    let label: String
    var isSpinning: Bool = false
    var isActive: Bool = false
    var isDisabled: Bool = false
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .medium))
                .rotationEffect(.degrees(isSpinning ? 360 : 0))
                .animation(
                    isSpinning
                        ? .linear(duration: 0.9).repeatForever(autoreverses: false)
                        : .easeOut(duration: 0.18),
                    value: isSpinning
                )
                .foregroundStyle(
                    isActive
                        ? QuotaPalette.healthyFill(isDark: isDark)
                        : (isHovered ? Color.primary : QuotaPalette.mutedText(isDark: isDark))
                )
                .frame(width: 26, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(
                            isActive
                                ? QuotaPalette.healthyFill(isDark: isDark).opacity(0.15)
                                : (isHovered ? QuotaPalette.badgeBackground(isDark: isDark) : Color.clear)
                        )
                )
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.45 : 1.0)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.15)) {
                isHovered = hovering
            }
        }
        .help(label)
        .accessibilityLabel(label)
    }
}

// MARK: - 緊湊標籤膠囊

struct MetricTagBadge: View {
    let text: String
    var prominent: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: prominent ? .semibold : .medium))
            .monospacedDigit()
            .foregroundStyle(
                prominent
                    ? QuotaPalette.accentBadgeText(isDark: isDark)
                    : QuotaPalette.mutedText(isDark: isDark)
            )
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(
                        prominent
                            ? QuotaPalette.healthyFill(isDark: isDark).opacity(isDark ? 0.16 : 0.12)
                            : QuotaPalette.badgeBackground(isDark: isDark)
                    )
            )
    }
}
