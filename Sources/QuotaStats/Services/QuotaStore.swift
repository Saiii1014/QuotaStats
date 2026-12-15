import AppKit
import Combine
import Foundation

@MainActor
final class QuotaStore: ObservableObject {
    // MARK: - 公開觀測狀態

    @Published var codex: CodexSnapshot?
    @Published var antigravity: AntigravitySnapshot?
    @Published var grokBot: GrokBotSnapshot?
    @Published var projectUsage: ProjectUsageSnapshot?
    @Published var isRefreshing: Bool = false
    @Published var now: Date = Date()
    @Published var showingSettings: Bool = false
    @Published var focusNotionInSettings: Bool = false
    @Published var selectedTab: DashboardTab = .overview
    @Published var projectProviderFilter: ProjectProviderFilter = .all
    @Published var notionConfig: NotionSyncConfig?
    @Published var notionStatus: NotionSyncStatus = NotionSyncStatus()
    @Published var isMenuBarCurrentlyOccluded: Bool = false
    @Published var isHUDUndocked: Bool = false

    @Published var hideUnconfiguredNotionBanner: Bool {
        didSet {
            defaults.set(hideUnconfiguredNotionBanner, forKey: Keys.hideUnconfiguredNotionBanner)
        }
    }

    @Published var projectTimeRange: ProjectTimeRange {
        didSet {
            defaults.set(projectTimeRange.rawValue, forKey: Keys.projectTimeRange)
        }
    }

    // MARK: - 偏好設定

    @Published var menuBarStyle: MenuBarWidgetStyle {
        didSet {
            defaults.set(menuBarStyle.rawValue, forKey: Keys.menuBarStyle)
            onMenuBarAppearanceChanged?()
        }
    }

    @Published var codexScope: CodexBottleneckScope {
        didSet {
            defaults.set(codexScope.rawValue, forKey: Keys.codexScope)
            onMenuBarAppearanceChanged?()
        }
    }

    @Published var agyScope: AgyBottleneckScope {
        didSet {
            defaults.set(agyScope.rawValue, forKey: Keys.agyScope)
            onMenuBarAppearanceChanged?()
        }
    }

    @Published var showCodexInMenuBar: Bool {
        didSet {
            defaults.set(showCodexInMenuBar, forKey: Keys.showCodexInMenuBar)
            onMenuBarAppearanceChanged?()
        }
    }

    @Published var showAgyInMenuBar: Bool {
        didSet {
            defaults.set(showAgyInMenuBar, forKey: Keys.showAgyInMenuBar)
            onMenuBarAppearanceChanged?()
        }
    }

    @Published var showGrokInMenuBar: Bool {
        didSet {
            defaults.set(showGrokInMenuBar, forKey: Keys.showGrokInMenuBar)
            onMenuBarAppearanceChanged?()
        }
    }

    @Published var alwaysColorizeMenuBar: Bool {
        didSet {
            defaults.set(alwaysColorizeMenuBar, forKey: Keys.alwaysColorizeMenuBar)
            onMenuBarAppearanceChanged?()
        }
    }

    @Published var notificationsEnabled: Bool {
        didSet {
            defaults.set(notificationsEnabled, forKey: Keys.notificationsEnabled)
            if notificationsEnabled {
                notificationManager.requestAuthorizationIfNeeded()
            }
        }
    }

    @Published var refreshIntervalMinutes: Int {
        didSet {
            defaults.set(refreshIntervalMinutes, forKey: Keys.refreshIntervalMinutes)
            reschedulePollingTimer()
        }
    }

    @Published var launchAtLogin: Bool {
        didSet {
            LaunchAtLoginManager.setEnabled(launchAtLogin)
        }
    }

    @Published var floatingHUDMode: FloatingHUDMode {
        didSet {
            defaults.set(floatingHUDMode.rawValue, forKey: Keys.floatingHUDMode)
            onMenuBarAppearanceChanged?()
        }
    }

    @Published var globalHotKeyEnabled: Bool {
        didSet {
            defaults.set(globalHotKeyEnabled, forKey: Keys.globalHotKeyEnabled)
            GlobalHotKeyManager.shared.setEnabled(globalHotKeyEnabled)
        }
    }

    var onMenuBarAppearanceChanged: (() -> Void)?
    var onResetHUDPositionRequested: (() -> Void)?

    // MARK: - 內部元件

    private let defaults = UserDefaults.standard
    private let notificationManager = QuotaNotificationManager()
    private var pollingTimer: Timer?
    private var notionSyncTimer: Timer?
    private var clockTimer: Timer?
    private var sessionWatcher: SessionFileWatcher?
    private var wakeObserver: NSObjectProtocol?
    private let isMockMode: Bool

