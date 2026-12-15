import Foundation

enum CodexService {
    // MARK: - App-Server JSON-RPC 回應結構

    private struct RPCEnvelope<T: Decodable>: Decodable {
        let id: Int?
        let result: T?
    }

    private struct RateLimitsRPCResult: Decodable {
        let rateLimits: RPCRateLimitSnapshot?
        let rateLimitResetCredits: RPCResetCreditsSummary?
    }

    private struct RPCResetCreditsSummary: Decodable {
        let availableCount: Int?
    }

    private struct RPCRateLimitSnapshot: Decodable {
        let planType: String?
        let primary: RPCRateWindow?
        let secondary: RPCRateWindow?
        let credits: RPCCredits?
    }

    private struct RPCRateWindow: Decodable {
        let usedPercent: Double
        let windowDurationMins: Int?
        let resetsAt: Int64?
    }

    private struct RPCCredits: Decodable {
        let hasCredits: Bool?
        let unlimited: Bool?
        let balance: String?
    }

    private struct UsageRPCResult: Decodable {
        let summary: RPCUsageSummary?
        let dailyUsageBuckets: [RPCDailyBucket]?
    }

    private struct RPCUsageSummary: Decodable {
        let lifetimeTokens: Int64?
        let currentStreakDays: Int?
    }

    private struct RPCDailyBucket: Decodable {
        let startDate: String
        let tokens: Int64
    }

    // MARK: - 本地 Session JSONL 結構

    private struct LocalRolloutLine: Decodable {
        let type: String?
        let payload: LocalPayload?
    }

    private struct LocalPayload: Decodable {
        let type: String?
        let info: LocalTokenInfo?
        let rate_limits: LocalRateLimits?
    }

    private struct LocalTokenInfo: Decodable {
        let total_token_usage: LocalTotalUsage?
    }

    private struct LocalTotalUsage: Decodable {
        let input_tokens: Int64?
        let cached_input_tokens: Int64?
        let output_tokens: Int64?
        let reasoning_output_tokens: Int64?
        let total_tokens: Int64?
    }

    private struct LocalRateLimits: Decodable {
        let plan_type: String?
        let primary: LocalRateWindow?
        let secondary: LocalRateWindow?
        let credits: LocalCredits?
    }

    private struct LocalRateWindow: Decodable {
        let used_percent: Double?
        let window_minutes: Int?
        let resets_at: Int64?
    }

    private struct LocalCredits: Decodable {
        let has_credits: Bool?
        let unlimited: Bool?
        let balance: String?
    }

    // MARK: - 主查詢入口

    static func fetchSnapshot(now: Date = Date()) async throws -> CodexSnapshot {
        let localScan = scanRecentLocalSessions(now: now)

        do {
            let rpc = try await queryAppServer()
            let buckets = buildBucketsFromRPC(rpc.rateLimits?.rateLimits)
            let plan = (rpc.rateLimits?.rateLimits?.planType ?? localScan.latestFallbackLimits?.plan_type ?? "pro").uppercased()
            let creditsStr = rpc.rateLimits?.rateLimits?.credits?.balance ?? localScan.latestFallbackLimits?.credits?.balance
            let creditsVal = creditsStr.flatMap(Double.init)
            let unlimited = rpc.rateLimits?.rateLimits?.credits?.unlimited ?? false
            let resetCount = rpc.rateLimits?.rateLimitResetCredits?.availableCount ?? 0

            let mergedDaily = buildSevenDayTimeline(
                now: now,
                cloudBuckets: rpc.usage?.dailyUsageBuckets ?? [],
                localDailyTotals: localScan.dailyTotals
            )

            return CodexSnapshot(
                planType: plan,
                buckets: buckets.isEmpty ? buildBucketsFromLocal(localScan.latestFallbackLimits) : buckets,
                creditsBalance: creditsVal,
                creditsUnlimited: unlimited,
                resetCreditsAvailable: resetCount,
                dailyBuckets: mergedDaily,
                todaySessionStats: localScan.todayStats,
                lifetimeTokens: rpc.usage?.summary?.lifetimeTokens,
                streakDays: rpc.usage?.summary?.currentStreakDays,
                isFromOfflineCache: false,
                errorMessage: nil,
                updatedAt: Date()
            )
        } catch {
            // 若 app-server 因離線失敗，優雅降級至本地最新 session JSONL 快照
            let fallbackBuckets = buildBucketsFromLocal(localScan.latestFallbackLimits)
            if !fallbackBuckets.isEmpty {
                let plan = (localScan.latestFallbackLimits?.plan_type ?? "pro").uppercased()
                let creditsVal = localScan.latestFallbackLimits?.credits?.balance.flatMap(Double.init)
                let unlimited = localScan.latestFallbackLimits?.credits?.unlimited ?? false
                let mergedDaily = buildSevenDayTimeline(
                    now: now,
                    cloudBuckets: [],
                    localDailyTotals: localScan.dailyTotals
                )
                return CodexSnapshot(
                    planType: plan,
                    buckets: fallbackBuckets,
                    creditsBalance: creditsVal,
                    creditsUnlimited: unlimited,
                    resetCreditsAvailable: 0,
                    dailyBuckets: mergedDaily,
                    todaySessionStats: localScan.todayStats,
                    lifetimeTokens: nil,
                    streakDays: nil,
                    isFromOfflineCache: true,
                    errorMessage: nil,
                    updatedAt: Date()
                )
            }
            throw error
        }
    }

