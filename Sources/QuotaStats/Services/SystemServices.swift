import AppKit
import Foundation
import UserNotifications

// MARK: - Codex Session 本地目錄變更即時監聽

final class SessionFileWatcher {
    private var directorySources: [DispatchSourceFileSystemObject] = []
    private var fileDescriptors: [Int32] = []
    private var debounceWorkItem: DispatchWorkItem?
    private let onChanged: () -> Void

    init(onChanged: @escaping () -> Void) {
        self.onChanged = onChanged
        setupWatchers()
    }

    deinit {
        stop()
    }

    func rebuildWatchers() {
        stop()
        setupWatchers()
    }

    private func setupWatchers() {
        let home = CLIResolver.homeDirectory
        let cal = Calendar.current
        let now = Date()
        let comps = cal.dateComponents([.year, .month, .day], from: now)

        var paths: [String] = [
            "\(home)/.codex/sessions",
            "\(home)/Library/Application Support/Grok Bot",
            "\(home)/Library/Application Support/Grok Bot/sand-client-persistence"
        ]
        if let y = comps.year, let m = comps.month, let d = comps.day {
            paths.append(String(format: "%@/.codex/sessions/%04d/%02d/%02d", home, y, m, d))
        }

        for path in paths where FileManager.default.fileExists(atPath: path) {
            let fd = open(path, O_EVTONLY)
            guard fd >= 0 else { continue }
            fileDescriptors.append(fd)

            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd,
                eventMask: [.write, .extend, .rename],
                queue: .main
            )
            source.setEventHandler { [weak self] in
                self?.scheduleDebouncedCallback()
            }
            source.resume()
            directorySources.append(source)
        }
    }

    private func scheduleDebouncedCallback() {
        debounceWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.onChanged()
        }
        debounceWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: work)
    }

    func stop() {
        debounceWorkItem?.cancel()
        for src in directorySources {
            src.cancel()
        }
        directorySources.removeAll()
        for fd in fileDescriptors {
            close(fd)
        }
        fileDescriptors.removeAll()
    }
}

// MARK: - 登入自動啟動管理（LaunchAgent plist）

enum LaunchAtLoginManager {
    private static let agentLabel = "app.quotastats.macos"

    private static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(agentLabel).plist")
    }

    static var isEnabled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    static func setEnabled(_ enabled: Bool) {
        let fm = FileManager.default
        if !enabled {
            try? fm.removeItem(at: plistURL)
            return
        }

        let launchAgentsDir = plistURL.deletingLastPathComponent()
        try? fm.createDirectory(at: launchAgentsDir, withIntermediateDirectories: true)

        // 優先指向 /Applications/QuotaStats.app，否則退回當前執行檔路徑
        let preferredExec = "/Applications/QuotaStats.app/Contents/MacOS/QuotaStats"
        let executablePath = fm.isExecutableFile(atPath: preferredExec)
            ? preferredExec
            : (Bundle.main.executablePath ?? ProcessInfo.processInfo.arguments[0])

        let plistDict: [String: Any] = [
            "Label": agentLabel,
            "AssociatedBundleIdentifiers": [agentLabel],
            "ProgramArguments": [executablePath],
            "RunAtLoad": true,
            "KeepAlive": false,
            "ProcessType": "Interactive"
        ]

        if let data = try? PropertyListSerialization.data(fromPropertyList: plistDict, format: .xml, options: 0) {
            try? data.write(to: plistURL, options: .atomic)
        }
    }
}

// MARK: - 低額度預警與滿血回血通知

@MainActor
final class QuotaNotificationManager {
    private var previousFractions: [String: Double] = [:]
    private var alertedCycleKeys: Set<String> = []

    private var canUseUserNotifications: Bool {
        guard let bundleID = Bundle.main.bundleIdentifier, !bundleID.isEmpty else {
            return false
        }
        return Bundle.main.bundleURL.pathExtension == "app"
    }

    func requestAuthorizationIfNeeded() {
        guard canUseUserNotifications else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func evaluateTransitions(
        codex: CodexSnapshot?,
        antigravity: AntigravitySnapshot?,
        grokBot: GrokBotSnapshot?,
        notificationsEnabled: Bool
    ) {
        var allItems: [(provider: String, bucket: QuotaWindowBucket)] = []
        if let codex {
            for b in codex.buckets {
                allItems.append(("Codex", b))
            }
        }
        if let antigravity {
            for g in antigravity.groups {
                for b in g.buckets {
                    allItems.append(("Antigravity (\(g.title))", b))
                }
            }
        }
        if let grokBot, grokBot.isInstalled {
            for b in grokBot.buckets {
                allItems.append(("Grok Bot", b))
            }
        }

        for item in allItems {
            let key = item.bucket.id
            let current = item.bucket.clampedRemaining
            let prev = previousFractions[key]
            previousFractions[key] = current

            guard notificationsEnabled, canUseUserNotifications, let prev else {
                continue
            }

            let cycleStamp = item.bucket.resetDate.map { String(Int($0.timeIntervalSince1970)) } ?? "no-reset"
            let lowAlertKey = "\(key)-low-\(cycleStamp)"

            // 1. 跌破 10% 低額度預警
            if prev > 0.10 && current <= 0.10 && !alertedCycleKeys.contains(lowAlertKey) {
                alertedCycleKeys.insert(lowAlertKey)
                sendNotification(
                    title: "\(item.provider) 額度即將耗盡",
                    body: "\(item.bucket.label)僅剩 \(item.bucket.remainingPercentInt)%，將於 \(item.bucket.resetCountdownText())。"
                )
            }

            // 2. 從曾消耗至 <40% 狀態滿血回血至 >=95%
            if prev < 0.40 && current >= 0.95 {
                sendNotification(
                    title: "\(item.provider) 額度已滿血重置",
                    body: "\(item.bucket.label)已恢復至 \(item.bucket.remainingPercentInt)%，可隨時繼續高強度開發。"
                )
            }
        }
    }

    private func sendNotification(title: String, body: String) {
        guard canUseUserNotifications else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let req = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(req)
    }
}