    private enum Keys {
        static let menuBarStyle = "qs.menuBarStyle"
        static let codexScope = "qs.codexScope"
        static let agyScope = "qs.agyScope"
        static let alwaysColorizeMenuBar = "qs.alwaysColorize"
        static let notificationsEnabled = "qs.notificationsEnabled"
        static let refreshIntervalMinutes = "qs.refreshIntervalMinutes"
        static let projectTimeRange = "qs.projectTimeRange"
        static let showCodexInMenuBar = "qs.showCodexInMenuBar"
        static let showAgyInMenuBar = "qs.showAgyInMenuBar"
        static let showGrokInMenuBar = "qs.showGrokInMenuBar"
        static let hideUnconfiguredNotionBanner = "qs.hideUnconfiguredNotionBanner"
        static let floatingHUDMode = "qs.floatingHUDMode"
        static let globalHotKeyEnabled = "qs.globalHotKeyEnabled"
    }

    // MARK: - 初始化

    init(mockMode: Bool = false) {
        self.isMockMode = mockMode
        self.menuBarStyle = MenuBarWidgetStyle(rawValue: defaults.string(forKey: Keys.menuBarStyle) ?? "") ?? .barWithText
        self.codexScope = CodexBottleneckScope(rawValue: defaults.string(forKey: Keys.codexScope) ?? "") ?? .allLowest
        self.agyScope = AgyBottleneckScope(rawValue: defaults.string(forKey: Keys.agyScope) ?? "") ?? .allLowest
        self.showCodexInMenuBar = defaults.object(forKey: Keys.showCodexInMenuBar) as? Bool ?? true
        self.showAgyInMenuBar = defaults.object(forKey: Keys.showAgyInMenuBar) as? Bool ?? true
        if let savedGrok = defaults.object(forKey: Keys.showGrokInMenuBar) as? Bool {
            self.showGrokInMenuBar = savedGrok
        } else {
            let grokPresent = mockMode || (GrokBotService.installedAppURL() != nil) || FileManager.default.fileExists(atPath: GrokBotService.persistenceDirectoryURL.path)
            self.showGrokInMenuBar = grokPresent
        }
        self.alwaysColorizeMenuBar = defaults.object(forKey: Keys.alwaysColorizeMenuBar) as? Bool ?? false
        self.notificationsEnabled = defaults.object(forKey: Keys.notificationsEnabled) as? Bool ?? true
        let savedMins = defaults.integer(forKey: Keys.refreshIntervalMinutes)
        self.refreshIntervalMinutes = [1, 3, 5, 15].contains(savedMins) ? savedMins : 3
        self.projectTimeRange = ProjectTimeRange(rawValue: defaults.string(forKey: Keys.projectTimeRange) ?? "") ?? .sevenDays
        self.hideUnconfiguredNotionBanner = defaults.object(forKey: Keys.hideUnconfiguredNotionBanner) as? Bool ?? false
        self.floatingHUDMode = FloatingHUDMode(rawValue: defaults.string(forKey: Keys.floatingHUDMode) ?? "") ?? .autoWhenOccluded
        self.globalHotKeyEnabled = defaults.object(forKey: Keys.globalHotKeyEnabled) as? Bool ?? true
        self.launchAtLogin = LaunchAtLoginManager.isEnabled

        if !mockMode {
            loadPersistedCache()
            loadPersistedNotionState()
            setupRuntimeMonitors()
            if notificationsEnabled {
                notificationManager.requestAuthorizationIfNeeded()
            }
        }
    }

    // MARK: - 頂部 Menu Bar 濃縮摘要計算

    struct MenuBarMetricSummary: Equatable {
        let tag: String
        let percent: Int?
        let fraction: Double
        let severity: QuotaSeverity
        let hasError: Bool
    }

    var codexMenuSummary: MenuBarMetricSummary {
        guard let codex else {
            return MenuBarMetricSummary(tag: "CDX", percent: nil, fraction: 0, severity: .healthy, hasError: false)
        }
        if let bucket = codex.bottleneckBucket(scope: codexScope) {
            return MenuBarMetricSummary(
                tag: "CDX",
                percent: bucket.remainingPercentInt,
                fraction: bucket.clampedRemaining,
                severity: bucket.thresholdSeverity(),
                hasError: codex.errorMessage != nil
            )
        }
        return MenuBarMetricSummary(
            tag: "CDX",
            percent: nil,
            fraction: 0,
            severity: .healthy,
            hasError: codex.errorMessage != nil
        )
    }

