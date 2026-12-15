import Darwin
import Foundation

enum CLIExecutionError: LocalizedError {
    case binaryNotFound(String)
    case outdatedBinary(String, String)
    case timedOut(String)
    case nonZeroExit(String, Int32, String)
    case invalidOutput(String)

    var recoveryKind: CLIRecoveryKind {
        switch self {
        case .binaryNotFound:
            return .missingBinary
        case .outdatedBinary:
            return .outdatedBinary
        case .nonZeroExit(_, _, let stderr):
            let lower = stderr.lowercased()
            if lower.contains("unknown command")
                || lower.contains("unknown subcommand")
                || lower.contains("no help topic for 'usage'")
                || lower.contains("unrecognized subcommand") {
                return .outdatedBinary
            }
            if lower.contains("sign in")
                || lower.contains("login")
                || lower.contains("auth")
                || lower.contains("unauthenticated")
                || lower.contains("not logged in") {
                return .authRequired
            }
            return .generalError
        case .invalidOutput(let detail):
            let lower = detail.lowercased()
            if lower.contains("登入") || lower.contains("login") || lower.contains("sign in") {
                return .authRequired
            }
            return .generalError
        case .timedOut:
            return .generalError
        }
    }

    var errorDescription: String? {
        switch self {
        case .binaryNotFound(let name):
            let title = (name == "agy") ? "Antigravity CLI (agy)" : (name == "codex" ? "Codex CLI (codex)" : name)
            return "本機尚未安裝必要元件 \(title)"
        case .outdatedBinary(let name, let detail):
            return "\(name) 版本過舊不支援額度查詢（\(detail)），請一鍵更新至最新版"
        case .timedOut(let name):
            return "\(name) 查詢逾時，請檢查網路連線"
        case .nonZeroExit(let name, _, let stderr):
            let trimmed = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            let kind = self.recoveryKind
            if kind == .outdatedBinary {
                return "\(name) CLI 版本過舊（缺少額度查詢介面），請一鍵更新元件"
            }
            if kind == .authRequired {
                return "\(name) 尚未登入或憑證已過期，請點擊右側一鍵登入帳號"
            }
            return trimmed.isEmpty ? "\(name) 執行失敗" : "\(name): \(trimmed.prefix(120))"
        case .invalidOutput(let detail):
            return detail
        }
    }
}

enum CLIResolver {
    static var homeDirectory: String {
        FileManager.default.homeDirectoryForCurrentUser.path
    }

    /// 彙整 macOS 開發者常見的所有 CLI 安裝路徑（含 standalone、Homebrew、nvm、fnm、Volta、Bun、pnpm、mise、asdf）
    static func candidateSearchDirectories() -> [String] {
        let home = homeDirectory
        let fm = FileManager.default
        var dirs: [String] = [
            "\(home)/.local/bin",
            "\(home)/.codex/packages/standalone/current/bin",
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "\(home)/.volta/bin",
            "\(home)/.bun/bin",
            "\(home)/Library/pnpm",
            "\(home)/.npm-global/bin",
            "\(home)/.local/share/mise/shims",
            "\(home)/.asdf/shims"
        ]

        // 動態搜尋 ~/.nvm/versions/node/*/bin（依版本號降冪排序取最新 Node 環境）
        let nvmNodesDir = "\(home)/.nvm/versions/node"
        if let versions = try? fm.contentsOfDirectory(atPath: nvmNodesDir) {
            let sorted = versions.sorted { $0.compare($1, options: .numeric) == .orderedDescending }
            for v in sorted {
                dirs.append("\(nvmNodesDir)/\(v)/bin")
            }
        }

        // 動態搜尋 fnm 預設別名與安裝版本目錄
        let fnmDefaultPaths = [
            "\(home)/.fnm/aliases/default/bin",
            "\(home)/Library/Application Support/fnm/aliases/default/bin"
        ]
        dirs.append(contentsOf: fnmDefaultPaths)

        let fnmVersionsDirs = [
            "\(home)/.fnm/node-versions",
            "\(home)/Library/Application Support/fnm/node-versions"
        ]
        for base in fnmVersionsDirs {
            if let versions = try? fm.contentsOfDirectory(atPath: base) {
                let sorted = versions.sorted { $0.compare($1, options: .numeric) == .orderedDescending }
                for v in sorted {
                    dirs.append("\(base)/\(v)/installation/bin")
                }
            }
        }

        dirs.append(contentsOf: ["/usr/bin", "/bin", "/usr/sbin", "/sbin"])
        return dirs
    }

    /// 建立純淨且免受 AI 終端機沙盒臨時代理汙染的子程序環境變數
    static func enrichedEnvironment(preferredExecutablePath: String? = nil) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let home = homeDirectory
        let fm = FileManager.default

        if env["HOME"] == nil {
            env["HOME"] = home
        }

        // 1. 移除可能從沙盒終端機繼承的內部狀態變數，避免 agy / codex 誤判執行環境
        for key in Array(env.keys) where key.hasPrefix("ANTIGRAVITY_") || key.hasPrefix("AGY_REQUIRE_") {
            env.removeValue(forKey: key)
        }

