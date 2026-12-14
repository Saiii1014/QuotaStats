import AppKit
import Foundation
import SwiftUI

@main
@MainActor
final class QuotaStatsAppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var store: QuotaStore!
    private var appearanceObservation: NSKeyValueObservation?
    private var globalClickMonitor: Any?

    static func main() {
        let args = CommandLine.arguments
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

        updateStatusBarImage()

        // 啟動時立即非同步抓取最新雙平台官方額度
        Task {
            await store.refreshAll(force: true)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        removeGlobalClickMonitor()
    }

    private func updateStatusBarImage() {
        guard let button = statusItem?.button else { return }
        let match = button.effectiveAppearance.bestMatch(from: [.darkAqua, .vibrantDark, .aqua, .vibrantLight])
        let isDarkBar = (match == .darkAqua || match == .vibrantDark)

        let image = StatusBarRenderer.renderStatusImage(
            codex: store.codexMenuSummary,
            agy: store.agyMenuSummary,
            style: store.menuBarStyle,
            alwaysColorize: store.alwaysColorizeMenuBar,
            isDarkMenuBar: isDarkBar
        )
        button.image = image
    }

    @objc private func handleStatusBarButtonClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            togglePopover(sender)
            return
        }

        let isRightClick = (event.type == .rightMouseUp) || event.modifierFlags.contains(.control)
        if isRightClick {
            showQuickContextMenu(on: sender)
        } else {
            togglePopover(sender)
        }
    }

    private func togglePopover(_ sender: NSStatusBarButton) {
        if popover.isShown {
            closePopover()
        } else {
            store.refreshIfStaleOnPopoverOpen()
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            installGlobalClickMonitor()
        }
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

    private func showQuickContextMenu(on button: NSStatusBarButton) {
        let menu = NSMenu()

        let refreshItem = NSMenuItem(title: "立即同步額度", action: #selector(menuRefreshNow), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)

        let settingsItem = NSMenuItem(title: "偏好設定…", action: #selector(menuOpenSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "結束 QuotaStats", action: #selector(menuQuitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        button.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func menuRefreshNow() {
        Task { await store.refreshAll(force: true) }
    }

    @objc private func menuOpenSettings() {
        store.showingSettings = true
        if let button = statusItem.button, !popover.isShown {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            installGlobalClickMonitor()
        }
    }

    @objc private func menuQuitApp() {
        NSApplication.shared.terminate(nil)
    }
}