    var agyMenuSummary: MenuBarMetricSummary {
        guard let antigravity else {
            return MenuBarMetricSummary(tag: "AGY", percent: nil, fraction: 0, severity: .healthy, hasError: false)
        }
        if let bucket = antigravity.bottleneckBucket(scope: agyScope) {
            return MenuBarMetricSummary(
                tag: "AGY",
                percent: bucket.remainingPercentInt,
                fraction: bucket.clampedRemaining,
                severity: bucket.thresholdSeverity(),
                hasError: antigravity.errorMessage != nil
            )
        }
        return MenuBarMetricSummary(
            tag: "AGY",
            percent: nil,
            fraction: 0,
            severity: .healthy,
            hasError: antigravity.errorMessage != nil
        )
    }

    var grokMenuSummary: MenuBarMetricSummary {
        guard let grokBot else {
            return MenuBarMetricSummary(tag: "GRK", percent: nil, fraction: 0, severity: .healthy, hasError: false)
        }
        if let bucket = grokBot.primaryBucket {
            return MenuBarMetricSummary(
                tag: "GRK",
                percent: bucket.remainingPercentInt,
                fraction: bucket.clampedRemaining,
                severity: bucket.thresholdSeverity(),
                hasError: grokBot.errorMessage != nil
            )
        }
        return MenuBarMetricSummary(
            tag: "GRK",
            percent: nil,
            fraction: 0,
            severity: .healthy,
            hasError: grokBot.isInstalled && grokBot.errorMessage != nil
        )
    }

    var activeMenuBarSummaries: [MenuBarMetricSummary] {
        var list: [MenuBarMetricSummary] = []
        if showCodexInMenuBar { list.append(codexMenuSummary) }
        if showAgyInMenuBar { list.append(agyMenuSummary) }
        if showGrokInMenuBar { list.append(grokMenuSummary) }
        return list
    }

    var lastUpdatedDate: Date? {
        let dates = [codex?.updatedAt, antigravity?.updatedAt, grokBot?.updatedAt].compactMap { $0 }
        return dates.max()
    }

    // MARK: - 資料刷新

    func refreshAll(force: Bool = false) async {
        guard !isMockMode else { return }
        if isRefreshing && !force { return }

        isRefreshing = true
        now = Date()

        async let codexTask: Result<CodexSnapshot, Error> = {
            do {
                return .success(try await CodexService.fetchSnapshot())
            } catch {
                return .failure(error)
            }
        }()

        async let agyTask: Result<AntigravitySnapshot, Error> = {
            do {
                return .success(try await AntigravityService.fetchSnapshot())
            } catch {
                return .failure(error)
            }
        }()

        async let projTask: ProjectUsageSnapshot = await ProjectTokenService.shared.fetchProjectUsage()

        let (codexRes, agyRes, projRes) = await (codexTask, agyTask, projTask)
        self.projectUsage = projRes
        self.grokBot = GrokBotService.fetchSnapshot()

        switch codexRes {
        case .success(let snap):
            self.codex = snap
        case .failure(let err):
            if var existing = self.codex {
                existing.isFromOfflineCache = true
                existing.errorMessage = err.localizedDescription
                self.codex = existing
            } else {
                self.codex = CodexSnapshot(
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
                    errorMessage: err.localizedDescription,
                    updatedAt: Date()
                )
            }
        }

        switch agyRes {
        case .success(let snap):
            self.antigravity = snap
        case .failure(let err):
            if var existing = self.antigravity {
                existing.isFromOfflineCache = true
                existing.errorMessage = err.localizedDescription
                self.antigravity = existing
            } else {
                self.antigravity = AntigravitySnapshot(
                    groups: [],
                    isFromOfflineCache: true,
                    errorMessage: err.localizedDescription,
                    updatedAt: Date()
                )
            }
        }

        self.now = Date()
        self.isRefreshing = false
        savePersistedCache()
        notificationManager.evaluateTransitions(
            codex: self.codex,
            antigravity: self.antigravity,
            grokBot: self.grokBot,
            notificationsEnabled: self.notificationsEnabled
        )
        onMenuBarAppearanceChanged?()
        await syncNotionIfDue()
    }

    func refreshIfStaleOnPopoverOpen() {
        guard !isMockMode else { return }
        now = Date()
        guard let last = lastUpdatedDate else {
            Task { await refreshAll() }
            return
        }
        if Date().timeIntervalSince(last) >= 60 {
            Task { await refreshAll() }
        }
    }

    // MARK: - 背景監聽與快取

