import Foundation

// MARK: - 嚴重程度與配速評估

enum QuotaSeverity: Int, Codable, Comparable {
    case healthy = 0
    case warning = 1
    case critical = 2

    static func < (lhs: QuotaSeverity, rhs: QuotaSeverity) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

struct PaceEvaluation: Equatable {
    enum State: Equatable {
        case standbyFull
        case comfortable(leadPercent: Int)
        case steady
        case burningFast(etaSeconds: TimeInterval?)
        case depleted
    }

    let state: State
    /// 當前視窗剩餘時間比例（0.0 ~ 1.0），用於在進度軌上繪製時間基準刻度
    let timeRemainingFraction: Double?

    var isOverPace: Bool {
        if case .burningFast = state { return true }
        if case .depleted = state { return true }
        return false
    }

    var statusText: String {
        switch state {
        case .standbyFull:
            return "滿額待命"
        case .comfortable(let lead):
            return lead >= 15 ? "儲備充裕 +\(lead)%" : "配速充裕"
        case .steady:
            return "配速正常"
        case .burningFast(let eta):
            if let eta, eta > 60 {
                return "超速 · 約 \(QuotaFormatting.shortDuration(eta)) 後耗盡"
            } else if eta != nil {
                return "超速 · 即將耗盡"
            } else {
                return "消耗偏快"
            }
        case .depleted:
            return "額度已耗盡"
        }
    }
}

// MARK: - 額度視窗桶

struct QuotaWindowBucket: Identifiable, Codable, Equatable {
    let id: String
    let label: String
    let shortLabel: String
    let remainingFraction: Double
    let windowDurationSeconds: TimeInterval
    let resetDate: Date?

    var clampedRemaining: Double {
        min(max(remainingFraction, 0.0), 1.0)
    }

    var remainingPercentInt: Int {
        Int((clampedRemaining * 100.0).rounded())
    }

    /// 純額度門檻嚴重度（供 Menu Bar 頂部遵循「≤25% 琥珀黃、≤10% 警示紅」規則使用）
    func thresholdSeverity() -> QuotaSeverity {
        let rem = clampedRemaining
        if rem <= 0.10 { return .critical }
        if rem <= 0.25 { return .warning }
        return .healthy
    }

    /// 面板量表綜合嚴重度（納入超速燃燒預警，確保色棒、缺口與超速文字語意色一致不撞色）
    func meterSeverity(at now: Date = Date()) -> QuotaSeverity {
        let rem = clampedRemaining
        if rem <= 0.10 {
            return .critical
        }
        if rem <= 0.25 {
            return .warning
        }
        let pace = evaluatePace(at: now)
        if pace.isOverPace {
            return .warning
        }
        return .healthy
    }

    func evaluatePace(at now: Date = Date()) -> PaceEvaluation {
        let rem = clampedRemaining
        if rem <= 0.005 {
            let tFrac = computeTimeRemainingFraction(at: now)
            return PaceEvaluation(state: .depleted, timeRemainingFraction: tFrac)
        }

        guard let resetDate, windowDurationSeconds > 0 else {
            return PaceEvaluation(state: .standbyFull, timeRemainingFraction: nil)
        }

        let remainingSec = resetDate.timeIntervalSince(now)
        if remainingSec <= 0 {
            return PaceEvaluation(state: .standbyFull, timeRemainingFraction: nil)
        }

        let timeRemFrac = min(max(remainingSec / windowDurationSeconds, 0.0), 1.0)
        let elapsedFrac = 1.0 - timeRemFrac
        let usedFrac = 1.0 - rem
        let delta = rem - timeRemFrac

        // 剛重置不到 2% 時間且用量極低時，視為正常起步
        if elapsedFrac < 0.02 && usedFrac < 0.08 {
            return PaceEvaluation(state: .steady, timeRemainingFraction: timeRemFrac)
        }

        if delta < -0.06 && usedFrac > 0.02 {
            let elapsedSec = max(elapsedFrac * windowDurationSeconds, 60.0)
            let burnRatePerSec = usedFrac / elapsedSec
            var projectedETA: TimeInterval? = nil
            if burnRatePerSec > 0 {
                let rawETA = rem / burnRatePerSec
                if rawETA < remainingSec * 0.92 {
                    projectedETA = rawETA
                }
            }
            return PaceEvaluation(state: .burningFast(etaSeconds: projectedETA), timeRemainingFraction: timeRemFrac)
        } else if delta >= 0.08 {
            let leadPct = Int((delta * 100.0).rounded())
            return PaceEvaluation(state: .comfortable(leadPercent: leadPct), timeRemainingFraction: timeRemFrac)
        } else {
            return PaceEvaluation(state: .steady, timeRemainingFraction: timeRemFrac)
        }
    }