        // 2. 清理已失效或屬於單次沙盒臨時目錄的 CA 憑證環境變數
        let certKeys = [
            "SSL_CERT_FILE",
            "CURL_CA_BUNDLE",
            "GIT_SSL_CAINFO",
            "GRPC_DEFAULT_SSL_ROOTS_FILE_PATH",
            "AWS_CA_BUNDLE",
            "REQUESTS_CA_BUNDLE",
            "NODE_EXTRA_CA_CERTS",
            "PIP_CERT",
            "npm_config_cafile"
        ]
        var hadTransientSandboxCert = false
        for key in certKeys {
            if let certPath = env[key] {
                if certPath.contains("/T/proxy_cert_") || !fm.fileExists(atPath: certPath) {
                    env.removeValue(forKey: key)
                    hadTransientSandboxCert = true
                }
            }
        }

        // 3. 檢查本地 Proxy 變數：若為沙盒臨時注入或該 localhost 連接埠已關閉，自動剔除改走系統直連
        let proxyKeys = ["HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "http_proxy", "https_proxy", "all_proxy"]
        for key in proxyKeys {
            guard let proxyVal = env[key] else { continue }
            if hadTransientSandboxCert || isDeadLocalhostProxy(proxyVal) {
                env.removeValue(forKey: key)
            }
        }

        var prioritized: [String] = []
        if let execPath = preferredExecutablePath {
            let parentDir = (execPath as NSString).deletingLastPathComponent
            if !parentDir.isEmpty {
                prioritized.append(parentDir)
            }
        }

        let extraPaths = prioritized + candidateSearchDirectories()
        let existing = (env["PATH"] ?? "").split(separator: ":").map(String.init)
        var merged: [String] = []
        for p in extraPaths + existing where !p.isEmpty && !merged.contains(p) {
            merged.append(p)
        }
        env["PATH"] = merged.joined(separator: ":")
        env["NO_COLOR"] = "1"
        return env
    }

    /// 毫秒級檢測環境變數中的 localhost/127.0.0.1 代理連接埠是否已關閉失效
    private static func isDeadLocalhostProxy(_ rawURL: String) -> Bool {
        let normalized = rawURL.contains("://") ? rawURL : "http://\(rawURL)"
        guard let url = URL(string: normalized),
              let host = url.host?.lowercased(),
              (host == "127.0.0.1" || host == "localhost"),
              let port = url.port,
              port > 0 && port <= 65535 else {
            return false
        }

        let sock = socket(AF_INET, SOCK_STREAM, 0)
        guard sock >= 0 else { return false }
        defer { close(sock) }

        // 設定非阻塞快速探測（最多等待 80ms）
        let flags = fcntl(sock, F_GETFL, 0)
        _ = fcntl(sock, F_SETFL, flags | O_NONBLOCK)

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(UInt16(port).bigEndian)
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")

        let connectRes = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                connect(sock, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }

        if connectRes == 0 {
            return false // 連接埠正常開啟中
        }
        guard errno == EINPROGRESS else {
            return true // 直接 ECONNREFUSED，確定已失效
        }

        var pfd = pollfd(fd: sock, events: Int16(POLLOUT), revents: 0)
        let pollRes = poll(&pfd, 1, 80)
        guard pollRes > 0 else {
            return true
        }

        var soError: Int32 = 0
        var len = socklen_t(MemoryLayout<Int32>.size)
        getsockopt(sock, SOL_SOCKET, SO_ERROR, &soError, &len)
        return soError != 0
    }

    static func resolveBinary(named name: String) -> String? {
        let fm = FileManager.default
        for dir in candidateSearchDirectories() {
            let full = "\(dir)/\(name)"
            if fm.isExecutableFile(atPath: full) {
                return full
            }
        }
        if let pathEnv = ProcessInfo.processInfo.environment["PATH"] {
            for dir in pathEnv.split(separator: ":") {
                let full = "\(dir)/\(name)"
                if fm.isExecutableFile(atPath: full) {
                    return full
                }
            }
        }
        return nil
    }

    static func runCommand(
        binaryName: String,
        arguments: [String],
        timeoutSeconds: TimeInterval = 14.0
    ) async throws -> Data {
        guard let executablePath = resolveBinary(named: binaryName) else {
            throw CLIExecutionError.binaryNotFound(binaryName)
        }

        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executablePath)
                process.arguments = arguments
                process.environment = enrichedEnvironment(preferredExecutablePath: executablePath)
                process.currentDirectoryURL = URL(fileURLWithPath: homeDirectory, isDirectory: true)

                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe
                process.standardInput = FileHandle.nullDevice

                final class ResumeGate: @unchecked Sendable {
                    private let lock = NSLock()
                    private var resumed = false
                    func tryLockResume() -> Bool {
                        lock.lock()
                        defer { lock.unlock() }
                        if resumed { return false }
                        resumed = true
                        return true
                    }
                }
                let gate = ResumeGate()

                do {
                    try process.run()
                } catch {
                    if gate.tryLockResume() {
                        continuation.resume(throwing: error)
                    }
                    return
                }

                let timeoutWork = DispatchWorkItem {
                    if process.isRunning {
                        process.terminate()
                    }
                    if gate.tryLockResume() {
                        continuation.resume(throwing: CLIExecutionError.timedOut(binaryName))
                    }
                }
                DispatchQueue.global(qos: .utility).asyncAfter(
                    deadline: .now() + timeoutSeconds,
                    execute: timeoutWork
                )

                let outData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                timeoutWork.cancel()

                guard gate.tryLockResume() else { return }

                if process.terminationStatus == 0 {
                    continuation.resume(returning: outData)
                } else {
                    let errStr = String(data: errData, encoding: .utf8) ?? ""
                    continuation.resume(
                        throwing: CLIExecutionError.nonZeroExit(binaryName, process.terminationStatus, errStr)
                    )
                }
            }
        }
    }
}
