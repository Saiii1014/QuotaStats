import Foundation

enum AntigravityService {
    private struct AgyUsageRoot: Decodable {
        let status: String?
        let command: CommandPayload?
    }

    private struct CommandPayload: Decodable {
        let name: String?
        let data: UsageData?
    }

    private struct UsageData: Decodable {
        let groups: [RawGroup]?
    }

    private struct RawGroup: Decodable {
        let name: String
        let description: String?
        let buckets: [RawBucket]
    }

    private struct RawBucket: Decodable {
        let id: String
        let name: String
        let window: String?
        let remaining_fraction: Double
        let reset_time: String?
    }

    static func fetchSnapshot() async throws -> AntigravitySnapshot {
        let data = try await CLIResolver.runCommand(
            binaryName: "agy",
            arguments: ["usage", "--json"],
            timeoutSeconds: 14.0
        )

        // 過濾可能混入前綴的終端控制字元，定位第一個 '{'
        guard let jsonStart = data.firstIndex(of: UInt8(ascii: "{")) else {
            let rawText = (String(data: data, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if rawText.localizedCaseInsensitiveContains("unknown") || rawText.localizedCaseInsensitiveContains("usage:") {
                throw CLIExecutionError.outdatedBinary("agy", "當前版本尚未支援 agy usage --json")
            }
            throw CLIExecutionError.invalidOutput("agy 尚未登入帳號，請點擊右側一鍵登入")
        }
        let cleanData = data.subdata(in: jsonStart..<data.count)

        let decoded: AgyUsageRoot
        do {
            decoded = try JSONDecoder().decode(AgyUsageRoot.self, from: cleanData)
        } catch {
            throw CLIExecutionError.invalidOutput("解析 agy usage 回應失敗：\(error.localizedDescription)")
        }

        guard let rawGroups = decoded.command?.data?.groups, !rawGroups.isEmpty else {
            throw CLIExecutionError.invalidOutput("agy usage 未包含模型額度資料，請確認帳號已登入")
        }

        let groups: [AntigravityGroupSnapshot] = rawGroups.map { group in
            let isGemini = group.name.localizedCaseInsensitiveContains("gemini")
            let groupId = isGemini ? "gemini" : "3p"
            let displayTitle = isGemini ? "Gemini 模型池" : "Claude & GPT 模型池"
            let hint = simplifyModelsHint(group.description, isGemini: isGemini)

            let parsedBuckets: [QuotaWindowBucket] = group.buckets.map { raw in
                let isFiveHour = (raw.window == "5h") || raw.id.contains("5h") || raw.name.localizedCaseInsensitiveContains("five hour")
                let label = isFiveHour ? "5 小時限額" : "每週限額"
                let shortLabel = isFiveHour ? "5h" : "7d"
                let duration: TimeInterval = isFiveHour ? 5 * 3600 : 7 * 24 * 3600
                let resetDate = parseISO8601(raw.reset_time)

                return QuotaWindowBucket(
                    id: "agy-\(raw.id)",
                    label: label,
                    shortLabel: shortLabel,
                    remainingFraction: raw.remaining_fraction,
                    windowDurationSeconds: duration,
                    resetDate: resetDate
                )
            }
            // 將短期（5h）排在前面、每週（7d）排在後面，符合緊迫度掃視習慣
            .sorted { $0.windowDurationSeconds < $1.windowDurationSeconds }

            return AntigravityGroupSnapshot(
                id: groupId,
                title: displayTitle,
                modelsHint: hint,
                buckets: parsedBuckets
            )
        }

        return AntigravitySnapshot(
            groups: groups,
            isFromOfflineCache: false,
            errorMessage: nil,
            updatedAt: Date()
        )
    }

    private static func simplifyModelsHint(_ raw: String?, isGemini: Bool) -> String {
        guard let raw, let colonIndex = raw.firstIndex(of: ":") else {
            return isGemini ? "Gemini 4 系列與 Orchestrator" : "Claude Opus / Sonnet 系列"
        }
        let list = raw[raw.index(after: colonIndex)...]
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if list.count > 44 {
            let parts = list.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count > 2 {
                return "\(parts[0]), \(parts[1]) 等 \(parts.count) 款"
            }
        }
        return list
    }

    private static func parseISO8601(_ str: String?) -> Date? {
        guard let str, !str.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = fractional.date(from: str) {
            return d
        }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: str)
    }
}