    func resetCountdownText(at now: Date = Date()) -> String {
        guard let resetDate else {
            return clampedRemaining >= 0.995 ? "未觸發計時" : "等待更新"
        }
        let diff = resetDate.timeIntervalSince(now)
        if diff <= 0 {
            return "即將重置"
        }
        return "\(QuotaFormatting.shortDuration(diff)) 後重置"
    }

    func resetAbsoluteTimeText() -> String? {
        guard let resetDate else { return nil }
        return QuotaFormatting.absoluteResetTime(resetDate)
    }

    private func computeTimeRemainingFraction(at now: Date) -> Double? {
        guard let resetDate, windowDurationSeconds > 0 else { return nil }
        let sec = resetDate.timeIntervalSince(now)
        guard sec > 0 else { return nil }
        return min(max(sec / windowDurationSeconds, 0.0), 1.0)
    }
}

// MARK: - Codex 資料快照

struct DailyTokenBucket: Identifiable, Codable, Equatable {
    var id: String { dateString }
    let dateString: String // YYYY-MM-DD
    let shortDayLabel: String // MM/DD 或 週幾
    let tokens: Int64
}

struct LocalSessionTokenStats: Codable, Equatable {
    var inputTokens: Int64 = 0
    var cachedInputTokens: Int64 = 0
    var outputTokens: Int64 = 0
    var reasoningTokens: Int64 = 0
    var totalTokens: Int64 = 0
    var sessionCount: Int = 0

    var cacheHitPercent: Int? {
        guard inputTokens > 0 else { return nil }
        let ratio = min(max(Double(cachedInputTokens) / Double(inputTokens), 0.0), 1.0)
        return Int((ratio * 100.0).rounded())
    }
}

enum CLIRecoveryKind: String, Codable, Equatable {
    case missingBinary = "missing_binary"
    case outdatedBinary = "outdated_binary"
    case authRequired = "auth_required"
    case generalError = "general_error"
}

enum ManagedCLITool: String, CaseIterable, Codable, Identifiable {
    case agy = "agy"
    case codex = "codex"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .agy: return "Antigravity CLI (agy)"
        case .codex: return "Codex CLI (codex)"
        }
    }

    var shortBinaryName: String { rawValue }

    var loginCommand: String { "\(rawValue) login" }
}

struct CLIToolHealthStatus: Equatable {
    enum Phase: Equatable {
        case checking
        case installed(version: String, path: String)
        case outdated(version: String, path: String)
        case missing
        case installing(detail: String)
        case failed(message: String)
    }

    var phase: Phase = .checking

    var isInstalling: Bool {
        if case .installing = phase { return true }
        return false
    }

    var isReady: Bool {
        if case .installed = phase { return true }
        return false
    }
}

struct CodexSnapshot: Codable, Equatable {
    var planType: String
    var buckets: [QuotaWindowBucket]
    var creditsBalance: Double?
    var creditsUnlimited: Bool
    var resetCreditsAvailable: Int
    var dailyBuckets: [DailyTokenBucket]
    var todaySessionStats: LocalSessionTokenStats
    var lifetimeTokens: Int64?
    var streakDays: Int?
    var isFromOfflineCache: Bool
    var errorMessage: String?
    var recoveryKind: CLIRecoveryKind? = nil
    var updatedAt: Date

    func bottleneckBucket(scope: CodexBottleneckScope) -> QuotaWindowBucket? {
        let filtered: [QuotaWindowBucket]
        switch scope {
        case .allLowest:
            filtered = buckets
        case .fiveHourOnly:
            let short = buckets.filter { $0.windowDurationSeconds <= 6 * 3600 }
            filtered = short.isEmpty ? buckets : short
        case .weeklyOnly:
            let long = buckets.filter { $0.windowDurationSeconds > 6 * 3600 }
            filtered = long.isEmpty ? buckets : long
        }
        return filtered.min(by: { $0.clampedRemaining < $1.clampedRemaining })
    }
}

// MARK: - Antigravity 資料快照