    /// 僅快速重掃本地 `~/.codex/sessions`（供檔案監聽器零網路開銷即時刷新今日 Token 與最新對話額度）
    static func refreshLocalStatsOnly(into existing: CodexSnapshot?, now: Date = Date()) -> CodexSnapshot? {
        guard var snap = existing else { return nil }
        let localScan = scanRecentLocalSessions(now: now)
        snap.todaySessionStats = localScan.todayStats

        // 更新今日柱狀圖（若本地今日累計大於雲端快取）
        let todayKey = Self.dayKeyFormatter.string(from: now)
        if let localToday = localScan.dailyTotals[todayKey] {
            snap.dailyBuckets = snap.dailyBuckets.map { item in
                if item.dateString == todayKey && localToday > item.tokens {
                    return DailyTokenBucket(
                        dateString: item.dateString,
                        shortDayLabel: item.shortDayLabel,
                        tokens: localToday
                    )
                }
                return item
            }
        }
        return snap
    }

    // MARK: - App-Server JSON-RPC 2.0 短連線查詢

    private static func queryAppServer() async throws -> (rateLimits: RateLimitsRPCResult?, usage: UsageRPCResult?) {
        guard let codexPath = CLIResolver.resolveBinary(named: "codex") else {
            throw CLIExecutionError.binaryNotFound("codex")
        }

        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: codexPath)
                process.arguments = ["app-server", "--stdio"]
                process.environment = CLIResolver.enrichedEnvironment(preferredExecutablePath: codexPath)
                process.currentDirectoryURL = URL(fileURLWithPath: CLIResolver.homeDirectory, isDirectory: true)

                let stdinPipe = Pipe()
                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                process.standardInput = stdinPipe
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe

                final class Gate: @unchecked Sendable {
                    private let lock = NSLock()
                    private var done = false
                    func claim() -> Bool {
                        lock.lock()
                        defer { lock.unlock() }
                        if done { return false }
                        done = true
                        return true
                    }
                }
                let gate = Gate()

                do {
                    try process.run()
                } catch {
                    if gate.claim() {
                        continuation.resume(throwing: error)
                    }
                    return
                }

