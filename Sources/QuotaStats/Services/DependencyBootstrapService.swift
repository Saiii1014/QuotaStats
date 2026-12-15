import AppKit
import Foundation

/// 負責自動檢測、靜默安裝／升級官方必要 CLI（`agy` 與 `codex`），以及一鍵喚起終端機 OAuth 登入
actor DependencyBootstrapService {
    static let shared = DependencyBootstrapService()

    enum BootstrapError: LocalizedError {
        case alreadyInstalling(ManagedCLITool)
        case installFailed(ManagedCLITool, String)
        case verificationFailed(ManagedCLITool)

        var errorDescription: String? {
            switch self {
            case .alreadyInstalling(let tool):
                return "正在安裝 \(tool.displayName)…"
            case .installFailed(let tool, let detail):
                let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    return "自動安裝 \(tool.displayName) 失敗，請確認網路連線正常"
                }
                return "安裝 \(tool.shortBinaryName) 失敗：\(trimmed.suffix(120))"
            case .verificationFailed(let tool):
                return "已完成下載，但仍無法驗證 \(tool.displayName) 執行檔"
            }
        }
    }

    private var installingTools: Set<ManagedCLITool> = []

    func isInstalling(_ tool: ManagedCLITool) -> Bool {
        installingTools.contains(tool)
    }

    /// 毫秒級本地健檢：確認執行檔是否存在、讀取版本號，並驗證 `agy` 是否支援 `usage` 子指令（v1.5.22+）
    func probeHealth(for tool: ManagedCLITool) async -> CLIToolHealthStatus {
        if installingTools.contains(tool) {
            return CLIToolHealthStatus(phase: .installing(detail: "正在下載官方套件…"))
        }

        guard let execPath = CLIResolver.resolveBinary(named: tool.shortBinaryName) else {
            return CLIToolHealthStatus(phase: .missing)
        }

        let versionResult = await runRawProcess(
            executablePath: execPath,
            arguments: ["--version"],
            timeoutSeconds: 6.0
        )
        let rawVersion = (versionResult.stdout + "\n" + versionResult.stderr)
            .split(whereSeparator: \.isNewline)
            .first
            .map(String.init) ?? ""
        let cleanVersion = Self.normalizeVersionLabel(rawVersion)
        let displayPath = Self.abbreviateHomePath(execPath)

        if tool == .agy {
            let usageHelp = await runRawProcess(
                executablePath: execPath,
                arguments: ["usage", "--help"],
                timeoutSeconds: 5.0
            )
            if usageHelp.exitCode != 0 {
                return CLIToolHealthStatus(phase: .outdated(version: cleanVersion, path: displayPath))
            }
        }

        return CLIToolHealthStatus(phase: .installed(version: cleanVersion, path: displayPath))
    }

    /// 呼叫官方安裝腳本自動安裝或升級指定 CLI（支援 SHA-512 完整性驗證與舊版原子化備份回滾）
    func installOrUpdate(tool: ManagedCLITool) async throws -> CLIToolHealthStatus {
        guard !installingTools.contains(tool) else {
            throw BootstrapError.alreadyInstalling(tool)
        }
        installingTools.insert(tool)
        defer { installingTools.remove(tool) }

        let script: String
        let timeout: TimeInterval

        switch tool {
        case .agy:
            // Antigravity CLI 約 285MB，給予最多 300 秒下載與 SHA-512 校驗時間
            timeout = 300.0
            if let existing = CLIResolver.resolveBinary(named: "agy") {
                // 若已有舊版 agy，先嘗試內建 agy update；若仍不支援 usage，再走官方 install.sh 全新替換
                script = """
                set -euo pipefail
                mkdir -p "$HOME/.local/bin"
                if "\(existing)" update >/dev/null 2>&1 && "\(existing)" usage --help >/dev/null 2>&1; then
                  exit 0
                fi
                BACKUP="$HOME/.local/bin/agy.bak.$$"
                if [ -f "$HOME/.local/bin/agy" ]; then
                  mv -f "$HOME/.local/bin/agy" "$BACKUP" 2>/dev/null || rm -f "$HOME/.local/bin/agy"
                fi
                if curl -fsSL https://antigravity.google/cli/install.sh | bash; then
                  rm -f "$BACKUP" 2>/dev/null || true
                else
                  if [ -f "$BACKUP" ] && [ ! -f "$HOME/.local/bin/agy" ]; then
                    mv -f "$BACKUP" "$HOME/.local/bin/agy" 2>/dev/null || true
                  fi
                  exit 1
                fi
                """
            } else {
                script = """
                set -euo pipefail
                mkdir -p "$HOME/.local/bin"
                curl -fsSL https://antigravity.google/cli/install.sh | bash
                """
            }

        case .codex:
            timeout = 240.0
            script = """
            set -euo pipefail
            mkdir -p "$HOME/.local/bin"
            export CODEX_NON_INTERACTIVE=true
            curl -fsSL https://chatgpt.com/codex/install.sh | sh
            """
        }

        let res = await runRawProcess(
            executablePath: "/bin/bash",
            arguments: ["-c", script],
            timeoutSeconds: timeout
        )

        if res.exitCode != 0 {
            let errDetail = res.stderr.isEmpty ? res.stdout : res.stderr
            throw BootstrapError.installFailed(tool, errDetail)
        }

        let verified = await probeHealth(for: tool)
        guard verified.isReady else {
            throw BootstrapError.verificationFailed(tool)
        }
        return verified
    }

    /// 為尚未登入帳號的同事一鍵開啟系統終端機執行 `agy login` 或 `codex login` 啟動瀏覽器 OAuth 授權
    @MainActor
    static func launchInteractiveTerminalLogin(for tool: ManagedCLITool) {
        let execPath = CLIResolver.resolveBinary(named: tool.shortBinaryName)
            ?? "\(CLIResolver.homeDirectory)/.local/bin/\(tool.shortBinaryName)"

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuotaStatsAuth", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let scriptURL = dir.appendingPathComponent("QuotaStats-\(tool.shortBinaryName)-登入.command")
        let content = """
        #!/bin/zsh
        clear
        echo "================================================================"
        echo "  QuotaStats — 啟動 \(tool.displayName) 帳號授權登入"
        echo "================================================================"
        echo ""
        echo "▸ 即將開啟瀏覽器進行官方登入授權，完成後 QuotaStats 會自動同步額度..."
        echo ""
        "\(execPath)" login
        EXIT_CODE=$?
        echo ""
        if [ $EXIT_CODE -eq 0 ]; then
          echo "✓ 登入成功！QuotaStats 已在背景自動同步最新額度，您現在可以關閉此視窗。"
        else
          echo "⚠ 登入未完成（退出碼 $EXIT_CODE），若需重試請再次執行：\(tool.loginCommand)"
        fi
        sleep 2
        """

        try? content.write(to: scriptURL, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes(
            [.posixPermissions: NSNumber(value: Int16(0o700))],
            ofItemAtPath: scriptURL.path
        )
        NSWorkspace.shared.open(scriptURL)
    }

    // MARK: - 內部子程序執行輔助

    private struct RawProcessResult {
        let exitCode: Int32
        let stdout: String
        let stderr: String
    }

    private func runRawProcess(
        executablePath: String,
        arguments: [String],
        timeoutSeconds: TimeInterval
    ) async -> RawProcessResult {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executablePath)
                process.arguments = arguments
                process.environment = CLIResolver.enrichedEnvironment(preferredExecutablePath: executablePath)
                process.currentDirectoryURL = URL(fileURLWithPath: CLIResolver.homeDirectory, isDirectory: true)

                let outPipe = Pipe()
                let errPipe = Pipe()
                process.standardOutput = outPipe
                process.standardError = errPipe
                process.standardInput = FileHandle.nullDevice

                final class Gate: @unchecked Sendable {
                    private let lock = NSLock()
                    private var resumed = false
                    func tryClaim() -> Bool {
                        lock.lock()
                        defer { lock.unlock() }
                        if resumed { return false }
                        resumed = true
                        return true
                    }
                }
                let gate = Gate()

                do {
                    try process.run()
                } catch {
                    if gate.tryClaim() {
                        continuation.resume(
                            returning: RawProcessResult(exitCode: -1, stdout: "", stderr: error.localizedDescription)
                        )
                    }
                    return
                }

                let timeoutWork = DispatchWorkItem {
                    if process.isRunning {
                        process.terminate()
                    }
                    if gate.tryClaim() {
                        continuation.resume(
                            returning: RawProcessResult(exitCode: -2, stdout: "", stderr: "下載或安裝逾時，請檢查網路連線")
                        )
                    }
                }
                DispatchQueue.global(qos: .utility).asyncAfter(
                    deadline: .now() + timeoutSeconds,
                    execute: timeoutWork
                )

                let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                timeoutWork.cancel()

                guard gate.tryClaim() else { return }
                let outStr = String(data: outData, encoding: .utf8) ?? ""
                let errStr = String(data: errData, encoding: .utf8) ?? ""
                continuation.resume(
                    returning: RawProcessResult(
                        exitCode: process.terminationStatus,
                        stdout: outStr,
                        stderr: errStr
                    )
                )
            }
        }
    }

    private static func normalizeVersionLabel(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "已安裝" }
        // 例如 "codex-cli 0.177.4" -> "v0.177.4", "1.5.31" -> "v1.5.31"
        let parts = trimmed.split(separator: " ")
        if let verPart = parts.last, let firstChar = verPart.first, firstChar.isNumber {
            return "v\(verPart)"
        }
        if let firstChar = trimmed.first, firstChar.isNumber {
            return "v\(trimmed)"
        }
        return String(trimmed.prefix(24))
    }

    private static func abbreviateHomePath(_ path: String) -> String {
        let home = CLIResolver.homeDirectory
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }
}