struct AntigravityGroupSnapshot: Identifiable, Codable, Equatable {
    let id: String
    let title: String
    let modelsHint: String
    let buckets: [QuotaWindowBucket]

    var lowestBucket: QuotaWindowBucket? {
        buckets.min(by: { $0.clampedRemaining < $1.clampedRemaining })
    }
}

struct AntigravitySnapshot: Codable, Equatable {
    var groups: [AntigravityGroupSnapshot]
    var isFromOfflineCache: Bool
    var errorMessage: String?
    var recoveryKind: CLIRecoveryKind? = nil
    var updatedAt: Date

    func bottleneckBucket(scope: AgyBottleneckScope) -> QuotaWindowBucket? {
        let targetGroups: [AntigravityGroupSnapshot]
        switch scope {
        case .allLowest:
            targetGroups = groups
        case .geminiOnly:
            let g = groups.filter { $0.id == "gemini" }
            targetGroups = g.isEmpty ? groups : g
        case .thirdPartyOnly:
            let tp = groups.filter { $0.id == "3p" }
            targetGroups = tp.isEmpty ? groups : tp
        }
        let allBuckets = targetGroups.flatMap(\.buckets)
        return allBuckets.min(by: { $0.clampedRemaining < $1.clampedRemaining })
    }
}

// MARK: - Grok Bot 資料快照

struct GrokBotSnapshot: Codable, Equatable {
    var isInstalled: Bool
    var isSignedIn: Bool
    var planName: String
    var isTrial: Bool
    var isTeamSeat: Bool
    var prepaidBalanceCents: Int
    var buckets: [QuotaWindowBucket]
    var cacheReadAt: Date?
    var appVersion: String?
    var errorMessage: String?
    var updatedAt: Date

    var primaryBucket: QuotaWindowBucket? {
        buckets.min(by: { $0.clampedRemaining < $1.clampedRemaining })
    }
}

// MARK: - 面板主視圖分頁與專案 Token 追蹤模型

enum DashboardTab: String, CaseIterable, Codable, Identifiable {
    case overview = "overview"
    case projects = "projects"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return "額度總覽"
        case .projects: return "專案排行"
        }
    }
}

enum ProjectTimeRange: String, CaseIterable, Codable, Identifiable {
    case today = "today"
    case sevenDays = "7d"
    case thirtyDays = "30d"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .today: return "今日"
        case .sevenDays: return "7 日"
        case .thirtyDays: return "30 日"
        }
    }

    var daysWindow: Int {
        switch self {
        case .today: return 1
        case .sevenDays: return 7
        case .thirtyDays: return 30
        }
    }
}

enum ProjectProviderFilter: String, CaseIterable, Codable, Identifiable {
    case all = "all"
    case codex = "codex"
    case antigravity = "agy"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .all: return "全部"
        case .codex: return "Codex"
        case .antigravity: return "AGY"
        }
    }
}

struct ProjectTokenRecord: Identifiable, Codable, Equatable {
    let id: String
    let projectName: String
    let displayPath: String?
    let fullPath: String?
    let isUnassigned: Bool

    var codexTokens: Int64
    var agyTokens: Int64
    var codexInputTokens: Int64
    var codexCachedTokens: Int64
    var codexOutputTokens: Int64
    var agyInputTokens: Int64
    var agyCachedTokens: Int64
    var agyOutputTokens: Int64
    var codexSessions: Int
    var agySessions: Int
    var lastActiveAt: Date

    func tokens(for filter: ProjectProviderFilter) -> Int64 {
        switch filter {
        case .all: return codexTokens + agyTokens
        case .codex: return codexTokens
        case .antigravity: return agyTokens
        }
    }

    func outputTokens(for filter: ProjectProviderFilter) -> Int64 {
        switch filter {
        case .all: return codexOutputTokens + agyOutputTokens
        case .codex: return codexOutputTokens
        case .antigravity: return agyOutputTokens
        }
    }

    func sessionCount(for filter: ProjectProviderFilter) -> Int {
        switch filter {
        case .all: return codexSessions + agySessions
        case .codex: return codexSessions
        case .antigravity: return agySessions
        }
    }