                let timeoutWork = DispatchWorkItem {
                    if process.isRunning { process.terminate() }
                    if gate.claim() {
                        continuation.resume(throwing: CLIExecutionError.timedOut("codex"))
                    }
                }
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 9.0, execute: timeoutWork)

                func sendJSONLine(_ line: String) throws {
                    guard let data = (line + "\n").data(using: .utf8) else { return }
                    try stdinPipe.fileHandleForWriting.write(contentsOf: data)
                }

                let readerHandle = stdoutPipe.fileHandleForReading
                var buffer = Data()

                func readLine() -> Data? {
                    let newline = UInt8(ascii: "\n")
                    while true {
                        if let idx = buffer.firstIndex(of: newline) {
                            let lineData = buffer.subdata(in: 0..<idx)
                            buffer.removeSubrange(0...idx)
                            return lineData
                        }
                        let chunk = readerHandle.availableData
                        if chunk.isEmpty {
                            return nil
                        }
                        buffer.append(chunk)
                    }
                }

                do {
                    try sendJSONLine(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"clientInfo":{"name":"QuotaStats","version":"1.0.0"}}}"#)
                    _ = readLine() // 讀取 id:1 initialize 回應
                    try sendJSONLine(#"{"jsonrpc":"2.0","method":"initialized","params":{}}"#)
                    try sendJSONLine(#"{"jsonrpc":"2.0","id":2,"method":"account/rateLimits/read","params":{"excludeResetCreditDetails":true}}"#)
                    try sendJSONLine(#"{"jsonrpc":"2.0","id":3,"method":"account/usage/read","params":null}"#)

                    var rateResult: RateLimitsRPCResult?
                    var usageResult: UsageRPCResult?
                    let decoder = JSONDecoder()

                    var safetyLines = 0
                    while (rateResult == nil || usageResult == nil) && safetyLines < 24 {
                        safetyLines += 1
                        guard let lineData = readLine() else { break }
                        if let idProbe = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any],
                           let rid = idProbe["id"] as? Int {
                            if rid == 2 {
                                rateResult = try? decoder.decode(RPCEnvelope<RateLimitsRPCResult>.self, from: lineData).result
                            } else if rid == 3 {
                                usageResult = try? decoder.decode(RPCEnvelope<UsageRPCResult>.self, from: lineData).result
                            }
                        }
                    }

                    try? stdinPipe.fileHandleForWriting.close()
                    if process.isRunning { process.terminate() }
                    timeoutWork.cancel()

                    guard gate.claim() else { return }
                    if rateResult == nil && usageResult == nil {
                        let errStr = String(data: stderrPipe.fileHandleForReading.availableData, encoding: .utf8) ?? ""
                        continuation.resume(
                            throwing: CLIExecutionError.invalidOutput(
                                errStr.isEmpty ? "Codex 未回傳額度資訊，請執行 codex login 確認登入狀態" : errStr
                            )
                        )
                    } else {
                        continuation.resume(returning: (rateResult, usageResult))
                    }
                } catch {
                    if process.isRunning { process.terminate() }
                    timeoutWork.cancel()
                    if gate.claim() {
                        continuation.resume(throwing: error)
                    }
                }
            }
        }
    }

    // MARK: - 轉換視窗桶

    private static func buildBucketsFromRPC(_ snap: RPCRateLimitSnapshot?) -> [QuotaWindowBucket] {
        guard let snap else { return [] }
        var list: [QuotaWindowBucket] = []
        if let p = snap.primary {
            list.append(makeWindowBucket(id: "codex-primary", usedPercent: p.usedPercent, durationMins: p.windowDurationMins, resetsAt: p.resetsAt))
        }
        if let s = snap.secondary {
            list.append(makeWindowBucket(id: "codex-secondary", usedPercent: s.usedPercent, durationMins: s.windowDurationMins, resetsAt: s.resetsAt))
        }
        return list.sorted { $0.windowDurationSeconds < $1.windowDurationSeconds }
    }

    private static func buildBucketsFromLocal(_ snap: LocalRateLimits?) -> [QuotaWindowBucket] {
        guard let snap else { return [] }
        var list: [QuotaWindowBucket] = []
        if let p = snap.primary, let used = p.used_percent {
            list.append(makeWindowBucket(id: "codex-primary", usedPercent: used, durationMins: p.window_minutes, resetsAt: p.resets_at))
        }
        if let s = snap.secondary, let used = s.used_percent {
            list.append(makeWindowBucket(id: "codex-secondary", usedPercent: used, durationMins: s.window_minutes, resetsAt: s.resets_at))
        }
        return list.sorted { $0.windowDurationSeconds < $1.windowDurationSeconds }
    }

    private static func makeWindowBucket(id: String, usedPercent: Double, durationMins: Int?, resetsAt: Int64?) -> QuotaWindowBucket {
        let mins = durationMins ?? 10080
        let durationSec = TimeInterval(mins * 60)
        let remFrac = min(max((100.0 - usedPercent) / 100.0, 0.0), 1.0)
        let resetDate = resetsAt.map { Date(timeIntervalSince1970: TimeInterval($0)) }

        let (label, short): (String, String)
        if mins <= 360 {
            let hrs = max(mins / 60, 1)
            label = "\(hrs) 小時限額"
            short = "\(hrs)h"
        } else if mins >= 9000 {
            label = "每週限額"
            short = "7d"
        } else {
            let hrs = max(mins / 60, 1)
            label = "\(hrs) 小時限額"
            short = "\(hrs)h"
        }

        return QuotaWindowBucket(
            id: id,
            label: label,
            shortLabel: short,
            remainingFraction: remFrac,
            windowDurationSeconds: durationSec,
            resetDate: resetDate
        )
    }

    // MARK: - 本地 Session 尾端掃描（極低記憶體佔用）

    private struct LocalScanResult {
        var todayStats: LocalSessionTokenStats
        var dailyTotals: [String: Int64]
        var latestFallbackLimits: LocalRateLimits?
    }

    private static let dayKeyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static let shortDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "MM/dd"
        return f
    }()

    private static func scanRecentLocalSessions(now: Date) -> LocalScanResult {
        let sessionsRoot = URL(fileURLWithPath: CLIResolver.homeDirectory)
            .appendingPathComponent(".codex/sessions", isDirectory: true)
        let fm = FileManager.default
        let cal = Calendar.current
        let todayKey = dayKeyFormatter.string(from: now)

        var todayStats = LocalSessionTokenStats()
        var dailyTotals: [String: Int64] = [:]
        var newestFileDate: Date = .distantPast
        var latestLimits: LocalRateLimits?
        let decoder = JSONDecoder()

        for offset in 0..<7 {
            guard let date = cal.date(byAdding: .day, value: -offset, to: now) else { continue }
            let comps = cal.dateComponents([.year, .month, .day], from: date)
            guard let y = comps.year, let m = comps.month, let d = comps.day else { continue }
            let dayFolder = sessionsRoot
                .appendingPathComponent(String(format: "%04d", y), isDirectory: true)
                .appendingPathComponent(String(format: "%02d", m), isDirectory: true)
                .appendingPathComponent(String(format: "%02d", d), isDirectory: true)

            guard let files = try? fm.contentsOfDirectory(
                at: dayFolder,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            let dayKey = dayKeyFormatter.string(from: date)
            var daySum: Int64 = 0

            for fileURL in files where fileURL.pathExtension == "jsonl" {
                guard let lastTokenLine = extractLastTokenCountLine(from: fileURL),
                      let lineData = lastTokenLine.data(using: .utf8),
                      let parsed = try? decoder.decode(LocalRolloutLine.self, from: lineData),
                      let payload = parsed.payload else {
                    continue
                }

                if let usage = payload.info?.total_token_usage {
                    let total = usage.total_tokens ?? 0
                    daySum += total
                    if dayKey == todayKey {
                        todayStats.inputTokens += usage.input_tokens ?? 0
                        todayStats.cachedInputTokens += usage.cached_input_tokens ?? 0
                        todayStats.outputTokens += usage.output_tokens ?? 0
                        todayStats.reasoningTokens += usage.reasoning_output_tokens ?? 0
                        todayStats.totalTokens += total
                        todayStats.sessionCount += 1
                    }
                }

                let modDate = (try? fileURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? date
                if modDate >= newestFileDate, let rl = payload.rate_limits, rl.primary != nil {
                    newestFileDate = modDate
                    latestLimits = rl
                }
            }

            if daySum > 0 {
                dailyTotals[dayKey] = daySum
            }
        }

        return LocalScanResult(
            todayStats: todayStats,
            dailyTotals: dailyTotals,
            latestFallbackLimits: latestLimits
        )
    }

    private static func extractLastTokenCountLine(from url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        guard let fileSize = try? handle.seekToEnd(), fileSize > 0 else { return nil }
        let chunkSize: UInt64 = min(fileSize, 196_608) // 僅讀尾端 192KB，極速零負擔
        try? handle.seek(toOffset: fileSize - chunkSize)
        guard let data = try? handle.readToEnd(),
              let text = String(data: data, encoding: .utf8) else { return nil }

        let lines = text.split(whereSeparator: \.isNewline)
        for line in lines.reversed() where line.contains("\"token_count\"") {
            return String(line)
        }
        return nil
    }

    private static func buildSevenDayTimeline(
        now: Date,
        cloudBuckets: [RPCDailyBucket],
        localDailyTotals: [String: Int64]
    ) -> [DailyTokenBucket] {
        var cloudMap: [String: Int64] = [:]
        for item in cloudBuckets {
            cloudMap[item.startDate] = max(cloudMap[item.startDate] ?? 0, item.tokens)
        }

        let cal = Calendar.current
        var result: [DailyTokenBucket] = []
        for offset in stride(from: 6, through: 0, by: -1) {
            guard let date = cal.date(byAdding: .day, value: -offset, to: now) else { continue }
            let key = dayKeyFormatter.string(from: date)
            let label = offset == 0 ? "今日" : shortDayFormatter.string(from: date)
            let tokens = max(cloudMap[key] ?? 0, localDailyTotals[key] ?? 0)
            result.append(DailyTokenBucket(dateString: key, shortDayLabel: label, tokens: tokens))
        }
        return result
    }
}
