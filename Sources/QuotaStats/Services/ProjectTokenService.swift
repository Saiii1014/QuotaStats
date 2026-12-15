import Foundation
import SQLite3

actor ProjectTokenService {
    static let shared = ProjectTokenService()

    // MARK: - 增量快取結構

    private struct FileFingerprint: Equatable {
        let modTime: TimeInterval
        let fileSize: UInt64
    }

    private struct CodexCachedSession {
        let fingerprint: FileFingerprint
        let rawCwd: String?
        let inputTokens: Int64
        let cachedTokens: Int64
        let outputTokens: Int64
        let totalTokens: Int64
        let activeDate: Date
    }

    private struct AgyTurnBucket {
        let dayKey: String // YYYY-MM-DD
        let date: Date
        var inputTokens: Int64 // 總輸入（uncached + cache_read）
        var cachedTokens: Int64
        var outputTokens: Int64
        var latestTurnAt: Date
    }

    private struct AgyCachedConversation {
        let fingerprint: FileFingerprint
        let inferredScratchOrPath: String?
        let dayBuckets: [String: AgyTurnBucket]
        let latestActive: Date
    }

    private struct NormalizedProjectIdentity {
        let id: String
        let name: String
        let displayPath: String?
        let fullPath: String?
        let isUnassigned: Bool
    }

    private var codexCache: [String: CodexCachedSession] = [:]
    private var agyCache: [String: AgyCachedConversation] = [:]
    private var normalizedPathCache: [String: NormalizedProjectIdentity] = [:]

    // MARK: - JSON 輕量解碼模型

    private struct CodexMetaEnvelope: Decodable {
        let type: String?
        let payload: CodexMetaPayload?
    }

    private struct CodexMetaPayload: Decodable {
        let cwd: String?
        let runtime_workspace_roots: [String]?
    }

    private struct CodexTokenEnvelope: Decodable {
        let payload: CodexTokenPayload?
    }

    private struct CodexTokenPayload: Decodable {
        let info: CodexTokenInfo?
    }

    private struct CodexTokenInfo: Decodable {
        let total_token_usage: CodexTotalUsage?
    }

    private struct CodexTotalUsage: Decodable {
        let input_tokens: Int64?
        let cached_input_tokens: Int64?
        let output_tokens: Int64?
        let total_tokens: Int64?
    }

    private struct AgyPlannerLine: Decodable {
        let type: String?
        let created_at: String?
        let input_tokens: Int64?
        let cache_read_tokens: Int64?
        let output_tokens: Int64?
    }

    // MARK: - 公開統計入口

    func fetchProjectUsage(now: Date = Date()) -> ProjectUsageSnapshot {
        let cal = Calendar.current
        let startOfToday = cal.startOfDay(for: now)
        let startOf7d = cal.date(byAdding: .day, value: -6, to: startOfToday) ?? startOfToday
        let startOf30d = cal.date(byAdding: .day, value: -29, to: startOfToday) ?? startOfToday

        var todayMap: [String: ProjectTokenRecord] = [:]
        var sevenMap: [String: ProjectTokenRecord] = [:]
        var thirtyMap: [String: ProjectTokenRecord] = [:]

        // 1. 彙整近 30 日 Codex 本地 Sessions
        scanCodexProjects(
            now: now,
            startOfToday: startOfToday,
            startOf7d: startOf7d,
            todayMap: &todayMap,
            sevenMap: &sevenMap,
            thirtyMap: &thirtyMap
        )

        // 2. 彙整近 30 日 Antigravity (IDE + CLI) 對話 Transcripts
        scanAntigravityProjects(
            now: now,
            startOfToday: startOfToday,
            startOf7d: startOf7d,
            startOf30d: startOf30d,
            todayMap: &todayMap,
            sevenMap: &sevenMap,
            thirtyMap: &thirtyMap
        )

        return ProjectUsageSnapshot(
            todayRecords: Array(todayMap.values),
            sevenDayRecords: Array(sevenMap.values),
            thirtyDayRecords: Array(thirtyMap.values),
            updatedAt: Date()
        )
    }

    /// 供 Notion「每日 × 專案」明細帳同步使用：回傳近 N 日內每一天各專案的獨立單日 Token 紀錄
    func fetchDailyProjectRecords(days: Int = 30, now: Date = Date()) -> [DailyProjectTokenRecord] {
        let clampedDays = max(min(days, 60), 1)
        let cal = Calendar.current
        let startOfToday = cal.startOfDay(for: now)
        let startOfWindow = cal.date(byAdding: .day, value: -(clampedDays - 1), to: startOfToday) ?? startOfToday

        var dailyMap: [String: DailyProjectTokenRecord] = [:]

        // 1. 掃描近 N 日 Codex 本地按日資料夾 Sessions
        let home = CLIResolver.homeDirectory
        let sessionsRoot = URL(fileURLWithPath: home).appendingPathComponent(".codex/sessions", isDirectory: true)
        let fm = FileManager.default
        let decoder = JSONDecoder()

        for offset in 0..<clampedDays {
            guard let dayDate = cal.date(byAdding: .day, value: -offset, to: startOfToday) else { continue }
            let dayKey = Self.dayFormatter.string(from: dayDate)
            let comps = cal.dateComponents([.year, .month, .day], from: dayDate)
            guard let y = comps.year, let m = comps.month, let d = comps.day else { continue }

            let folder = sessionsRoot
                .appendingPathComponent(String(format: "%04d", y), isDirectory: true)
                .appendingPathComponent(String(format: "%02d", m), isDirectory: true)
                .appendingPathComponent(String(format: "%02d", d), isDirectory: true)

            guard let files = try? fm.contentsOfDirectory(
                at: folder,
                includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            for fileURL in files where fileURL.pathExtension == "jsonl" {
                let pathKey = fileURL.path
                let resValues = try? fileURL.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
                let modDate = resValues?.contentModificationDate ?? dayDate
                let size = UInt64(resValues?.fileSize ?? 0)
                guard size > 0 else { continue }
                let fp = FileFingerprint(modTime: modDate.timeIntervalSince1970, fileSize: size)

                let parsed: CodexCachedSession
                if let hit = codexCache[pathKey], hit.fingerprint == fp {
                    parsed = hit
                } else if let fresh = parseCodexFile(at: fileURL, fingerprint: fp, fallbackDate: modDate, decoder: decoder) {
                    codexCache[pathKey] = fresh
                    parsed = fresh
                } else {
                    continue
                }

                guard parsed.totalTokens > 0 else { continue }
                let identity = resolveIdentity(for: parsed.rawCwd)
                let mapKey = "\(dayKey)|\(identity.id)"
                var rec = dailyMap[mapKey] ?? makeEmptyDailyRecord(dayKey: dayKey, from: identity, activeAt: parsed.activeDate)
                rec.codexTokens += parsed.totalTokens
                rec.codexInputTokens += parsed.inputTokens
                rec.codexCachedTokens += parsed.cachedTokens
                rec.codexOutputTokens += parsed.outputTokens
                rec.codexSessions += 1
                if parsed.activeDate > rec.lastActiveAt {
                    rec.lastActiveAt = parsed.activeDate
                }
                dailyMap[mapKey] = rec
            }
        }

        // 2. 掃描近 N 日 Antigravity (IDE + CLI) 對話 Transcripts（已按日切桶）
        let roots = [
            "\(home)/.gemini/antigravity",
            "\(home)/.gemini/antigravity-cli"
        ]
        let cutoffFileDate = startOfWindow.addingTimeInterval(-86400 * 2)

        for rootPath in roots where fm.fileExists(atPath: rootPath) {
            let dbURL = URL(fileURLWithPath: rootPath).appendingPathComponent("conversation_summaries.db")
            let workspaceLookup = loadWorkspaceMapFromSQLite(dbURL: dbURL)

            let brainDir = URL(fileURLWithPath: rootPath).appendingPathComponent("brain", isDirectory: true)
            guard let convDirs = try? fm.contentsOfDirectory(
                at: brainDir,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else { continue }

            for convURL in convDirs {
                let convID = convURL.lastPathComponent
                let transcriptURL = convURL.appendingPathComponent(".system_generated/logs/transcript.jsonl")
                guard fm.fileExists(atPath: transcriptURL.path) else { continue }

                let resValues = try? transcriptURL.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
                let modDate = resValues?.contentModificationDate ?? .distantPast
                guard modDate >= cutoffFileDate else { continue }
                let size = UInt64(resValues?.fileSize ?? 0)
                guard size > 0 else { continue }

                let fp = FileFingerprint(modTime: modDate.timeIntervalSince1970, fileSize: size)
                let cacheKey = transcriptURL.path

                let parsed: AgyCachedConversation
                if let hit = agyCache[cacheKey], hit.fingerprint == fp {
                    parsed = hit
                } else if let fresh = parseAgyTranscript(at: transcriptURL, fingerprint: fp, fallbackDate: modDate, decoder: decoder) {
                    agyCache[cacheKey] = fresh
                    parsed = fresh
                } else {
                    continue
                }

                guard !parsed.dayBuckets.isEmpty else { continue }
                let explicitWorkspace = workspaceLookup[convID]
                let rawPath = (explicitWorkspace?.isEmpty == false) ? explicitWorkspace : parsed.inferredScratchOrPath
                let identity = resolveIdentity(for: rawPath)

                for bucket in parsed.dayBuckets.values where bucket.date >= startOfWindow {
                    let bucketTotal = bucket.inputTokens + bucket.outputTokens
                    guard bucketTotal > 0 else { continue }

                    let mapKey = "\(bucket.dayKey)|\(identity.id)"
                    var rec = dailyMap[mapKey] ?? makeEmptyDailyRecord(dayKey: bucket.dayKey, from: identity, activeAt: bucket.latestTurnAt)
                    rec.agyTokens += bucketTotal
                    rec.agyInputTokens += bucket.inputTokens
                    rec.agyCachedTokens += bucket.cachedTokens
                    rec.agyOutputTokens += bucket.outputTokens
                    rec.agySessions += 1
                    if bucket.latestTurnAt > rec.lastActiveAt {
                        rec.lastActiveAt = bucket.latestTurnAt
                    }
                    dailyMap[mapKey] = rec
                }
            }
        }

        return dailyMap.values
            .filter { $0.totalTokens > 0 }
            .sorted { lhs, rhs in
                if lhs.dateString != rhs.dateString {
                    return lhs.dateString > rhs.dateString
                }
                if lhs.totalTokens != rhs.totalTokens {
                    return lhs.totalTokens > rhs.totalTokens
                }
                return lhs.projectName.localizedStandardCompare(rhs.projectName) == .orderedAscending
            }
    }

    // MARK: - 1. Codex 專案掃描

    private func scanCodexProjects(
        now: Date,
        startOfToday: Date,
        startOf7d: Date,
        todayMap: inout [String: ProjectTokenRecord],
        sevenMap: inout [String: ProjectTokenRecord],
        thirtyMap: inout [String: ProjectTokenRecord]
    ) {
        let home = CLIResolver.homeDirectory
        let sessionsRoot = URL(fileURLWithPath: home).appendingPathComponent(".codex/sessions", isDirectory: true)
        let fm = FileManager.default
        let cal = Calendar.current
        let decoder = JSONDecoder()

        for offset in 0..<30 {
            guard let dayDate = cal.date(byAdding: .day, value: -offset, to: startOfToday) else { continue }
            let comps = cal.dateComponents([.year, .month, .day], from: dayDate)
            guard let y = comps.year, let m = comps.month, let d = comps.day else { continue }

            let folder = sessionsRoot
                .appendingPathComponent(String(format: "%04d", y), isDirectory: true)
                .appendingPathComponent(String(format: "%02d", m), isDirectory: true)
                .appendingPathComponent(String(format: "%02d", d), isDirectory: true)

            guard let files = try? fm.contentsOfDirectory(
                at: folder,
                includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            for fileURL in files where fileURL.pathExtension == "jsonl" {
                let pathKey = fileURL.path
                let resValues = try? fileURL.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
                let modDate = resValues?.contentModificationDate ?? dayDate
                let size = UInt64(resValues?.fileSize ?? 0)
                guard size > 0 else { continue }
                let fp = FileFingerprint(modTime: modDate.timeIntervalSince1970, fileSize: size)

                let parsed: CodexCachedSession
                if let hit = codexCache[pathKey], hit.fingerprint == fp {
                    parsed = hit
                } else if let fresh = parseCodexFile(at: fileURL, fingerprint: fp, fallbackDate: modDate, decoder: decoder) {
                    codexCache[pathKey] = fresh
                    parsed = fresh
                } else {
                    continue
                }

                guard parsed.totalTokens > 0 else { continue }
                let identity = resolveIdentity(for: parsed.rawCwd)

                accumulateCodex(parsed, identity: identity, into: &thirtyMap)
                if dayDate >= startOf7d {
                    accumulateCodex(parsed, identity: identity, into: &sevenMap)
                }
                if dayDate >= startOfToday {
                    accumulateCodex(parsed, identity: identity, into: &todayMap)
                }
            }
        }
    }

    private func parseCodexFile(
        at url: URL,
        fingerprint: FileFingerprint,
        fallbackDate: Date,
        decoder: JSONDecoder
    ) -> CodexCachedSession? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        // 1. 讀取檔頭 96KB 提取 session_meta / turn_context 的 cwd（並附帶超長行字串提取備援）
        var detectedCwd: String?
        if let headData = try? handle.read(upToCount: 98_304),
           let headText = String(data: headData, encoding: .utf8) {
            for line in headText.split(whereSeparator: \.isNewline).prefix(12) {
                if (line.contains("\"cwd\"") || line.contains("\"runtime_workspace_roots\"")),
                   let lineData = String(line).data(using: .utf8),
                   let env = try? decoder.decode(CodexMetaEnvelope.self, from: lineData) {
                    if let firstRoot = env.payload?.runtime_workspace_roots?.first, !firstRoot.isEmpty {
                        detectedCwd = firstRoot
                        break
                    }
                    if let cwd = env.payload?.cwd, !cwd.isEmpty {
                        detectedCwd = cwd
                        break
                    }
                }
            }
            if detectedCwd == nil {
                detectedCwd = extractJSONStringValue(forKey: "cwd", in: headText, decoder: decoder)
            }
        }

        // 2. 讀取檔尾 192KB 提取最後一筆 token_count（若檔頭未取到 cwd 亦可從尾部 turn_context 補齊）
        guard let endOffset = try? handle.seekToEnd(), endOffset > 0 else { return nil }
        let tailLen = min(endOffset, 196_608)
        try? handle.seek(toOffset: endOffset - tailLen)
        guard let tailData = try? handle.readToEnd(),
              let tailText = String(data: tailData, encoding: .utf8) else {
            return nil
        }

        if detectedCwd == nil {
            detectedCwd = extractJSONStringValue(forKey: "cwd", in: tailText, decoder: decoder)
        }

        for line in tailText.split(whereSeparator: \.isNewline).reversed() where line.contains("\"token_count\"") {
            guard let lineData = String(line).data(using: .utf8),
                  let env = try? decoder.decode(CodexTokenEnvelope.self, from: lineData),
                  let usage = env.payload?.info?.total_token_usage else {
                continue
            }
            let input = usage.input_tokens ?? 0
            let cached = usage.cached_input_tokens ?? 0
            let output = usage.output_tokens ?? 0
            let total = usage.total_tokens ?? (input + output)
            return CodexCachedSession(
                fingerprint: fingerprint,
                rawCwd: detectedCwd,
                inputTokens: input,
                cachedTokens: cached,
                outputTokens: output,
                totalTokens: total,
                activeDate: fallbackDate
            )
        }
        return nil
    }

    /// 當單行 JSON 因超長 system prompt 被截斷時，安全精確地解碼 `"key":"..."` 字串值
    private func extractJSONStringValue(forKey key: String, in text: String, decoder: JSONDecoder) -> String? {
        let needle = "\"\(key)\":\""
        guard let keyRange = text.range(of: needle) else { return nil }
        let startQuote = text.index(before: keyRange.upperBound)
        var idx = keyRange.upperBound
        var escaped = false
        while idx < text.endIndex {
            let ch = text[idx]
            if escaped {
                escaped = false
            } else if ch == "\\" {
                escaped = true
            } else if ch == "\"" {
                let literalSlice = String(text[startQuote...idx])
                if let data = literalSlice.data(using: .utf8),
                   let decoded = try? decoder.decode(String.self, from: data),
                   !decoded.isEmpty {
                    return decoded
                }
                break
            }
            idx = text.index(after: idx)
        }
        return nil
    }

    private func accumulateCodex(
        _ item: CodexCachedSession,
        identity: NormalizedProjectIdentity,
        into map: inout [String: ProjectTokenRecord]
    ) {
        var rec = map[identity.id] ?? makeEmptyRecord(from: identity, activeAt: item.activeDate)
        rec.codexTokens += item.totalTokens
        rec.codexInputTokens += item.inputTokens
        rec.codexCachedTokens += item.cachedTokens
        rec.codexOutputTokens += item.outputTokens
        rec.codexSessions += 1
        if item.activeDate > rec.lastActiveAt {
            rec.lastActiveAt = item.activeDate
        }
        map[identity.id] = rec
    }

    // MARK: - 2. Antigravity (IDE + CLI) 專案掃描

    private func scanAntigravityProjects(
        now: Date,
        startOfToday: Date,
        startOf7d: Date,
        startOf30d: Date,
        todayMap: inout [String: ProjectTokenRecord],
        sevenMap: inout [String: ProjectTokenRecord],
        thirtyMap: inout [String: ProjectTokenRecord]
    ) {
        let home = CLIResolver.homeDirectory
        let roots = [
            "\(home)/.gemini/antigravity",
            "\(home)/.gemini/antigravity-cli"
        ]
        let fm = FileManager.default
        let cutoffFileDate = startOf30d.addingTimeInterval(-86400 * 2)
        let decoder = JSONDecoder()

        for rootPath in roots where fm.fileExists(atPath: rootPath) {
            let dbURL = URL(fileURLWithPath: rootPath).appendingPathComponent("conversation_summaries.db")
            let workspaceLookup = loadWorkspaceMapFromSQLite(dbURL: dbURL)

            let brainDir = URL(fileURLWithPath: rootPath).appendingPathComponent("brain", isDirectory: true)
            guard let convDirs = try? fm.contentsOfDirectory(
                at: brainDir,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else { continue }

            for convURL in convDirs {
                let convID = convURL.lastPathComponent
                let transcriptURL = convURL
                    .appendingPathComponent(".system_generated/logs/transcript.jsonl")
                guard fm.fileExists(atPath: transcriptURL.path) else { continue }

                let resValues = try? transcriptURL.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
                let modDate = resValues?.contentModificationDate ?? .distantPast
                guard modDate >= cutoffFileDate else { continue }
                let size = UInt64(resValues?.fileSize ?? 0)
                guard size > 0 else { continue }

                let fp = FileFingerprint(modTime: modDate.timeIntervalSince1970, fileSize: size)
                let cacheKey = transcriptURL.path

                let parsed: AgyCachedConversation
                if let hit = agyCache[cacheKey], hit.fingerprint == fp {
                    parsed = hit
                } else if let fresh = parseAgyTranscript(at: transcriptURL, fingerprint: fp, fallbackDate: modDate, decoder: decoder) {
                    agyCache[cacheKey] = fresh
                    parsed = fresh
                } else {
                    continue
                }

                guard !parsed.dayBuckets.isEmpty else { continue }
                let explicitWorkspace = workspaceLookup[convID]
                let rawPath = (explicitWorkspace?.isEmpty == false) ? explicitWorkspace : parsed.inferredScratchOrPath
                let identity = resolveIdentity(for: rawPath)

                var countedThirty = false
                var countedSeven = false
                var countedToday = false

                for bucket in parsed.dayBuckets.values {
                    let bucketTotal = bucket.inputTokens + bucket.outputTokens
                    guard bucketTotal > 0 else { continue }

                    if bucket.date >= startOf30d {
                        accumulateAgy(bucket, latestActive: parsed.latestActive, identity: identity, countSession: !countedThirty, into: &thirtyMap)
                        countedThirty = true
                    }
                    if bucket.date >= startOf7d {
                        accumulateAgy(bucket, latestActive: parsed.latestActive, identity: identity, countSession: !countedSeven, into: &sevenMap)
                        countedSeven = true
                    }
                    if bucket.date >= startOfToday {
                        accumulateAgy(bucket, latestActive: parsed.latestActive, identity: identity, countSession: !countedToday, into: &todayMap)
                        countedToday = true
                    }
                }
            }
        }
    }

    private func loadWorkspaceMapFromSQLite(dbURL: URL) -> [String: String] {
        guard FileManager.default.fileExists(atPath: dbURL.path) else { return [:] }
        // 使用唯讀 immutable URI 開啟，零鎖定且不影響正在執行寫入的 IDE
        let uriString = "file:\(dbURL.path)?immutable=1"
        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_NOMUTEX
        guard sqlite3_open_v2(uriString, &db, flags, nil) == SQLITE_OK, let db else {
            if let db { sqlite3_close(db) }
            return [:]
        }
        defer { sqlite3_close(db) }

        let sql = "SELECT conversation_id, workspace_uris FROM conversation_summaries WHERE workspace_uris != '';"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return [:]
        }
        defer { sqlite3_finalize(stmt) }

        var map: [String: String] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let cidPtr = sqlite3_column_text(stmt, 0),
                  let uriPtr = sqlite3_column_text(stmt, 1) else {
                continue
            }
            let cid = String(cString: cidPtr)
            let rawUris = String(cString: uriPtr)
            if let extracted = extractFirstPathFromWorkspaceURIs(rawUris) {
                map[cid] = extracted
            }
        }
        return map
    }

    private func extractFirstPathFromWorkspaceURIs(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        var candidate = trimmed
        if trimmed.hasPrefix("["),
           let data = trimmed.data(using: .utf8),
           let arr = try? JSONDecoder().decode([String].self, from: data),
           let first = arr.first {
            candidate = first
        } else if let comma = trimmed.firstIndex(of: ",") {
            candidate = String(trimmed[..<comma]).trimmingCharacters(in: CharacterSet(charactersIn: "[]\" "))
        }

        if candidate.hasPrefix("file://"), let url = URL(string: candidate) {
            return url.path
        } else if candidate.hasPrefix("file://") {
            let stripped = String(candidate.dropFirst("file://".count))
            return stripped.removingPercentEncoding ?? stripped
        }
        return candidate.isEmpty ? nil : candidate
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private func parseAgyTranscript(
        at url: URL,
        fingerprint: FileFingerprint,
        fallbackDate: Date,
        decoder: JSONDecoder
    ) -> AgyCachedConversation? {
        guard let data = try? Data(contentsOf: url, options: [.mappedIfSafe]),
              let content = String(data: data, encoding: .utf8) else {
            return nil
        }

        let isoFractional = ISO8601DateFormatter()
        isoFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoStandard = ISO8601DateFormatter()
        isoStandard.formatOptions = [.withInternetDateTime]

        var buckets: [String: AgyTurnBucket] = [:]
        var latestDate: Date = .distantPast
        var inferredPath: String?
        let scratchMarker = "/.gemini/antigravity/scratch/"

        for line in content.split(whereSeparator: \.isNewline) {
            // 若尚未推論出專案路徑，順手偵測對話中操作的 scratch/<Project> 合法目錄（排除 Markdown 反引號與標點字元）
            if inferredPath == nil, let range = line.range(of: scratchMarker) {
                let after = line[range.upperBound...]
                let delimiters: Set<Character> = ["/", "\"", "\\", " ", "'", "`", "<", ">", "(", ")", "[", "]", "{", "}", ",", ";", ":", "*", "?", "|"]
                let slug = String(after.prefix { !delimiters.contains($0) })
                if slug.count >= 2,
                   let first = slug.first,
                   (first.isLetter || first.isNumber),
                   slug != ".." {
                    let candidatePath = "\(CLIResolver.homeDirectory)/.gemini/antigravity/scratch/\(slug)"
                    if FileManager.default.fileExists(atPath: candidatePath) {
                        inferredPath = candidatePath
                    }
                }
            }

            guard line.contains("\"PLANNER_RESPONSE\""),
                  let lineData = String(line).data(using: .utf8),
                  let parsed = try? decoder.decode(AgyPlannerLine.self, from: lineData),
                  parsed.type == "PLANNER_RESPONSE" else {
                continue
            }

            let uncachedIn = parsed.input_tokens ?? 0
            let cacheRead = parsed.cache_read_tokens ?? 0
            let outTok = parsed.output_tokens ?? 0
            let totalIn = uncachedIn + cacheRead
            guard totalIn + outTok > 0 else { continue }

            let turnDate: Date
            if let ts = parsed.created_at,
               let d = isoFractional.date(from: ts) ?? isoStandard.date(from: ts) {
                turnDate = d
            } else {
                turnDate = fallbackDate
            }

            if turnDate > latestDate {
                latestDate = turnDate
            }

            let dayStart = Calendar.current.startOfDay(for: turnDate)
            let dayKey = Self.dayFormatter.string(from: dayStart)

            var existing = buckets[dayKey] ?? AgyTurnBucket(
                dayKey: dayKey,
                date: dayStart,
                inputTokens: 0,
                cachedTokens: 0,
                outputTokens: 0,
                latestTurnAt: turnDate
            )
            existing.inputTokens += totalIn
            existing.cachedTokens += cacheRead
            existing.outputTokens += outTok
            if turnDate > existing.latestTurnAt {
                existing.latestTurnAt = turnDate
            }
            buckets[dayKey] = existing
        }

        if latestDate == .distantPast {
            latestDate = fallbackDate
        }

        return AgyCachedConversation(
            fingerprint: fingerprint,
            inferredScratchOrPath: inferredPath,
            dayBuckets: buckets,
            latestActive: latestDate
        )
    }

    private func accumulateAgy(
        _ bucket: AgyTurnBucket,
        latestActive: Date,
        identity: NormalizedProjectIdentity,
        countSession: Bool,
        into map: inout [String: ProjectTokenRecord]
    ) {
        var rec = map[identity.id] ?? makeEmptyRecord(from: identity, activeAt: latestActive)
        let total = bucket.inputTokens + bucket.outputTokens
        rec.agyTokens += total
        rec.agyInputTokens += bucket.inputTokens
        rec.agyCachedTokens += bucket.cachedTokens
        rec.agyOutputTokens += bucket.outputTokens
        if countSession {
            rec.agySessions += 1
        }
        if latestActive > rec.lastActiveAt {
            rec.lastActiveAt = latestActive
        }
        map[identity.id] = rec
    }

    // MARK: - 3. 專案路徑智慧歸戶（Git / Package Root 正規化）

    private func resolveIdentity(for rawPath: String?) -> NormalizedProjectIdentity {
        guard let rawPath else {
            return unassignedIdentity
        }
        let cleaned = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            return unassignedIdentity
        }

        if let cached = normalizedPathCache[cleaned] {
            return cached
        }

        let identity = computeIdentity(for: cleaned)
        normalizedPathCache[cleaned] = identity
        return identity
    }

    private var unassignedIdentity: NormalizedProjectIdentity {
        NormalizedProjectIdentity(
            id: "__unassigned__",
            name: "全域對話",
            displayPath: "未綁定特定專案目錄",
            fullPath: nil,
            isUnassigned: true
        )
    }

    private func computeIdentity(for path: String) -> NormalizedProjectIdentity {
        let home = CLIResolver.homeDirectory
        let rawStdPath = (path as NSString).standardizingPath
        // 解析軟連結（例如從 scratch 搬移至正式工作區的專案），確保歷史對話與新對話自動合併歸戶
        let resolvedSymlinkPath = URL(fileURLWithPath: rawStdPath).resolvingSymlinksInPath().path
        let stdPath = FileManager.default.fileExists(atPath: resolvedSymlinkPath) ? resolvedSymlinkPath : rawStdPath

        // 排除家目錄本身或系統暫存根目錄，避免把整個帳號誤當單一專案
        if stdPath == "/" || stdPath == home || stdPath == "/tmp" || stdPath == "/private/tmp" || stdPath == "/var/empty" || stdPath.hasPrefix("/var/folders/") || stdPath.hasPrefix("/private/var/folders/") {
            return unassignedIdentity
        }

        // 特例 1：~/.gemini/antigravity/scratch/<ProjectSlug>(/...)
        let scratchRoot = "\(home)/.gemini/antigravity/scratch/"
        if stdPath.hasPrefix(scratchRoot) {
            let remainder = String(stdPath.dropFirst(scratchRoot.count))
            let slug = String(remainder.split(separator: "/").first ?? "")
            if !slug.isEmpty {
                let projRoot = "\(home)/.gemini/antigravity/scratch/\(slug)"
                return NormalizedProjectIdentity(
                    id: projRoot.lowercased(),
                    name: slug,
                    displayPath: "~/…/scratch/\(slug)",
                    fullPath: projRoot,
                    isUnassigned: false
                )
            }
        }

        // 若落在隱藏系統設定目錄（如 ~/.gemini 或 ~/.codex 本身）
        if stdPath.hasPrefix("\(home)/.gemini") || stdPath.hasPrefix("\(home)/.codex") {
            return unassignedIdentity
        }

        // 一般開發路徑：第一優先向上尋找 .git 儲存庫根目錄（避免 monorepo 子目錄如 site/package.json 搶走專案名）
        let fm = FileManager.default
        let initialURL = URL(fileURLWithPath: stdPath)
        var gitProbeURL = initialURL
        var gitRootURL: URL?

        for _ in 0..<7 {
            let currPath = gitProbeURL.path
            if currPath == home || currPath == "/" || currPath.count <= 1 {
                break
            }
            if fm.fileExists(atPath: gitProbeURL.appendingPathComponent(".git").path) {
                gitRootURL = gitProbeURL
                break
            }
            gitProbeURL.deleteLastPathComponent()
        }

        var resolvedURL: URL
        if let gitRootURL {
            resolvedURL = gitRootURL
        } else {
            let packageMarkers = ["Package.swift", "package.json", "pyproject.toml", "Cargo.toml", "go.mod", "Podfile"]
            var pkgProbeURL = initialURL
            var pkgRootURL: URL?
            for _ in 0..<5 {
                let currPath = pkgProbeURL.path
                if currPath == home || currPath == "/" || currPath.count <= 1 {
                    break
                }
                if packageMarkers.contains(where: { fm.fileExists(atPath: pkgProbeURL.appendingPathComponent($0).path) }) {
                    pkgRootURL = pkgProbeURL
                    break
                }
                pkgProbeURL.deleteLastPathComponent()
            }
            resolvedURL = pkgRootURL ?? initialURL

            // 若無 .git 且目錄名稱為常見泛用子資料夾（如 site, src, web, app），自動提升一層使用父專案名稱
            let genericSubdirs: Set<String> = ["site", "src", "web", "app", "frontend", "backend", "client", "server", "public", "dist"]
            let leafLower = resolvedURL.lastPathComponent.lowercased()
            let parentURL = resolvedURL.deletingLastPathComponent()
            if genericSubdirs.contains(leafLower),
               parentURL.path != home,
               parentURL.path != "/",
               parentURL.lastPathComponent.lowercased() != "documents",
               parentURL.lastPathComponent.lowercased() != "desktop" {
                resolvedURL = parentURL
            }
        }

        let finalPath = resolvedURL.path
        let name = resolvedURL.lastPathComponent.isEmpty ? finalPath : resolvedURL.lastPathComponent
        let display: String
        if finalPath.hasPrefix(home + "/") {
            display = "~/" + String(finalPath.dropFirst(home.count + 1))
        } else {
            display = finalPath
        }

        return NormalizedProjectIdentity(
            id: finalPath.lowercased(),
            name: name,
            displayPath: display,
            fullPath: finalPath,
            isUnassigned: false
        )
    }

    private func makeEmptyRecord(from identity: NormalizedProjectIdentity, activeAt: Date) -> ProjectTokenRecord {
        ProjectTokenRecord(
            id: identity.id,
            projectName: identity.name,
            displayPath: identity.displayPath,
            fullPath: identity.fullPath,
            isUnassigned: identity.isUnassigned,
            codexTokens: 0,
            agyTokens: 0,
            codexInputTokens: 0,
            codexCachedTokens: 0,
            codexOutputTokens: 0,
            agyInputTokens: 0,
            agyCachedTokens: 0,
            agyOutputTokens: 0,
            codexSessions: 0,
            agySessions: 0,
            lastActiveAt: activeAt
        )
    }

    private func makeEmptyDailyRecord(
        dayKey: String,
        from identity: NormalizedProjectIdentity,
        activeAt: Date
    ) -> DailyProjectTokenRecord {
        DailyProjectTokenRecord(
            dateString: dayKey,
            projectId: identity.id,
            projectName: identity.name,
            displayPath: identity.displayPath,
            isUnassigned: identity.isUnassigned,
            codexTokens: 0,
            agyTokens: 0,
            codexInputTokens: 0,
            codexCachedTokens: 0,
            codexOutputTokens: 0,
            agyInputTokens: 0,
            agyCachedTokens: 0,
            agyOutputTokens: 0,
            codexSessions: 0,
            agySessions: 0,
            lastActiveAt: activeAt
        )
    }
}