    func cacheHitPercent(for filter: ProjectProviderFilter) -> Int? {
        let totalIn: Int64
        let cachedIn: Int64
        switch filter {
        case .all:
            totalIn = codexInputTokens + agyInputTokens
            cachedIn = codexCachedTokens + agyCachedTokens
        case .codex:
            totalIn = codexInputTokens
            cachedIn = codexCachedTokens
        case .antigravity:
            totalIn = agyInputTokens
            cachedIn = agyCachedTokens
        }
        guard totalIn > 0 else { return nil }
        let ratio = min(max(Double(cachedIn) / Double(totalIn), 0.0), 1.0)
        return Int((ratio * 100.0).rounded())
    }
}

struct ProjectUsageSnapshot: Codable, Equatable {
    var todayRecords: [ProjectTokenRecord]
    var sevenDayRecords: [ProjectTokenRecord]
    var thirtyDayRecords: [ProjectTokenRecord]
    var updatedAt: Date

    func records(for range: ProjectTimeRange, provider: ProjectProviderFilter) -> [ProjectTokenRecord] {
        let base: [ProjectTokenRecord]
        switch range {
        case .today: base = todayRecords
        case .sevenDays: base = sevenDayRecords
        case .thirtyDays: base = thirtyDayRecords
        }
        return base
            .filter { $0.tokens(for: provider) > 0 }
            .sorted { lhs, rhs in
                let lt = lhs.tokens(for: provider)
                let rt = rhs.tokens(for: provider)
                if lt != rt { return lt > rt }
                return lhs.lastActiveAt > rhs.lastActiveAt
            }
    }
}

// MARK: - Notion 每日專案排行同步模型

struct DailyProjectTokenRecord: Identifiable, Codable, Equatable {
    var id: String { "\(dateString)|\(projectId)" }
    let dateString: String // YYYY-MM-DD（本地時區日曆日）
    let projectId: String
    let projectName: String
    let displayPath: String? // 去識別化相對路徑（如 ~/...）
    let isUnassigned: Bool

    var codexTokens: Int64
    var agyTokens: Int64
    var codexInputTokens: Int64
    var codexCachedTokens: Int64
    var codexOutputTokens: Int64
    var agyInputTokens: Int64
    var agyCachedTokens: Int64
    var agyOutputTokens: Int64
    var codexSessions: Int
    var agySessions: Int
    var lastActiveAt: Date

    var totalTokens: Int64 { codexTokens + agyTokens }
    var totalInputTokens: Int64 { codexInputTokens + agyInputTokens }
    var totalCachedTokens: Int64 { codexCachedTokens + agyCachedTokens }
    var totalOutputTokens: Int64 { codexOutputTokens + agyOutputTokens }
    var totalSessions: Int { codexSessions + agySessions }

    var cacheHitRatio: Double? {
        guard totalInputTokens > 0 else { return nil }
        return min(max(Double(totalCachedTokens) / Double(totalInputTokens), 0.0), 1.0)
    }

    var activeProviders: [String] {
        var list: [String] = []
        if codexTokens > 0 { list.append("Codex") }
        if agyTokens > 0 { list.append("Antigravity") }
        return list
    }
}

enum NotionSyncInterval: Int, CaseIterable, Codable, Identifiable {
    case manual = 0
    case fifteenMinutes = 15
    case thirtyMinutes = 30
    case sixtyMinutes = 60
    case daily = 1440

    var id: Int { rawValue }

    var displayName: String {
        switch self {
        case .manual: return "手動"
        case .fifteenMinutes: return "15 分"
        case .thirtyMinutes: return "30 分"
        case .sixtyMinutes: return "1 小時"
        case .daily: return "每日"
        }
    }
}

struct NotionSyncConfig: Codable, Equatable {
    var databaseId: String
    var databaseTitle: String
    var databaseURL: String?
    var titlePropertyName: String
    var autoSyncInterval: NotionSyncInterval
    var includeUnassigned: Bool
    var distinguishDevice: Bool
    var deviceLabel: String
}

struct NotionSyncStatus: Equatable {
    enum Phase: Equatable {
        case unconfigured
        case idle
        case connecting
        case syncing(completed: Int, total: Int)
        case error(message: String)
    }

    var phase: Phase = .unconfigured
    var lastSyncedAt: Date? = nil
    var lastSyncedRowCount: Int = 0
    var totalTrackedRows: Int = 0

    var isBusy: Bool {
        switch phase {
        case .connecting, .syncing:
            return true
        default:
            return false
        }
    }
}

struct PersistedQuotaCache: Codable {
    var codex: CodexSnapshot?
    var antigravity: AntigravitySnapshot?
    var grokBot: GrokBotSnapshot?
    var projectUsage: ProjectUsageSnapshot?
}

