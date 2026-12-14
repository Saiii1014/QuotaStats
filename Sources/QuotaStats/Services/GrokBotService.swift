import AppKit
import Foundation

enum GrokBotService {
    // MARK: - 本地快取 JSON 解碼結構

    private struct DesktopStatusFile: Decodable {
        let appVersion: String?
        let signedIn: Bool?
    }

    private struct AccountSlotEnvelope: Decodable {
        let value: AccountSlotValue?
    }

    private struct AccountSlotValue: Decodable {
        let activeAccountId: String?
        let accountId: String?
    }

    private struct WeeklyUsageEnvelope: Decodable {
        let schemaVersion: Int?
        let value: WeeklyUsageValue?
    }

    private struct WeeklyUsageValue: Decodable {
        let kind: String?
        let reading: WeeklyUsageReading?
    }

    private struct WeeklyUsageReading: Decodable {
        let usage: WeeklyUsagePayload?
        let readAtMs: Double?
    }

    private struct WeeklyUsagePayload: Decodable {
        let percentUsed: Double?
        let nextResetMs: Double?
        let isSandTrial: Bool?
        let hasNonZeroIncludedLimit: Bool?
        let isTeamSeat: Bool?
        let prepaidBalanceCents: Int?
        let wouldRefuseSend: Bool?
        let grokPlanLabel: String?
        let unifiedPlanName: String?
    }

    // MARK: - 公開安裝路徑偵測

    static func installedAppURL() -> URL? {
        let home = CLIResolver.homeDirectory
        let candidates = [
            "/Applications/Grok Bot.app",
            "\(home)/Applications/Grok Bot.app"
        ]
        let fm = FileManager.default
        for path in candidates where fm.fileExists(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anysphere.sand") {
            return url
        }
        return nil
    }

    static var supportDirectoryURL: URL {
        URL(fileURLWithPath: CLIResolver.homeDirectory)
            .appendingPathComponent("Library/Application Support/Grok Bot", isDirectory: true)
    }

    static var persistenceDirectoryURL: URL {
        supportDirectoryURL.appendingPathComponent("sand-client-persistence", isDirectory: true)
    }

    // MARK: - 主讀取入口（純本地唯讀、零網路與零 Token 消耗）