    private func setupRuntimeMonitors() {
        reschedulePollingTimer()
        rescheduleNotionSyncTimer()

        // 每 30 秒更新一次相對時間與倒數計時顯示（零外部 CLI 開銷，並順帶檢查跨日換日 Notion 自動歸檔）
        clockTimer = Timer.scheduledTimer(withTimeInterval: 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.now = Date()
                await self.syncNotionIfDayRolledOver()
            }
        }

        sessionWatcher = SessionFileWatcher { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let updated = CodexService.refreshLocalStatsOnly(into: self.codex) {
                    self.codex = updated
                }
                self.grokBot = GrokBotService.fetchSnapshot()
                self.onMenuBarAppearanceChanged?()
                let updatedProjects = await ProjectTokenService.shared.fetchProjectUsage()
                self.projectUsage = updatedProjects
            }
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.sessionWatcher?.rebuildWatchers()
                await self.refreshAll(force: true)
                await self.syncNotionOnWakeIfNeeded()
            }
        }
    }

    private func reschedulePollingTimer() {
        pollingTimer?.invalidate()
        guard !isMockMode else { return }
        let interval = TimeInterval(max(refreshIntervalMinutes, 1) * 60)
        pollingTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.refreshAll()
            }
        }
    }

    private static var cacheFileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        let dir = base.appendingPathComponent("QuotaStats", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("snapshot_cache.json")
    }

    private func loadPersistedCache() {
        guard let data = try? Data(contentsOf: Self.cacheFileURL),
              let cached = try? JSONDecoder().decode(PersistedQuotaCache.self, from: data) else {
            return
        }
        self.codex = cached.codex
        self.antigravity = cached.antigravity
        self.grokBot = cached.grokBot
        self.projectUsage = cached.projectUsage
    }

    private func savePersistedCache() {
        let cache = PersistedQuotaCache(
            codex: codex,
            antigravity: antigravity,
            grokBot: grokBot,
            projectUsage: projectUsage
        )
        if let data = try? JSONEncoder().encode(cache) {
            try? data.write(to: Self.cacheFileURL, options: .atomic)
        }
    }

    // MARK: - Notion 專案排行同步控制

    private func loadPersistedNotionState() {
        guard let stored = NotionCredentialStore.load(),
              !stored.secret.isEmpty,
              let config = stored.config else {
            self.notionConfig = nil
            self.notionStatus = NotionSyncStatus(phase: .unconfigured)
            return
        }
        self.notionConfig = config
        self.notionStatus = NotionSyncStatus(phase: .idle)
        let dbId = config.databaseId
        Task {
            let summary = await NotionSyncService.shared.loadSavedLedgerSummary(for: dbId)
            self.notionStatus.lastSyncedAt = summary.lastSyncedAt
            self.notionStatus.totalTrackedRows = summary.trackedRows
        }
    }

    func rescheduleNotionSyncTimer() {
        notionSyncTimer?.invalidate()
        notionSyncTimer = nil
        guard !isMockMode,
              let config = notionConfig,
              config.autoSyncInterval != .manual else {
            return
        }
        let intervalSec = TimeInterval(max(config.autoSyncInterval.rawValue, 15) * 60)
        notionSyncTimer = Timer.scheduledTimer(withTimeInterval: intervalSec, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.syncNotionNow(forceFullReconcile: false)
            }
        }
    }

    func connectAndProvisionNotion(
        secret: String,
        targetInput: String,
        autoSyncInterval: NotionSyncInterval = .thirtyMinutes,
        includeUnassigned: Bool = true,
        distinguishDevice: Bool = false,
        deviceLabel: String = ""
    ) async -> Bool {
        guard !isMockMode else { return false }
        notionStatus.phase = .connecting

        do {
            let trimmedSecret = secret.trimmingCharacters(in: .whitespacesAndNewlines)
            let config = try await NotionSyncService.shared.connectAndProvisionDatabase(
                secret: trimmedSecret,
                targetInput: targetInput,
                autoSyncInterval: autoSyncInterval,
                includeUnassigned: includeUnassigned,
                distinguishDevice: distinguishDevice,
                deviceLabel: deviceLabel
            )
            try NotionCredentialStore.save(secret: trimmedSecret, config: config)
            self.notionConfig = config
            self.hideUnconfiguredNotionBanner = false
            self.notionStatus.phase = .idle
            rescheduleNotionSyncTimer()

            // 綁定完成後立即自動回填近 30 日每日專案明細
            await syncNotionNow(forceFullReconcile: true)
            return true
        } catch {
            notionStatus.phase = .error(message: error.localizedDescription)
            return false
        }
    }

    func syncNotionNow(forceFullReconcile: Bool = false) async {
        guard !isMockMode else { return }
        guard !notionStatus.isBusy else { return }
        guard let config = notionConfig,
              let stored = NotionCredentialStore.load(),
              !stored.secret.isEmpty else {
            notionStatus.phase = .unconfigured
            return
        }

        notionStatus.phase = .syncing(completed: 0, total: 0)

        do {
            let dailyRecords = await ProjectTokenService.shared.fetchDailyProjectRecords(days: 30)
            let result = try await NotionSyncService.shared.syncDailyRecords(
                records: dailyRecords,
                secret: stored.secret,
                config: config,
                forceFullReconcile: forceFullReconcile
            ) { [weak self] done, total in
                Task { @MainActor [weak self] in
                    self?.notionStatus.phase = .syncing(completed: done, total: total)
                }
            }
            notionStatus.phase = .idle
            notionStatus.lastSyncedAt = result.syncedAt
            notionStatus.lastSyncedRowCount = result.upsertedCount
            notionStatus.totalTrackedRows = result.totalTrackedRows
        } catch {
            notionStatus.phase = .error(message: error.localizedDescription)
        }
    }

    func updateNotionAutoSyncInterval(_ interval: NotionSyncInterval) {
        guard var config = notionConfig else { return }
        guard config.autoSyncInterval != interval else { return }
        config.autoSyncInterval = interval
        notionConfig = config
        NotionCredentialStore.updateConfigOnly(config)
        rescheduleNotionSyncTimer()
    }

    func updateNotionIncludeUnassigned(_ include: Bool) {
        guard var config = notionConfig else { return }
        guard config.includeUnassigned != include else { return }
        config.includeUnassigned = include
        notionConfig = config
        NotionCredentialStore.updateConfigOnly(config)
        Task { await syncNotionNow(forceFullReconcile: false) }
    }

    func updateNotionDistinguishDevice(_ distinguish: Bool, deviceLabel: String? = nil) {
        guard var config = notionConfig else { return }
        config.distinguishDevice = distinguish
        if let label = deviceLabel, !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            config.deviceLabel = NotionTargetParser.sanitizeSelectOption(label)
        } else if config.deviceLabel.isEmpty {
            config.deviceLabel = NotionTargetParser.defaultDeviceName()
        }
        notionConfig = config
        NotionCredentialStore.updateConfigOnly(config)
        Task { await syncNotionNow(forceFullReconcile: false) }
    }

    func disconnectNotion() {
        notionSyncTimer?.invalidate()
        notionSyncTimer = nil
        NotionCredentialStore.clearAll()
        notionConfig = nil
        notionStatus = NotionSyncStatus(phase: .unconfigured)
        Task { await NotionSyncService.shared.resetLedger() }
    }

    func openNotionDatabaseInBrowser() {
        let targetURLString: String
        if let urlStr = notionConfig?.databaseURL, !urlStr.isEmpty {
            targetURLString = urlStr
        } else if let dbId = notionConfig?.databaseId {
            let compact = dbId.replacingOccurrences(of: "-", with: "")
            targetURLString = "https://www.notion.so/\(compact)"
        } else {
            return
        }
        if let url = URL(string: targetURLString) {
            NSWorkspace.shared.open(url)
        }
    }

    private func syncNotionIfDue() async {
        guard !isMockMode,
              let config = notionConfig,
              config.autoSyncInterval != .manual,
              !notionStatus.isBusy else {
            return
        }
        let minSec = TimeInterval(max(config.autoSyncInterval.rawValue, 15) * 60)
        if let last = notionStatus.lastSyncedAt {
            let elapsed = Date().timeIntervalSince(last)
            let crossedDay = !Calendar.current.isDateInToday(last)
            if elapsed >= minSec || crossedDay {
                await syncNotionNow(forceFullReconcile: false)
            }
        } else {
            await syncNotionNow(forceFullReconcile: false)
        }
    }

    private func syncNotionIfDayRolledOver() async {
        guard !isMockMode,
              let config = notionConfig,
              config.autoSyncInterval != .manual,
              !notionStatus.isBusy,
              let last = notionStatus.lastSyncedAt else {
            return
        }
        if !Calendar.current.isDateInToday(last) {
            await syncNotionNow(forceFullReconcile: false)
        }
    }

    private func syncNotionOnWakeIfNeeded() async {
        guard !isMockMode,
              let config = notionConfig,
              config.autoSyncInterval != .manual,
              !notionStatus.isBusy else {
            return
        }
        if let last = notionStatus.lastSyncedAt {
            if Date().timeIntervalSince(last) >= 180 || !Calendar.current.isDateInToday(last) {
                await syncNotionNow(forceFullReconcile: false)
            }
        } else {
            await syncNotionNow(forceFullReconcile: false)
        }
    }
}