// MARK: - 使用者偏好設定

enum MenuBarWidgetStyle: String, CaseIterable, Codable, Identifiable {
    case barWithText = "bar_text"
    case compactText = "compact_text"
    case ringWithText = "ring_text"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .barWithText: return "雙行標籤＋迷你進度條"
        case .compactText: return "極簡雙行百分比"
        case .ringWithText: return "迷你圓環＋百分比"
        }
    }
}

enum FloatingHUDMode: String, CaseIterable, Codable, Identifiable {
    case autoWhenOccluded = "auto_occluded"
    case alwaysOn = "always_on"
    case disabled = "disabled"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .autoWhenOccluded: return "智慧補位（選單列滿載被遮擋時自動浮出）"
        case .alwaysOn: return "永遠常駐顯示瀏海動態島／微膠囊"
        case .disabled: return "關閉懸浮動態島"
        }
    }
}

enum CodexBottleneckScope: String, CaseIterable, Codable, Identifiable {
    case allLowest = "all_lowest"
    case fiveHourOnly = "5h_only"
    case weeklyOnly = "weekly_only"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .allLowest: return "智慧短板（取最低剩餘 %）"
        case .fiveHourOnly: return "優先顯示短期（5 小時）"
        case .weeklyOnly: return "優先顯示長線（每週）"
        }
    }
}

enum AgyBottleneckScope: String, CaseIterable, Codable, Identifiable {
    case allLowest = "all_lowest"
    case geminiOnly = "gemini_only"
    case thirdPartyOnly = "3p_only"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .allLowest: return "全部模型池取最低剩餘 %"
        case .geminiOnly: return "僅鎖定 Gemini 模型池"
        case .thirdPartyOnly: return "僅鎖定 Claude / GPT 模型池"
        }
    }
}

// MARK: - 格式化工具

enum QuotaFormatting {
    static func shortDuration(_ seconds: TimeInterval) -> String {
        let totalMinutes = max(Int((seconds / 60.0).rounded()), 1)
        let days = totalMinutes / (24 * 60)
        let hours = (totalMinutes % (24 * 60)) / 60
        let mins = totalMinutes % 60

        if days > 0 {
            return hours > 0 ? "\(days)d \(hours)h" : "\(days)d"
        } else if hours > 0 {
            return mins > 0 ? "\(hours)h \(mins)m" : "\(hours)h"
        } else {
            return "\(mins)m"
        }
    }

    static func compactTokens(_ count: Int64) -> String {
        let absVal = Double(abs(count))
        let sign = count < 0 ? "-" : ""
        if absVal >= 1_000_000_000 {
            return String(format: "%@%.1fB", sign, absVal / 1_000_000_000.0)
        } else if absVal >= 1_000_000 {
            let val = absVal / 1_000_000.0
            return val >= 100 ? String(format: "%@%.0fM", sign, val) : String(format: "%@%.1fM", sign, val)
        } else if absVal >= 1_000 {
            let val = absVal / 1_000.0
            return val >= 100 ? String(format: "%@%.0fK", sign, val) : String(format: "%@%.1fK", sign, val)
        } else {
            return "\(count)"
        }
    }

    static func formattedExactTokens(_ count: Int64) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter.string(from: NSNumber(value: count)) ?? "\(count)"
    }

    static func formattedCredits(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = value >= 100 ? 0 : 1
        return formatter.string(from: NSNumber(value: value)) ?? String(format: "%.0f", value)
    }

    static func absoluteResetTime(_ date: Date) -> String {
        let calendar = Calendar.current
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_Hant_TW")
        if calendar.isDateInToday(date) {
            formatter.dateFormat = "今日 HH:mm"
        } else if calendar.isDateInTomorrow(date) {
            formatter.dateFormat = "明日 HH:mm"
        } else {
            formatter.dateFormat = "MM/dd HH:mm"
        }
        return formatter.string(from: date)
    }

    static func relativeUpdatedText(from date: Date, now: Date = Date()) -> String {
        let sec = Int(now.timeIntervalSince(date))
        if sec < 15 {
            return "剛剛同步"
        } else if sec < 60 {
            return "\(sec) 秒前"
        } else if sec < 3600 {
            return "\(sec / 60) 分鐘前"
        } else {
            return "\(sec / 3600) 小時前"
        }
    }
}
