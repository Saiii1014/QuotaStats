import CryptoKit
import Foundation

// MARK: - Notion 錯誤定義

enum NotionSyncError: LocalizedError {
    case invalidSecret
    case invalidTargetURL
    case unauthorized
    case objectNotFound
    case rateLimited
    case invalidResponse(status: Int, detail: String)
    case missingConfig

    var errorDescription: String? {
        switch self {
        case .invalidSecret:
            return "請輸入有效的 Notion Integration Secret（以 ntn_ 或 secret_ 開頭）"
        case .invalidTargetURL:
            return "無法從輸入的連結或文字解析出 32 碼 Notion 頁面／資料庫 ID"
        case .unauthorized:
            return "Notion 認證失敗（401）：請確認 Integration Secret 是否正確且未失效"
        case .objectNotFound:
            return "找不到頁面或尚未授權：請在 Notion 頁面右上角「⋯ → Connections」加入你的 Integration"
        case .rateLimited:
            return "Notion API 請求過於頻繁（429），請稍候再試"
        case .invalidResponse(let status, let detail):
            return detail.isEmpty ? "Notion API 回應異常（HTTP \(status)）" : "Notion 回應錯誤（\(status)）：\(detail)"
        case .missingConfig:
            return "尚未完成 Notion 資料庫綁定設定"
        }
    }
}

// MARK: - 本機權限隔離憑證與同步帳本儲存（0700 目錄 + 0600 檔案權限，避免 ad-hoc 簽章升級跳出鑰匙圈阻斷彈窗）

enum NotionCredentialStore {
    private struct StoredCredentials: Codable {
        var integrationSecret: String
        var config: NotionSyncConfig?
    }

    private static var secureDirectoryURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        let dir = base.appendingPathComponent("QuotaStats", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: dir,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        return dir
    }

    private static var credentialsFileURL: URL {
        secureDirectoryURL.appendingPathComponent("notion_credentials.json")
    }

    static func load() -> (secret: String, config: NotionSyncConfig?)? {
        guard let data = try? Data(contentsOf: credentialsFileURL),
              let decoded = try? JSONDecoder().decode(StoredCredentials.self, from: data) else {
            return nil
        }
        return (decoded.integrationSecret, decoded.config)
    }

    static func save(secret: String, config: NotionSyncConfig?) throws {
        let payload = StoredCredentials(integrationSecret: secret, config: config)
        let data = try JSONEncoder().encode(payload)
        try data.write(to: credentialsFileURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: credentialsFileURL.path)
    }

    static func updateConfigOnly(_ config: NotionSyncConfig?) {
        let existingSecret = load()?.secret ?? ""
        try? save(secret: existingSecret, config: config)
    }

    static func clearAll() {
        try? FileManager.default.removeItem(at: credentialsFileURL)
    }
}

// MARK: - Notion URL / UUID 智慧解析器

enum NotionTargetParser {
    /// 從任意 Notion 分享網址（自動忽略 `?v=...` 視圖參數）或純 ID 字串提取標準化 36 碼 UUID
    static func extractUUID(from rawInput: String) -> String? {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // 先切掉 query string 與 fragment，確保絕不誤抓 `?v=<view_id>`
        let withoutFragment = trimmed.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? trimmed
        let pathPart = withoutFragment.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? withoutFragment
        let cleanPath = pathPart.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))

        // 取最後一段 path segment（例如 `Workspace/My-Page-142a8b9c0d1e80f2a3b4c5d6e7f89012`）
        let lastSegment = cleanPath.split(separator: "/").last.map(String.init) ?? cleanPath

        // 支援帶連字號的 36 碼 UUID（位於整個字串或末尾）
        if lastSegment.count >= 36 {
            let suffix36 = String(lastSegment.suffix(36))
            let stripped = suffix36.replacingOccurrences(of: "-", with: "")
            if stripped.count == 32, stripped.allSatisfy(\.isHexDigit) {
                return formatAsUUID(stripped.lowercased())
            }
        }

        // 支援末尾連續 32 碼十六進位 ID
        if lastSegment.count >= 32 {
            let suffix32 = String(lastSegment.suffix(32))
            if suffix32.allSatisfy(\.isHexDigit) {
                return formatAsUUID(suffix32.lowercased())
            }
        }

        return nil
    }

    private static func formatAsUUID(_ hex32: String) -> String {
        let chars = Array(hex32)
        guard chars.count == 32 else { return hex32 }
        let p1 = String(chars[0..<8])
        let p2 = String(chars[8..<12])
        let p3 = String(chars[12..<16])
        let p4 = String(chars[16..<20])
        let p5 = String(chars[20..<32])
        return "\(p1)-\(p2)-\(p3)-\(p4)-\(p5)"
    }

    static func defaultDeviceName() -> String {
        if let localized = Host.current().localizedName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !localized.isEmpty {
            return sanitizeSelectOption(localized)
        }
        let procHost = ProcessInfo.processInfo.hostName
            .replacingOccurrences(of: ".local", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return sanitizeSelectOption(procHost.isEmpty ? "Mac" : procHost)
    }

    static func sanitizeSelectOption(_ raw: String) -> String {
        let cleaned = raw
            .replacingOccurrences(of: ",", with: "·")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty { return "未命名" }
        return String(cleaned.prefix(90))
    }
}