    static func fetchSnapshot(now: Date = Date()) -> GrokBotSnapshot {
        let fm = FileManager.default
        let appURL = installedAppURL()
        let supportDir = supportDirectoryURL
        let persistenceDir = persistenceDirectoryURL

        let hasApp = (appURL != nil)
        let hasPersistence = fm.fileExists(atPath: persistenceDir.path)

        guard hasApp || hasPersistence else {
            return GrokBotSnapshot(
                isInstalled: false,
                isSignedIn: false,
                planName: "GROK",
                isTrial: false,
                isTeamSeat: false,
                prepaidBalanceCents: 0,
                buckets: [],
                cacheReadAt: nil,
                appVersion: nil,
                errorMessage: "尚未偵測到 Grok Bot.app",
                updatedAt: now
            )
        }

        // 1. 讀取 desktop-status.json 確認登入狀態與版本
        let statusURL = supportDir.appendingPathComponent("desktop-status.json")
        let desktopStatus: DesktopStatusFile? = {
            guard let data = try? Data(contentsOf: statusURL) else { return nil }
            return try? JSONDecoder().decode(DesktopStatusFile.self, from: data)
        }()

        let isSignedIn = desktopStatus?.signedIn ?? true
        let appVer = desktopStatus?.appVersion

        if desktopStatus?.signedIn == false {
            return GrokBotSnapshot(
                isInstalled: true,
                isSignedIn: false,
                planName: "GROK",
                isTrial: false,
                isTeamSeat: false,
                prepaidBalanceCents: 0,
                buckets: [],
                cacheReadAt: nil,
                appVersion: appVer,
                errorMessage: "Grok Bot 尚未登入帳號，請開啟 Grok Bot 完成登入",
                updatedAt: now
            )
        }

        // 2. 掃描 sand-client-persistence/*.blob，透過 RFC 4648 Base32 檔名解碼定位 .weekly-usage.cache
        guard let files = try? fm.contentsOfDirectory(
            at: persistenceDir,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return GrokBotSnapshot(
                isInstalled: true,
                isSignedIn: isSignedIn,
                planName: "GROK",
                isTrial: false,
                isTeamSeat: false,
                prepaidBalanceCents: 0,
                buckets: [],
                cacheReadAt: nil,
                appVersion: appVer,
                errorMessage: "尚未產生本地額度快取，請開啟一次 Grok Bot 同步額度",
                updatedAt: now
            )
        }

        let decoder = JSONDecoder()
        var activeAccountHint: String?
        var candidates: [(key: String, modDate: Date, url: URL)] = []

        for fileURL in files where fileURL.pathExtension == "blob" {
            let baseName = fileURL.deletingPathExtension().lastPathComponent
            guard let decodedKey = decodeBase32Key(baseName) else { continue }

            if decodedKey == "sand.client.slice.client-meta.account-slot",
               let data = try? Data(contentsOf: fileURL),
               let slot = try? decoder.decode(AccountSlotEnvelope.self, from: data) {
                activeAccountHint = slot.value?.activeAccountId ?? slot.value?.accountId
            } else if decodedKey.hasSuffix(".weekly-usage.cache") {
                let mDate = (try? fileURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                candidates.append((decodedKey, mDate, fileURL))
            }
        }

        // 依活躍帳號匹配或最新 readAtMs / 修改時間挑選最佳快取檔
        var bestPayload: WeeklyUsagePayload?
        var bestReadAt: Date?
        var bestScore: Double = -1

        for item in candidates {
            guard let data = try? Data(contentsOf: item.url),
                  let env = try? decoder.decode(WeeklyUsageEnvelope.self, from: data),
                  env.value?.kind == "present",
                  let reading = env.value?.reading,
                  let usage = reading.usage else {
                continue
            }

            let readMs = reading.readAtMs ?? (item.modDate.timeIntervalSince1970 * 1000.0)
            var score = readMs
            if let hint = activeAccountHint, !hint.isEmpty,
               item.key.removingPercentEncoding?.contains(hint) == true || item.key.contains(hint) {
                score += 1e15 // 優先鎖定當前活躍帳號
            }

            if score > bestScore {
                bestScore = score
                bestPayload = usage
                if let ms = reading.readAtMs, ms > 0 {
                    bestReadAt = Date(timeIntervalSince1970: ms / 1000.0)
                } else {
                    bestReadAt = item.modDate
                }
            }
        }

        guard let usage = bestPayload else {
            return GrokBotSnapshot(
                isInstalled: true,
                isSignedIn: isSignedIn,
                planName: "GROK",
                isTrial: false,
                isTeamSeat: false,
                prepaidBalanceCents: 0,
                buckets: [],
                cacheReadAt: nil,
                appVersion: appVer,
                errorMessage: "尚未讀取到每週額度紀錄，請開啟 Grok Bot 自動刷新",
                updatedAt: now
            )
        }

        // Grok Bot 前端規範：percentUsed 為 0.0 ~ 100.0 百分比值
        let rawUsedPct = min(max(usage.percentUsed ?? 0.0, 0.0), 100.0)
        let remFraction = (usage.wouldRefuseSend == true && rawUsedPct >= 99.5)
            ? 0.0
            : min(max((100.0 - rawUsedPct) / 100.0, 0.0), 1.0)

        let resetDate: Date? = {
            guard let ms = usage.nextResetMs, ms > 0 else { return nil }
            return Date(timeIntervalSince1970: ms / 1000.0)
        }()

        let isTrial = usage.isSandTrial ?? false
        let isTeam = usage.isTeamSeat ?? false
        let planLabel: String = {
            if isTrial { return "TRIAL" }
            if let unified = usage.unifiedPlanName, !unified.isEmpty {
                return unified.uppercased()
            }
            if let grokLabel = usage.grokPlanLabel, !grokLabel.isEmpty {
                return grokLabel.replacingOccurrences(of: "Grok Bot ", with: "").uppercased()
            }
            return "GROK"
        }()

        let bucket = QuotaWindowBucket(
            id: "grokbot-weekly",
            label: "每週共享限額",
            shortLabel: "7d",
            remainingFraction: remFraction,
            windowDurationSeconds: 7 * 24 * 3600,
            resetDate: resetDate
        )

        return GrokBotSnapshot(
            isInstalled: true,
            isSignedIn: true,
            planName: planLabel,
            isTrial: isTrial,
            isTeamSeat: isTeam,
            prepaidBalanceCents: usage.prepaidBalanceCents ?? 0,
            buckets: [bucket],
            cacheReadAt: bestReadAt,
            appVersion: appVer,
            errorMessage: nil,
            updatedAt: now
        )
    }

    // MARK: - RFC 4648 Base32 檔名解碼（支援小寫無 Padding）

    private static func decodeBase32Key(_ encoded: String) -> String? {
        var buffer: UInt32 = 0
        var bitsLeft: Int = 0
        var output = Data()
        output.reserveCapacity((encoded.utf8.count * 5) / 8)

        for byte in encoded.utf8 {
            let val: UInt32
            if byte >= 97 && byte <= 122 { // 'a'...'z'
                val = UInt32(byte - 97)
            } else if byte >= 65 && byte <= 90 { // 'A'...'Z'
                val = UInt32(byte - 65)
            } else if byte >= 50 && byte <= 55 { // '2'...'7'
                val = UInt32(byte - 50 + 26)
            } else if byte == 61 { // '='
                break
            } else {
                return nil
            }

            buffer = (buffer << 5) | val
            bitsLeft += 5
            if bitsLeft >= 8 {
                bitsLeft -= 8
                let outByte = UInt8((buffer >> bitsLeft) & 0xFF)
                output.append(outByte)
            }
        }

        return String(data: output, encoding: .utf8)
    }
}
