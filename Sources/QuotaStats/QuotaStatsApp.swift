import AppKit
import Foundation
import SwiftUI

@main
@MainActor
final class QuotaStatsAppDelegate: NSObject, NSApplicationDelegate, NSSharingServiceDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var store: QuotaStore!
    private var hudController: NotchHUDWindowController!
    private var appearanceObservation: NSKeyValueObservation?
    private var occlusionObserver: NSObjectProtocol?
    private var screenChangeObserver: NSObjectProtocol?
    private var globalClickMonitor: Any?
    private var airDropAnchorWindow: NSWindow?
    private var fallbackHotKeyAnchorWindow: NSWindow?

    static func main() {
        let args = CommandLine.arguments
        if args.contains("--enable-login-item") {
            let status = LaunchAtLoginManager.setEnabled(true)
            print("SMAPPSERVICE_STATUS: \(status.rawValue)")
            exit(status == .enabled ? 0 : 2)
        }

        if args.contains("--export-daily-json") {
            Task {
                let records = await ProjectTokenService.shared.fetchDailyProjectRecords(days: 30)
                let encoder = JSONEncoder()
                encoder.dateEncodingStrategy = .iso8601
                encoder.outputFormatting = [.sortedKeys]
                if let data = try? encoder.encode(records),
                   let jsonStr = String(data: data, encoding: .utf8) {
                    print(jsonStr)
                    exit(0)
                } else {
                    fputs("[]\n", stderr)
                    exit(1)
                }
            }
            RunLoop.main.run()
            return
        }

        if let idx = args.firstIndex(of: "--render-demo-docs"), idx + 1 < args.count {
            let outPath = args[idx + 1]
            let app = NSApplication.shared
            app.setActivationPolicy(.prohibited)

            Task { @MainActor in
                do {
                    try SnapshotExporter.exportPublicDemoDocs(to: outPath)
                    print("DEMO_DOCS_OK: \(outPath)")
                    exit(0)
                } catch {
                    fputs("DEMO_DOCS_ERR: \(error.localizedDescription)\n", stderr)
                    exit(1)
                }
            }
            RunLoop.main.run()
            return
        }

        if let idx = args.firstIndex(of: "--render-snapshots"), idx + 1 < args.count {
            let outPath = args[idx + 1]
            let app = NSApplication.shared
            app.setActivationPolicy(.prohibited)

            Task { @MainActor in
                do {
                    try await SnapshotExporter.exportAllSnapshots(to: outPath)
                    print("SNAPSHOTS_OK: \(outPath)")
                    exit(0)
                } catch {
                    fputs("SNAPSHOTS_ERR: \(error.localizedDescription)\n", stderr)
                    exit(1)
                }
            }
            RunLoop.main.run()
            return
        }

        let app = NSApplication.shared
        let delegate = QuotaStatsAppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 自動將舊版 LaunchAgent plist 平滑遷移至 macOS 系統設定「登入時打開」(SMAppService)
        if FileManager.default.fileExists(
            atPath: FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/LaunchAgents/app.quotastats.macos.plist").path
        ) {
            _ = LaunchAtLoginManager.setEnabled(true)
        }

        installStandardEditMenuForTextFields()
        store = QuotaStore(mockMode: false)

        // 建立固定可變寬度 StatusItem
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.imagePosition = .imageOnly
            button.target = self
            button.action = #selector(handleStatusBarButtonClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.setAccessibilityLabel("QuotaStats AI 額度監控")

            appearanceObservation = button.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
                Task { @MainActor [weak self] in
                    self?.updateStatusBarImage()
                }
            }
        }

        // 建立原生毛玻璃 Popover
        popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        let hostingController = NSHostingController(rootView: DashboardPopoverView(store: store))
        hostingController.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hostingController

        store.onMenuBarAppearanceChanged = { [weak self] in
            self?.updateStatusBarImage()
        }

        // 建立智慧瀏海下緣動態島／微膠囊 HUD 控制器
        hudController = NotchHUDWindowController(store: store)
        hudController.onLeftClick = { [weak self] anchorView in
            self?.togglePopover(anchorView: anchorView)
        }
        hudController.onRightClick = { [weak self] anchorView, event in
            self?.showContextMenuForHUD(on: anchorView, event: event)
        }
        hudController.onDragStarted = { [weak self] in
            if self?.popover.isShown == true {
                self?.closePopover()
            }
        }
        store.onResetHUDPositionRequested = { [weak self] in
            self?.hudController.resetToDefaultNotchPosition()
        }

        // 註冊免輔助權限全域快捷鍵 ⌥⌘Q
        GlobalHotKeyManager.shared.onToggleRequested = { [weak self] in
            self?.togglePopoverFromGlobalHotKey()
        }
        GlobalHotKeyManager.shared.setEnabled(store.globalHotKeyEnabled)

        setupMenuBarOcclusionMonitors()
        updateStatusBarImage()

        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(handleExternalAirDropTrigger(_:)),
            name: Notification.Name("app.quotastats.macos.triggerAirDrop"),
            object: nil
        )

        // 啟動時立即非同步抓取最新雙平台官方額度
        Task {
            await store.refreshAll(force: true)
        }

        if CommandLine.arguments.contains("--airdrop") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.menuShareViaAirDrop()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        removeGlobalClickMonitor()
        GlobalHotKeyManager.shared.unregister()
        if let obs = occlusionObserver { NotificationCenter.default.removeObserver(obs) }
        if let sObs = screenChangeObserver { NotificationCenter.default.removeObserver(sObs) }
    }

    private func setupMenuBarOcclusionMonitors() {
        occlusionObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            Task { @MainActor [weak self] in
                guard let self,
                      let statusWin = self.statusItem?.button?.window,
                      let changedWin = note.object as? NSWindow,
                      changedWin == statusWin else {
                    return
                }
                self.evaluateMenuBarOcclusion()
            }
        }

        screenChangeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.scheduleOcclusionRecheck(delay: 0.35)
            }
        }

        scheduleOcclusionRecheck(delay: 0.30)
        scheduleOcclusionRecheck(delay: 1.10)
    }

    private func scheduleOcclusionRecheck(delay: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.evaluateMenuBarOcclusion()
        }
    }

    private func evaluateMenuBarOcclusion() {
        guard let statusItem else { return }
        if store.floatingHUDMode == .alwaysOn {
            // 永遠常駐動態島模式：主動釋放右上角選單列空間給其他軟體
            if statusItem.isVisible {
                statusItem.isVisible = false
            }
            hudController.evaluateVisibilityAndLayout(animated: true)
            return
        }

        if !statusItem.isVisible {
            statusItem.isVisible = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                self?.performWindowOcclusionCheck()
            }
        } else {
            performWindowOcclusionCheck()
        }
    }

    private func performWindowOcclusionCheck() {
        guard let win = statusItem?.button?.window else {
            hudController.updateMenuBarOcclusionState(isOccluded: true)
            return
        }
        let isVisibleInBar = win.occlusionState.contains(.visible) && win.frame.width > 1
        hudController.updateMenuBarOcclusionState(isOccluded: !isVisibleInBar)
    }

    private func updateStatusBarImage() {
        evaluateMenuBarOcclusion()

        if let button = statusItem?.button {
            let match = button.effectiveAppearance.bestMatch(from: [.darkAqua, .vibrantDark, .aqua, .vibrantLight])
            let isDarkBar = (match == .darkAqua || match == .vibrantDark)

            let image = StatusBarRenderer.renderStatusImage(
                items: store.activeMenuBarSummaries,
                style: store.menuBarStyle,
                alwaysColorize: store.alwaysColorizeMenuBar,
                isDarkMenuBar: isDarkBar
            )
            button.image = image
        }

        hudController?.refreshContentAndFrame(reposition: false, animated: false)
        scheduleOcclusionRecheck(delay: 0.20)
    }

    @objc private func handleStatusBarButtonClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            togglePopover(anchorView: sender)
            return
        }

        let isRightClick = (event.type == .rightMouseUp) || event.modifierFlags.contains(.control)
        if isRightClick {
            showQuickContextMenu(on: sender)
        } else {
            togglePopover(anchorView: sender)
        }
    }

    private func togglePopover(anchorView: NSView) {
        if popover.isShown {
            closePopover()
        } else {
            openPopover(anchoredAt: anchorView)
        }
    }

    private func openPopover(anchoredAt anchorView: NSView) {
        store.refreshIfStaleOnPopoverOpen()
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: anchorView.bounds, of: anchorView, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        installGlobalClickMonitor()
    }

    private func togglePopoverFromGlobalHotKey() {
        if popover.isShown {
            closePopover()
            return
        }
        if hudController.isVisible, let hudAnchor = hudController.anchorView {
            openPopover(anchoredAt: hudAnchor)
            return
        }
        if let button = statusItem?.button,
           let win = button.window,
           win.occlusionState.contains(.visible) {
            openPopover(anchoredAt: button)
            return
        }
        // 當選單列被遮擋且使用者又手動關閉動態島時，於主螢幕頂部建立隱形錨點彈出面板
        let anchor = ensureFallbackHotKeyAnchorView()
        openPopover(anchoredAt: anchor)
    }

    private func ensureFallbackHotKeyAnchorView() -> NSView {
        let screen = NSScreen.main ?? NSScreen.screens.first
        let vis = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let origin: NSPoint
        if let notch = NotchHUDWindowController.findNotchScreenGeometry() {
            origin = NSPoint(x: notch.notchMidX - 1, y: notch.notchBottomY - 2)
        } else {
            origin = NSPoint(x: vis.maxX - 180, y: vis.maxY - 2)
        }

        if fallbackHotKeyAnchorWindow == nil {
            let w = NSWindow(
                contentRect: NSRect(origin: origin, size: NSSize(width: 2, height: 2)),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            w.isOpaque = false
            w.backgroundColor = .clear
            w.level = .statusBar
            w.ignoresMouseEvents = true
            w.isReleasedWhenClosed = false
            fallbackHotKeyAnchorWindow = w
        } else {
            fallbackHotKeyAnchorWindow?.setFrameOrigin(origin)
        }
        fallbackHotKeyAnchorWindow?.orderFrontRegardless()
        return fallbackHotKeyAnchorWindow!.contentView!
    }

    private func closePopover() {
        popover.performClose(nil)
        removeGlobalClickMonitor()
    }

    private func installGlobalClickMonitor() {
        removeGlobalClickMonitor()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                if self?.popover.isShown == true {
                    self?.closePopover()
                }
            }
        }
    }

    private func removeGlobalClickMonitor() {
        if let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
            globalClickMonitor = nil
        }
    }

    private func buildContextMenu(includeSnapBack: Bool) -> NSMenu {
        let menu = NSMenu()

        let refreshItem = NSMenuItem(title: "立即同步額度", action: #selector(menuRefreshNow), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)

        if includeSnapBack {
            let snapItem = NSMenuItem(title: "貼回黑瀏海正下方", action: #selector(menuSnapBackToNotch), keyEquivalent: "")
            snapItem.target = self
            menu.addItem(snapItem)
        }

        let settingsItem = NSMenuItem(title: "偏好設定…", action: #selector(menuOpenSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let airDropItem = NSMenuItem(title: "透過 AirDrop 分享安裝指令…", action: #selector(menuShareViaAirDrop), keyEquivalent: "")
        airDropItem.target = self
        menu.addItem(airDropItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "結束 QuotaStats", action: #selector(menuQuitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        return menu
    }

    private func showQuickContextMenu(on button: NSStatusBarButton) {
        let menu = buildContextMenu(includeSnapBack: false)
        statusItem.menu = menu
        button.performClick(nil)
        statusItem.menu = nil
    }

    private func showContextMenuForHUD(on view: NSView, event: NSEvent) {
        let menu = buildContextMenu(includeSnapBack: hudController.hasCustomPosition)
        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }

    @objc private func menuSnapBackToNotch() {
        hudController.resetToDefaultNotchPosition()
    }

    @objc private func menuRefreshNow() {
        Task { await store.refreshAll(force: true) }
    }

    @objc private func menuOpenSettings() {
        store.showingSettings = true
        if !popover.isShown {
            if hudController.isVisible, let hudAnchor = hudController.anchorView {
                openPopover(anchoredAt: hudAnchor)
            } else if let button = statusItem?.button,
                      button.window?.occlusionState.contains(.visible) == true {
                openPopover(anchoredAt: button)
            } else {
                openPopover(anchoredAt: ensureFallbackHotKeyAnchorView())
            }
        }
    }

    /// 為 LSUIElement Menu Bar App 註冊標準編輯快捷鍵（確保 Popover 內的輸入框支援 ⌘V 貼上、⌘C 複製、⌘A 全選與 ⌘Z 復原）
    private func installStandardEditMenuForTextFields() {
        let mainMenu = NSMenu()
        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)

        let editMenu = NSMenu(title: "編輯")
        editMenu.addItem(withTitle: "復原", action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = NSMenuItem(title: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redoItem)
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪下", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "複製", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "貼上", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全選", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        editMenuItem.submenu = editMenu
        NSApp.mainMenu = mainMenu
    }

    @objc private func menuQuitApp() {
        NSApplication.shared.terminate(nil)
    }

    // MARK: - 原生 AirDrop 分享安裝指令檔

    @objc private func handleExternalAirDropTrigger(_ notification: Notification) {
        menuShareViaAirDrop()
    }

    @objc private func menuShareViaAirDrop() {
        let shareDir = FileManager.default.temporaryDirectory.appendingPathComponent("QuotaStatsShare", isDirectory: true)
        try? FileManager.default.createDirectory(at: shareDir, withIntermediateDirectories: true)
        let fileURL = shareDir.appendingPathComponent("QuotaStats-一鍵安裝指令.txt")

        let content = """
        【QuotaStats — macOS Menu Bar AI 額度與專案 Token 監控工具】

        ▼ 一行指令快速安裝（請打開「終端機 Terminal.app」，整行複製貼上並按 Enter）：

        curl -fsSL https://raw.githubusercontent.com/Saiii1014/QuotaStats/main/scripts/install.sh | zsh

        ----------------------------------------------------------------
        • 安裝腳本與 App 內建「必要元件自動補齊」：即使電腦只裝了桌面版 Antigravity.app 而未裝 CLI，也會自動幫您補齊官方 agy 與 codex 元件並共用登入憑證！
        • 安裝後常駐於右上角 Menu Bar（CDX · AGY · GRK）；若選單列過滿被黑瀏海擠掉，會自動於黑瀏海正下緣浮出「一體化動態島 HUD」。
        • 左鍵點擊（或按全域快捷鍵 ⌥⌘Q）可檢視 5 小時／每週回血倒數、超速預警與各專案 Token 消耗排行（⌘1 / ⌘2 切換）。
        • GitHub 專案與手動下載頁：https://github.com/Saiii1014/QuotaStats
        """
        try? content.write(to: fileURL, atomically: true, encoding: .utf8)

        // 建立螢幕置中隱形錨點視窗供原生 AirDrop 面板掛載並置於最上層
        if airDropAnchorWindow == nil {
            let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
            let winRect = NSRect(
                x: screenFrame.midX - 220,
                y: screenFrame.midY - 160,
                width: 440,
                height: 320
            )
            let win = NSWindow(
                contentRect: winRect,
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            win.title = "AirDrop 分享 QuotaStats 安裝指令"
            win.isReleasedWhenClosed = false
            win.level = .floating
            airDropAnchorWindow = win
        }

        NSApp.activate(ignoringOtherApps: true)
        airDropAnchorWindow?.center()
        airDropAnchorWindow?.makeKeyAndOrderFront(nil)

        if let service = NSSharingService(named: .sendViaAirDrop),
           service.canPerform(withItems: [fileURL]) {
            service.delegate = self
            service.perform(withItems: [fileURL])
        } else {
            airDropAnchorWindow?.orderOut(nil)
            NSWorkspace.shared.activateFileViewerSelecting([fileURL])
        }
    }

    nonisolated func sharingService(
        _ sharingService: NSSharingService,
        sourceWindowForShareItems items: [Any],
        sharingContentScope: UnsafeMutablePointer<NSSharingService.SharingContentScope>
    ) -> NSWindow? {
        MainActor.assumeIsolated {
            airDropAnchorWindow
        }
    }

    nonisolated func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) {
        Task { @MainActor [weak self] in
            self?.airDropAnchorWindow?.orderOut(nil)
        }
    }

    nonisolated func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: Error) {
        Task { @MainActor [weak self] in
            self?.airDropAnchorWindow?.orderOut(nil)
        }
    }
}