// MARK: - Notion 官方 REST API 差異同步演員服務

actor NotionSyncService {
    static let shared = NotionSyncService()

    private static let notionVersion = "2022-06-28"
    private static let defaultDatabaseTitle = "QuotaStats 專案 Token 每日排行"
    private static let defaultTitleProperty = "紀錄標題"

    // MARK: - 本地冪等同步帳本（記錄 syncKey -> notionPageId 與 payloadHash）

    private struct LedgerEntry: Codable, Equatable {
        var pageId: String
        var payloadHash: String
        var isUnassigned: Bool
        var updatedAt: Date
    }

    private struct PersistedLedger: Codable {
        var databaseId: String
        var hydratedFromRemote: Bool
        var lastSyncedAt: Date?
        var entries: [String: LedgerEntry]
    }

    private struct ComputedDailyRow {
        let syncKey: String
        let record: DailyProjectTokenRecord
        let dailyRank: Int
        let dailyShare: Double
        let deviceLabel: String?
        let titleText: String
        let payloadHash: String
    }

    private var cachedLedger: PersistedLedger?

    private static var ledgerFileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        let dir = base.appendingPathComponent("QuotaStats", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("notion_sync_ledger.json")
    }

    // MARK: - 公開查詢：讀取上次同步摘要

    func loadSavedLedgerSummary(for databaseId: String) -> (lastSyncedAt: Date?, trackedRows: Int) {
        let ledger = loadLedger(for: databaseId)
        return (ledger.lastSyncedAt, ledger.entries.count)
    }

    func resetLedger() {
        cachedLedger = nil
        try? FileManager.default.removeItem(at: Self.ledgerFileURL)
    }

    // MARK: - 1. 智慧綁定或自動建立 Notion 排行榜資料庫

    func connectAndProvisionDatabase(
        secret rawSecret: String,
        targetInput: String,
        autoSyncInterval: NotionSyncInterval,
        includeUnassigned: Bool,
        distinguishDevice: Bool,
        deviceLabel: String
    ) async throws -> NotionSyncConfig {
        let secret = rawSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard secret.count >= 12 else {
            throw NotionSyncError.invalidSecret
        }
        guard let targetUUID = NotionTargetParser.extractUUID(from: targetInput) else {
            throw NotionSyncError.invalidTargetURL
        }

        // A. 先嘗試將目標視為「既有 Notion Database」讀取
        if let existingDB = try await tryFetchDatabaseIfValid(id: targetUUID, secret: secret) {
            let finalTitleProp = existingDB.titlePropertyName
            try await ensureRequiredSchemaProperties(
                databaseId: existingDB.id,
                existingPropertyNames: existingDB.propertyNames,
                secret: secret
            )
            return NotionSyncConfig(
                databaseId: existingDB.id,
                databaseTitle: existingDB.title.isEmpty ? Self.defaultDatabaseTitle : existingDB.title,
                databaseURL: existingDB.url,
                titlePropertyName: finalTitleProp,
                autoSyncInterval: autoSyncInterval,
                includeUnassigned: includeUnassigned,
                distinguishDevice: distinguishDevice,
                deviceLabel: deviceLabel.isEmpty ? NotionTargetParser.defaultDeviceName() : NotionTargetParser.sanitizeSelectOption(deviceLabel)
            )
        }

        // B. 若非既有 Database，驗證是否為「父頁面（Parent Page）」
        let _ = try await fetchPageObject(id: targetUUID, secret: secret)

        // 先檢查該父頁面底下是否已有先前建立且未封存的同名子資料庫，避免重複生出多張表
        if let childDBId = try await findExistingChildDatabase(parentPageId: targetUUID, secret: secret),
           let reusedDB = try await tryFetchDatabaseIfValid(id: childDBId, secret: secret) {
            try await ensureRequiredSchemaProperties(
                databaseId: reusedDB.id,
                existingPropertyNames: reusedDB.propertyNames,
                secret: secret
            )
            return NotionSyncConfig(
                databaseId: reusedDB.id,
                databaseTitle: reusedDB.title.isEmpty ? Self.defaultDatabaseTitle : reusedDB.title,
                databaseURL: reusedDB.url,
                titlePropertyName: reusedDB.titlePropertyName,
                autoSyncInterval: autoSyncInterval,
                includeUnassigned: includeUnassigned,
                distinguishDevice: distinguishDevice,
                deviceLabel: deviceLabel.isEmpty ? NotionTargetParser.defaultDeviceName() : NotionTargetParser.sanitizeSelectOption(deviceLabel)
            )
        }

        // C. 於父頁面下自動建立包含 14+ 個完整分析欄位的全新資料庫
        let created = try await createLeaderboardDatabase(parentPageId: targetUUID, secret: secret)
        return NotionSyncConfig(
            databaseId: created.id,
            databaseTitle: created.title,
            databaseURL: created.url,
            titlePropertyName: created.titlePropertyName,
            autoSyncInterval: autoSyncInterval,
            includeUnassigned: includeUnassigned,
            distinguishDevice: distinguishDevice,
            deviceLabel: deviceLabel.isEmpty ? NotionTargetParser.defaultDeviceName() : NotionTargetParser.sanitizeSelectOption(deviceLabel)
        )
    }

    // MARK: - 2. 執行近 30 日回填與日常指紋差異同步（Diff Upsert）

    struct SyncExecutionResult {
        let upsertedCount: Int
        let archivedCount: Int
        let totalTrackedRows: Int
        let syncedAt: Date
    }

    func syncDailyRecords(
        records: [DailyProjectTokenRecord],
        secret rawSecret: String,
        config: NotionSyncConfig,
        forceFullReconcile: Bool = false,
        onProgress: (@Sendable (Int, Int) -> Void)? = nil
    ) async throws -> SyncExecutionResult {
        let secret = rawSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !secret.isEmpty else { throw NotionSyncError.invalidSecret }

        var ledger = loadLedger(for: config.databaseId)
        if forceFullReconcile {
            ledger.hydratedFromRemote = false
        }

        // 首次同步或強制對齊時，先從遠端 Database 查詢既有 `同步鍵 -> page_id`，確保跨機器／重裝 100% 不重複建列
        if !ledger.hydratedFromRemote {
            let remoteMap = try await queryExistingSyncKeyMap(databaseId: config.databaseId, secret: secret)
            for (syncKey, pageId) in remoteMap {
                if var entry = ledger.entries[syncKey] {
                    entry.pageId = pageId
                    if forceFullReconcile {
                        entry.payloadHash = ""
                    }
                    ledger.entries[syncKey] = entry
                } else {
                    ledger.entries[syncKey] = LedgerEntry(
                        pageId: pageId,
                        payloadHash: "",
                        isUnassigned: syncKey.contains("__unassigned__"),
                        updatedAt: .distantPast
                    )
                }
            }
            if forceFullReconcile {
                for key in ledger.entries.keys {
                    ledger.entries[key]?.payloadHash = ""
                }
            }
            ledger.hydratedFromRemote = true
            saveLedger(ledger)
        }

        // 1. 計算每一天各專案的當日排名、當日佔比與確定性內容指紋
        let computedRows = buildComputedRows(from: records, config: config)

        // 2. 找出若使用者關閉了「包含全域對話」，先前已上傳但需封存移除的全域對話列
        var keysToArchive: [(syncKey: String, pageId: String)] = []
        if !config.includeUnassigned {
            for (syncKey, entry) in ledger.entries where entry.isUnassigned || syncKey.contains("__unassigned__") {
                keysToArchive.append((syncKey, entry.pageId))
            }
        }

        // 3. 篩選出指紋有變動或尚未建立的 Dirty Rows（無變動之歷史列 0 API 呼叫）
        let dirtyRows = computedRows.filter { row in
            guard let existing = ledger.entries[row.syncKey] else { return true }
            return existing.payloadHash != row.payloadHash
        }

        let totalOperations = dirtyRows.count + keysToArchive.count
        if totalOperations == 0 {
            let now = Date()
            ledger.lastSyncedAt = now
            saveLedger(ledger)
            return SyncExecutionResult(
                upsertedCount: 0,
                archivedCount: 0,
                totalTrackedRows: ledger.entries.count,
                syncedAt: now
            )
        }

        var completedOps = 0
        onProgress?(0, totalOperations)

        // 先封存被排除的全域對話舊列
        var archivedCount = 0
        for item in keysToArchive {
            try? await archivePage(pageId: item.pageId, secret: secret)
            ledger.entries.removeValue(forKey: item.syncKey)
            archivedCount += 1
            completedOps += 1
            onProgress?(completedOps, totalOperations)
            await throttleIfNeeded(completed: completedOps, total: totalOperations)
        }

        // 逐筆 Upsert 有變動的「日期 × 專案」明細（由舊日期到新日期或依優先序寫入）
        var upsertedCount = 0
        for row in dirtyRows {
            let propertiesPayload = buildNotionPropertiesPayload(for: row, config: config)

            if let existingEntry = ledger.entries[row.syncKey], !existingEntry.pageId.isEmpty {
                // 嘗試 PATCH 更新既有列；若該列在 Notion 已被刪除或封存，自動退回 POST 重建
                let updatedPageId = try await updateOrRecreatePage(
                    pageId: existingEntry.pageId,
                    databaseId: config.databaseId,
                    properties: propertiesPayload,
                    secret: secret
                )
                ledger.entries[row.syncKey] = LedgerEntry(
                    pageId: updatedPageId,
                    payloadHash: row.payloadHash,
                    isUnassigned: row.record.isUnassigned,
                    updatedAt: Date()
                )
            } else {
                let createdPageId = try await createPage(
                    databaseId: config.databaseId,
                    properties: propertiesPayload,
                    secret: secret
                )
                ledger.entries[row.syncKey] = LedgerEntry(
                    pageId: createdPageId,
                    payloadHash: row.payloadHash,
                    isUnassigned: row.record.isUnassigned,
                    updatedAt: Date()
                )
            }

            upsertedCount += 1
            completedOps += 1
            // 每寫入 3 筆落盤一次帳本，防止中途關閉 App 遺失進度
            if upsertedCount % 3 == 0 {
                saveLedger(ledger)
            }
            onProgress?(completedOps, totalOperations)
            await throttleIfNeeded(completed: completedOps, total: totalOperations)
        }

        let finishedAt = Date()
        ledger.lastSyncedAt = finishedAt
        saveLedger(ledger)

        return SyncExecutionResult(
            upsertedCount: upsertedCount,
            archivedCount: archivedCount,
            totalTrackedRows: ledger.entries.count,
            syncedAt: finishedAt
        )
    }

    private func throttleIfNeeded(completed: Int, total: Int) async {
        guard completed < total else { return }
        // 保持約 3.3 req/sec 以下，溫和遵守 Notion 官方速率上限
        try? await Task.sleep(nanoseconds: 260_000_000)
    }

    // MARK: - 排名、佔比與確定性指紋計算

    private func buildComputedRows(
        from rawRecords: [DailyProjectTokenRecord],
        config: NotionSyncConfig
    ) -> [ComputedDailyRow] {
        let filtered = rawRecords.filter { rec in
            guard rec.totalTokens > 0 else { return false }
            if !config.includeUnassigned && rec.isUnassigned {
                return false
            }
            return true
        }

        let groupedByDay = Dictionary(grouping: filtered, by: \.dateString)
        let activeDeviceLabel: String? = config.distinguishDevice
            ? NotionTargetParser.sanitizeSelectOption(config.deviceLabel.isEmpty ? NotionTargetParser.defaultDeviceName() : config.deviceLabel)
            : nil

        var results: [ComputedDailyRow] = []

        // 按日期由近到遠排列（今日最優先被更新）
        for dayKey in groupedByDay.keys.sorted(by: >) {
            guard let dayItems = groupedByDay[dayKey] else { continue }
            let sortedItems = dayItems.sorted { lhs, rhs in
                if lhs.totalTokens != rhs.totalTokens {
                    return lhs.totalTokens > rhs.totalTokens
                }
                return lhs.projectName.localizedStandardCompare(rhs.projectName) == .orderedAscending
            }
            let dayGrandTotal = max(sortedItems.reduce(Int64(0)) { $0 + $1.totalTokens }, 1)

            for (idx, rec) in sortedItems.enumerated() {
                let rank = idx + 1
                let rawShare = Double(rec.totalTokens) / Double(dayGrandTotal)
                let roundedShare = (rawShare * 10000.0).rounded() / 10000.0

                let maskedProjectId: String = {
                    let homeLower = CLIResolver.homeDirectory.lowercased()
                    if rec.projectId.hasPrefix(homeLower + "/") {
                        return "~/" + String(rec.projectId.dropFirst(homeLower.count + 1))
                    }
                    return rec.projectId
                }()

                let syncKey: String
                let titleText: String
                if let dev = activeDeviceLabel {
                    syncKey = "\(rec.dateString)::\(maskedProjectId)::\(dev.lowercased())"
                    titleText = "\(rec.projectName) · \(rec.dateString) (\(dev))"
                } else {
                    syncKey = "\(rec.dateString)::\(maskedProjectId)"
                    titleText = "\(rec.projectName) · \(rec.dateString)"
                }

                let roundedCache = rec.cacheHitRatio.map { (($0 * 10000.0).rounded() / 10000.0) } ?? -1.0
                let rawFingerprint = [
                    titleText,
                    rec.dateString,
                    rec.projectName,
                    "\(rank)",
                    "\(rec.totalTokens)",
                    String(format: "%.4f", roundedShare),
                    "\(rec.codexTokens)",
                    "\(rec.agyTokens)",
                    "\(rec.totalInputTokens)",
                    "\(rec.totalCachedTokens)",
                    "\(rec.totalOutputTokens)",
                    String(format: "%.4f", roundedCache),
                    "\(rec.totalSessions)",
                    rec.displayPath ?? "",
                    activeDeviceLabel ?? ""
                ].joined(separator: "|")

                let digest = SHA256.hash(data: Data(rawFingerprint.utf8))
                let hashHex = digest.prefix(12).map { String(format: "%02x", $0) }.joined()

                results.append(
                    ComputedDailyRow(
                        syncKey: syncKey,
                        record: rec,
                        dailyRank: rank,
                        dailyShare: roundedShare,
                        deviceLabel: activeDeviceLabel,
                        titleText: titleText,
                        payloadHash: hashHex
                    )
                )
            }
        }

        return results
    }

    // MARK: - Notion Schema 與屬性 Payload 組裝

    private static var standardNonTitleSchemaProperties: [String: Any] {
        [
            "日期": ["date": [String: Any]()],
            "專案": ["select": [String: Any]()],
            "當日排名": ["number": ["format": "number"]],
            "總 Tokens": ["number": ["format": "number_with_commas"]],
            "當日佔比": ["number": ["format": "percent"]],
            "使用平台": [
                "multi_select": [
                    "options": [
                        ["name": "Codex", "color": "green"],
                        ["name": "Antigravity", "color": "gray"]
                    ]
                ]
            ],
            "Codex Tokens": ["number": ["format": "number_with_commas"]],
            "Antigravity Tokens": ["number": ["format": "number_with_commas"]],
            "輸入 Tokens": ["number": ["format": "number_with_commas"]],
            "快取命中 Tokens": ["number": ["format": "number_with_commas"]],
            "輸出 Tokens": ["number": ["format": "number_with_commas"]],
            "快取命中率": ["number": ["format": "percent"]],
            "對話場次": ["number": ["format": "number"]],
            "專案路徑": ["rich_text": [String: Any]()],
            "裝置": ["select": [String: Any]()],
            "同步鍵": ["rich_text": [String: Any]()]
        ]
    }

    private func buildNotionPropertiesPayload(
        for row: ComputedDailyRow,
        config: NotionSyncConfig
    ) -> [String: Any] {
        let rec = row.record
        let titleKey = config.titlePropertyName.isEmpty ? Self.defaultTitleProperty : config.titlePropertyName
        let safeProjectSelect = NotionTargetParser.sanitizeSelectOption(rec.projectName)
        let safePathText = String((rec.displayPath ?? "").prefix(1800))

        var props: [String: Any] = [
            titleKey: [
                "title": [
                    ["text": ["content": row.titleText]]
                ]
            ],
            "日期": [
                "date": ["start": rec.dateString]
            ],
            "專案": [
                "select": ["name": safeProjectSelect]
            ],
            "當日排名": [
                "number": row.dailyRank
            ],
            "總 Tokens": [
                "number": rec.totalTokens
            ],
            "當日佔比": [
                "number": row.dailyShare
            ],
            "使用平台": [
                "multi_select": rec.activeProviders.map { ["name": $0] }
            ],
            "Codex Tokens": [
                "number": rec.codexTokens
            ],
            "Antigravity Tokens": [
                "number": rec.agyTokens
            ],
            "輸入 Tokens": [
                "number": rec.totalInputTokens
            ],
            "快取命中 Tokens": [
                "number": rec.totalCachedTokens
            ],
            "輸出 Tokens": [
                "number": rec.totalOutputTokens
            ],
            "對話場次": [
                "number": rec.totalSessions
            ],
            "專案路徑": [
                "rich_text": safePathText.isEmpty ? [] : [["text": ["content": safePathText]]]
            ],
            "同步鍵": [
                "rich_text": [
                    ["text": ["content": row.syncKey]]
                ]
            ]
        ]

        if let cacheRatio = rec.cacheHitRatio {
            let roundedCache = (cacheRatio * 10000.0).rounded() / 10000.0
            props["快取命中率"] = ["number": roundedCache]
        } else {
            props["快取命中率"] = ["number": NSNull()]
        }

        if let dev = row.deviceLabel, !dev.isEmpty {
            props["裝置"] = ["select": ["name": dev]]
        }

        return props
    }

    // MARK: - Notion REST API 底層呼叫

    private struct DatabaseInspectResult {
        let id: String
        let title: String
        let url: String?
        let titlePropertyName: String
        let propertyNames: Set<String>
    }

    private func tryFetchDatabaseIfValid(id: String, secret: String) async throws -> DatabaseInspectResult? {
        do {
            let json = try await sendNotionRequest(
                method: "GET",
                path: "/v1/databases/\(id)",
                body: nil,
                secret: secret
            )
            if (json["archived"] as? Bool) == true || (json["in_trash"] as? Bool) == true {
                return nil
            }
            guard let props = json["properties"] as? [String: Any] else {
                return nil
            }
            var detectedTitleProp = Self.defaultTitleProperty
            for (propName, propVal) in props {
                if let dict = propVal as? [String: Any],
                   (dict["type"] as? String) == "title" {
                    detectedTitleProp = propName
                    break
                }
            }
            let dbId = (json["id"] as? String) ?? id
            let dbURL = json["url"] as? String
            let titleArr = json["title"] as? [[String: Any]] ?? []
            let titleStr = titleArr.compactMap { $0["plain_text"] as? String }.joined()
            return DatabaseInspectResult(
                id: dbId,
                title: titleStr,
                url: dbURL,
                titlePropertyName: detectedTitleProp,
                propertyNames: Set(props.keys)
            )
        } catch NotionSyncError.objectNotFound {
            return nil
        } catch NotionSyncError.invalidResponse(let status, _) where status == 400 {
            // 當把 Page ID 傳給 /v1/databases/{id} 時，Notion 會回傳 400 validation_error (is a page, not a database)
            return nil
        }
    }

    private func fetchPageObject(id: String, secret: String) async throws -> [String: Any] {
        try await sendNotionRequest(
            method: "GET",
            path: "/v1/pages/\(id)",
            body: nil,
            secret: secret
        )
    }

    private func findExistingChildDatabase(parentPageId: String, secret: String) async throws -> String? {
        guard let json = try? await sendNotionRequest(
            method: "GET",
            path: "/v1/blocks/\(parentPageId)/children?page_size=100",
            body: nil,
            secret: secret
        ),
        let results = json["results"] as? [[String: Any]] else {
            return nil
        }

        for block in results {
            guard (block["type"] as? String) == "child_database",
                  (block["archived"] as? Bool) != true,
                  (block["in_trash"] as? Bool) != true,
                  let childDB = block["child_database"] as? [String: Any],
                  let title = childDB["title"] as? String,
                  title == Self.defaultDatabaseTitle,
                  let blockId = block["id"] as? String else {
                continue
            }
            return blockId
        }
        return nil
    }

    private func ensureRequiredSchemaProperties(
        databaseId: String,
        existingPropertyNames: Set<String>,
        secret: String
    ) async throws {
        var missingProps: [String: Any] = [:]
        for (key, schemaVal) in Self.standardNonTitleSchemaProperties where !existingPropertyNames.contains(key) {
            missingProps[key] = schemaVal
        }
        guard !missingProps.isEmpty else { return }

        _ = try await sendNotionRequest(
            method: "PATCH",
            path: "/v1/databases/\(databaseId)",
            body: ["properties": missingProps],
            secret: secret
        )
    }

    private func createLeaderboardDatabase(parentPageId: String, secret: String) async throws -> DatabaseInspectResult {
        var allProps = Self.standardNonTitleSchemaProperties
        allProps[Self.defaultTitleProperty] = ["title": [String: Any]()]

        let payload: [String: Any] = [
            "parent": [
                "type": "page_id",
                "page_id": parentPageId
            ],
            "title": [
                [
                    "type": "text",
                    "text": ["content": Self.defaultDatabaseTitle]
                ]
            ],
            "properties": allProps
        ]

        let json = try await sendNotionRequest(
            method: "POST",
            path: "/v1/databases",
            body: payload,
            secret: secret
        )

        let dbId = (json["id"] as? String) ?? ""
        let dbURL = json["url"] as? String
        return DatabaseInspectResult(
            id: dbId,
            title: Self.defaultDatabaseTitle,
            url: dbURL,
            titlePropertyName: Self.defaultTitleProperty,
            propertyNames: Set(allProps.keys)
        )
    }

    private func queryExistingSyncKeyMap(databaseId: String, secret: String) async throws -> [String: String] {
        var map: [String: String] = [:]
        var nextCursor: String? = nil
        var pageLoops = 0

        repeat {
            var queryBody: [String: Any] = ["page_size": 100]
            if let cursor = nextCursor {
                queryBody["start_cursor"] = cursor
            }

            let json = try await sendNotionRequest(
                method: "POST",
                path: "/v1/databases/\(databaseId)/query",
                body: queryBody,
                secret: secret
            )

            let results = json["results"] as? [[String: Any]] ?? []
            for page in results {
                guard (page["archived"] as? Bool) != true,
                      (page["in_trash"] as? Bool) != true,
                      let pageId = page["id"] as? String,
                      let props = page["properties"] as? [String: Any],
                      let syncKeyProp = props["同步鍵"] as? [String: Any],
                      let richArr = syncKeyProp["rich_text"] as? [[String: Any]] else {
                    continue
                }
                let syncKey = richArr.compactMap { $0["plain_text"] as? String }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
                if !syncKey.isEmpty {
                    map[syncKey] = pageId
                }
            }

            let hasMore = (json["has_more"] as? Bool) ?? false
            nextCursor = hasMore ? (json["next_cursor"] as? String) : nil
            pageLoops += 1
        } while nextCursor != nil && pageLoops < 15

        return map
    }

    private func createPage(
        databaseId: String,
        properties: [String: Any],
        secret: String
    ) async throws -> String {
        let body: [String: Any] = [
            "parent": ["database_id": databaseId],
            "properties": properties
        ]
        let json = try await sendNotionRequest(
            method: "POST",
            path: "/v1/pages",
            body: body,
            secret: secret
        )
        return (json["id"] as? String) ?? ""
    }

    private func updateOrRecreatePage(
        pageId: String,
        databaseId: String,
        properties: [String: Any],
        secret: String
    ) async throws -> String {
        do {
            let json = try await sendNotionRequest(
                method: "PATCH",
                path: "/v1/pages/\(pageId)",
                body: ["properties": properties],
                secret: secret
            )
            if (json["archived"] as? Bool) == true || (json["in_trash"] as? Bool) == true {
                return try await createPage(databaseId: databaseId, properties: properties, secret: secret)
            }
            return (json["id"] as? String) ?? pageId
        } catch NotionSyncError.objectNotFound {
            return try await createPage(databaseId: databaseId, properties: properties, secret: secret)
        } catch NotionSyncError.invalidResponse(let status, let detail) where status == 400 && detail.localizedCaseInsensitiveContains("archived") {
            return try await createPage(databaseId: databaseId, properties: properties, secret: secret)
        }
    }

    private func archivePage(pageId: String, secret: String) async throws {
        _ = try await sendNotionRequest(
            method: "PATCH",
            path: "/v1/pages/\(pageId)",
            body: ["archived": true],
            secret: secret
        )
    }

    private func sendNotionRequest(
        method: String,
        path: String,
        body: [String: Any]?,
        secret: String,
        attempt: Int = 1
    ) async throws -> [String: Any] {
        guard let url = URL(string: "https://api.notion.com\(path)") else {
            throw NotionSyncError.invalidTargetURL
        }

        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = method
        request.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization")
        request.setValue(Self.notionVersion, forHTTPHeaderField: "Notion-Version")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw NotionSyncError.invalidResponse(status: -1, detail: "無效的網路回應")
        }

        if http.statusCode == 429 {
            if attempt <= 3 {
                let retryAfterStr = http.value(forHTTPHeaderField: "Retry-After") ?? "2"
                let waitSeconds = min(max(Double(retryAfterStr) ?? 2.0, 1.0), 10.0)
                try? await Task.sleep(nanoseconds: UInt64(waitSeconds * 1_000_000_000))
                return try await sendNotionRequest(method: method, path: path, body: body, secret: secret, attempt: attempt + 1)
            }
            throw NotionSyncError.rateLimited
        }

        let parsedJSON = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any] ?? [:]

        switch http.statusCode {
        case 200...299:
            return parsedJSON
        case 401:
            throw NotionSyncError.unauthorized
        case 404:
            throw NotionSyncError.objectNotFound
        default:
            let message = (parsedJSON["message"] as? String) ?? ""
            throw NotionSyncError.invalidResponse(status: http.statusCode, detail: message)
        }
    }

    // MARK: - 本地 Ledger 持久化

    private func loadLedger(for databaseId: String) -> PersistedLedger {
        if let cached = cachedLedger, cached.databaseId == databaseId {
            return cached
        }
        if let data = try? Data(contentsOf: Self.ledgerFileURL),
           let decoded = try? JSONDecoder().decode(PersistedLedger.self, from: data),
           decoded.databaseId == databaseId {
            cachedLedger = decoded
            return decoded
        }
        let fresh = PersistedLedger(
            databaseId: databaseId,
            hydratedFromRemote: false,
            lastSyncedAt: nil,
            entries: [:]
        )
        cachedLedger = fresh
        return fresh
    }

    private func saveLedger(_ ledger: PersistedLedger) {
        cachedLedger = ledger
        if let data = try? JSONEncoder().encode(ledger) {
            try? data.write(to: Self.ledgerFileURL, options: .atomic)
        }
    }
}
