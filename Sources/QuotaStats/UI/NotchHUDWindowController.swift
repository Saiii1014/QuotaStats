import AppKit
import Combine
import Foundation
import SwiftUI

// MARK: - 不搶奪焦點之常駐輕量浮動面板

final class NotchHUDPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

// MARK: - 瀏海下緣動態島／可拖曳微膠囊控制器

@MainActor
final class NotchHUDWindowController {
    private let store: QuotaStore
    private var panel: NotchHUDPanel?
    private var hostingView: NSHostingView<NotchHUDContentView>?
    private var cancellables: Set<AnyCancellable> = []
    private var globalFlagsMonitor: Any?
    private var localFlagsMonitor: Any?
    private var screenObserver: NSObjectProtocol?

    private var isMenuBarOccluded: Bool = false
    private var isDragging: Bool = false
    private var dragStartMouseScreen: NSPoint = .zero
    private var dragStartWindowOrigin: NSPoint = .zero
    private var didMoveBeyondClickThreshold: Bool = false

    var onLeftClick: ((NSView) -> Void)?
    var onRightClick: ((NSView, NSEvent) -> Void)?
    var onDragStarted: (() -> Void)?

    private let defaults = UserDefaults.standard
    private enum Keys {
        static let customX = "qs.hud.customX"
        static let customY = "qs.hud.customY"
        static let hasCustomPosition = "qs.hud.hasCustomPosition"
    }

    var isDockedToNotch: Bool {
        !hasCustomPosition && Self.findNotchScreenGeometry() != nil
    }

    var hasCustomPosition: Bool {
        defaults.bool(forKey: Keys.hasCustomPosition)
    }

    var anchorView: NSView? {
        hostingView
    }

    var isVisible: Bool {
        panel?.isVisible == true
    }

    init(store: QuotaStore) {
        self.store = store
        setupBindings()
        setupOptionKeyClickThroughMonitors()
        setupScreenParametersObserver()
    }

    deinit {
        if let gm = globalFlagsMonitor { NSEvent.removeMonitor(gm) }
        if let lm = localFlagsMonitor { NSEvent.removeMonitor(lm) }
        if let so = screenObserver { NotificationCenter.default.removeObserver(so) }
    }

    func updateMenuBarOcclusionState(isOccluded: Bool) {
        let changed = (self.isMenuBarOccluded != isOccluded)
        self.isMenuBarOccluded = isOccluded
        store.isMenuBarCurrentlyOccluded = isOccluded
        if changed || panel == nil {
            evaluateVisibilityAndLayout(animated: changed)
        }
    }

    func resetToDefaultNotchPosition() {
        defaults.set(false, forKey: Keys.hasCustomPosition)
        defaults.removeObject(forKey: Keys.customX)
        defaults.removeObject(forKey: Keys.customY)
        store.isHUDUndocked = false
        refreshContentAndFrame(reposition: true, animated: true)
    }

    func evaluateVisibilityAndLayout(animated: Bool = false) {
        let shouldShow: Bool
        switch store.floatingHUDMode {
        case .alwaysOn:
            shouldShow = true
        case .autoWhenOccluded:
            shouldShow = isMenuBarOccluded
        case .disabled:
            shouldShow = false
        }

        if shouldShow {
            ensurePanelCreated()
            refreshContentAndFrame(reposition: !isDragging, animated: animated)
            if panel?.isVisible == false {
                panel?.alphaValue = 0.0
                panel?.orderFrontRegardless()
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.18
                    panel?.animator().alphaValue = currentTargetAlpha()
                }
            }
        } else {
            if let panel, panel.isVisible {
                panel.orderOut(nil)
            }
        }
    }

    // MARK: - 建立與排版計算

    private func ensurePanelCreated() {
        guard panel == nil else { return }

        let p = NotchHUDPanel(
            contentRect: NSRect(x: 0, y: 0, width: 170, height: 22),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .statusBar
        // 一般桌面跨所有工作空間常駐；故意不加 .fullScreenAuxiliary 使全螢幕影片／簡報時自動隱藏
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        p.isMovable = false
        p.hidesOnDeactivate = false

        let content = makeHUDContentView()
        let host = InteractiveHUDHostingView(rootView: content)
        host.onMouseDown = { [weak self] event in self?.handleMouseDown(event) }
        host.onMouseDragged = { [weak self] event in self?.handleMouseDragged(event) }
        host.onMouseUp = { [weak self] event in self?.handleMouseUp(event) }
        host.onRightMouseUp = { [weak self] event in
            guard let self, let host = self.hostingView else { return }
            self.onRightClick?(host, event)
        }

        p.contentView = host
        self.panel = p
        self.hostingView = host
        store.isHUDUndocked = hasCustomPosition
    }

    private func makeHUDContentView() -> NotchHUDContentView {
        let items = store.activeMenuBarSummaries
        let statusImg = StatusBarRenderer.renderStatusImage(
            items: items,
            style: store.menuBarStyle,
            alwaysColorize: store.alwaysColorizeMenuBar,
            isDarkMenuBar: true
        )
        return NotchHUDContentView(
            renderedImage: statusImg,
            dockedToNotch: isDockedToNotch
        )
    }

    func refreshContentAndFrame(reposition: Bool = true, animated: Bool = false) {
        guard let panel, let hostingView else { return }
        let docked = isDockedToNotch
        store.isHUDUndocked = !docked
        panel.hasShadow = !docked

        let view = makeHUDContentView()
        hostingView.rootView = view

        let fitting = hostingView.fittingSize
        let targetSize = NSSize(
            width: max(ceil(fitting.width), 64),
            height: docked ? 22 : 24
        )

        var targetOrigin = panel.frame.origin
        if reposition {
            targetOrigin = computeTargetOrigin(for: targetSize, docked: docked)
        } else {
            // 維持水平中心不因數字位數微調而偏移
            let oldMidX = panel.frame.midX
            targetOrigin.x = round(oldMidX - targetSize.width * 0.5)
        }

        let newFrame = NSRect(origin: targetOrigin, size: targetSize)
        if animated && panel.isVisible {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                panel.animator().setFrame(newFrame, display: true)
            }
        } else {
            panel.setFrame(newFrame, display: true)
        }
    }

    private func computeTargetOrigin(for size: NSSize, docked: Bool) -> NSPoint {
        // 1. 若有使用者自訂拖曳座標，檢查是否仍在當前可用螢幕範圍內
        if hasCustomPosition {
            let savedPoint = NSPoint(
                x: defaults.double(forKey: Keys.customX),
                y: defaults.double(forKey: Keys.customY)
            )
            let testRect = NSRect(origin: savedPoint, size: size)
            if let screen = NSScreen.screens.first(where: { $0.frame.intersects(testRect) }) {
                let vis = screen.visibleFrame
                let clampedX = min(max(savedPoint.x, vis.minX + 4), vis.maxX - size.width - 4)
                let clampedY = min(max(savedPoint.y, vis.minY + 4), vis.maxY - size.height)
                return NSPoint(x: round(clampedX), y: round(clampedY))
            }
        }

        // 2. 預設貼齊具備實體黑瀏海（Notch）螢幕的正下緣中央
        if docked, let notch = Self.findNotchScreenGeometry() {
            let x = round(notch.notchMidX - size.width * 0.5)
            // 往上微疊 1pt 與實體黑瀏海無縫融合，零白邊
            let y = round(notch.notchBottomY - size.height + 1.0)
            return NSPoint(x: x, y: y)
        }

        // 3. 無實體瀏海螢幕備援：停靠在主螢幕右上角 Menu Bar 正下方 6pt
        let fallbackScreen = NSScreen.main ?? NSScreen.screens.first
        let vis = fallbackScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return NSPoint(
            x: round(vis.maxX - size.width - 14),
            y: round(vis.maxY - size.height - 6)
        )
    }

    // MARK: - 實體瀏海幾何偵測

    struct NotchGeometry {
        let screen: NSScreen
        let notchMidX: CGFloat
        let notchBottomY: CGFloat
        let notchWidth: CGFloat
    }

    static func findNotchScreenGeometry() -> NotchGeometry? {
        for screen in NSScreen.screens where screen.safeAreaInsets.top > 0 {
            if let left = screen.auxiliaryTopLeftArea,
               let right = screen.auxiliaryTopRightArea {
                let notchMinX = left.maxX
                let notchMaxX = right.minX
                let midX = (notchMinX + notchMaxX) * 0.5
                let bottomY = screen.frame.maxY - screen.safeAreaInsets.top
                return NotchGeometry(
                    screen: screen,
                    notchMidX: midX,
                    notchBottomY: bottomY,
                    notchWidth: max(notchMaxX - notchMinX, 120)
                )
            }
        }
        return nil
    }

    // MARK: - 滑鼠點擊與自由拖曳／磁吸回瀏海互動

    private func handleMouseDown(_ event: NSEvent) {
        guard let panel else { return }
        if event.modifierFlags.contains(.control) {
            if let host = hostingView {
                onRightClick?(host, event)
            }
            return
        }
        isDragging = true
        didMoveBeyondClickThreshold = false
        dragStartMouseScreen = NSEvent.mouseLocation
        dragStartWindowOrigin = panel.frame.origin
    }

    private func handleMouseDragged(_ event: NSEvent) {
        guard isDragging, let panel else { return }
        let currentMouse = NSEvent.mouseLocation
        let dx = currentMouse.x - dragStartMouseScreen.x
        let dy = currentMouse.y - dragStartMouseScreen.y

        if !didMoveBeyondClickThreshold && hypot(dx, dy) >= 4.0 {
            didMoveBeyondClickThreshold = true
            onDragStarted?()
            if !hasCustomPosition {
                defaults.set(true, forKey: Keys.hasCustomPosition)
                refreshContentAndFrame(reposition: false, animated: false)
            }
        }

        if didMoveBeyondClickThreshold {
            let newOrigin = NSPoint(
                x: round(dragStartWindowOrigin.x + dx),
                y: round(dragStartWindowOrigin.y + dy)
            )
            panel.setFrameOrigin(newOrigin)
        }
    }

    private func handleMouseUp(_ event: NSEvent) {
        guard isDragging, let panel else { return }
        isDragging = false

        if !didMoveBeyondClickThreshold {
            // 視為單純左鍵點擊 -> 展開／收起完整儀表板 Popover
            if let host = hostingView {
                onLeftClick?(host)
            }
            return
        }

        // 檢查是否拖回黑瀏海正下方 28pt 磁吸區內 -> 自動吸附回一體化動態島！
        if let notch = Self.findNotchScreenGeometry() {
            let targetDockX = notch.notchMidX - panel.frame.width * 0.5
            let targetDockY = notch.notchBottomY - panel.frame.height + 1.0
            if hypot(panel.frame.origin.x - targetDockX, panel.frame.origin.y - targetDockY) <= 28.0 {
                resetToDefaultNotchPosition()
                return
            }
        }

        defaults.set(true, forKey: Keys.hasCustomPosition)
        defaults.set(Double(panel.frame.origin.x), forKey: Keys.customX)
        defaults.set(Double(panel.frame.origin.y), forKey: Keys.customY)
        store.isHUDUndocked = true
    }

    // MARK: - 按住 ⌥ Option 鍵自動半透明＋滑鼠點擊穿透

    private func setupOptionKeyClickThroughMonitors() {
        let handler: (NSEvent) -> Void = { [weak self] event in
            Task { @MainActor [weak self] in
                self?.applyOptionPassThrough(flags: event.modifierFlags)
            }
        }
        globalFlagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: handler)
        localFlagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { event in
            handler(event)
            return event
        }
    }

    private func applyOptionPassThrough(flags: NSEvent.ModifierFlags) {
        guard let panel, panel.isVisible else { return }
        let optionOnly = flags.contains(.option) && !flags.contains(.command) && !flags.contains(.control)
        panel.ignoresMouseEvents = optionOnly
        let targetAlpha: CGFloat = optionOnly ? 0.20 : 1.0
        if abs(panel.alphaValue - targetAlpha) > 0.01 {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.12
                panel.animator().alphaValue = targetAlpha
            }
        }
    }

    private func currentTargetAlpha() -> CGFloat {
        let flags = NSEvent.modifierFlags
        let optionOnly = flags.contains(.option) && !flags.contains(.command) && !flags.contains(.control)
        return optionOnly ? 0.20 : 1.0
    }

    private func setupBindings() {
        store.$floatingHUDMode
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.evaluateVisibilityAndLayout(animated: true)
            }
            .store(in: &cancellables)
    }

    private func setupScreenParametersObserver() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshContentAndFrame(reposition: true, animated: false)
            }
        }
    }
}

// MARK: - 支援自訂滑鼠拖曳與左右鍵分流之 HostingView

private final class InteractiveHUDHostingView: NSHostingView<NotchHUDContentView> {
    var onMouseDown: ((NSEvent) -> Void)?
    var onMouseDragged: ((NSEvent) -> Void)?
    var onMouseUp: ((NSEvent) -> Void)?
    var onRightMouseUp: ((NSEvent) -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        onMouseDown?(event)
    }

    override func mouseDragged(with event: NSEvent) {
        onMouseDragged?(event)
    }

    override func mouseUp(with event: NSEvent) {
        onMouseUp?(event)
    }

    override func rightMouseUp(with event: NSEvent) {
        onRightMouseUp?(event)
    }
}

// MARK: - 動態島／微膠囊視覺視圖（貼合瀏海一體化純黑 vs 拖離獨立圓角膠囊）

struct NotchHUDContentView: View {
    let renderedImage: NSImage
    let dockedToNotch: Bool

    var body: some View {
        HStack(spacing: 0) {
            Image(nsImage: renderedImage)
                .interpolation(.high)
        }
        .padding(.horizontal, dockedToNotch ? 13 : 7)
        .frame(height: dockedToNotch ? 22 : 24)
        .background {
            if dockedToNotch {
                NotchChinShape(earRadius: 5.5, bottomRadius: 9.0)
                    .fill(Color(red: 0.02, green: 0.02, blue: 0.03))
                    .overlay(
                        NotchChinBottomStrokeShape(earRadius: 5.5, bottomRadius: 9.0)
                            .stroke(Color.white.opacity(0.16), lineWidth: 0.8)
                    )
            } else {
                RoundedRectangle(cornerRadius: 9.5, style: .continuous)
                    .fill(Color(red: 0.09, green: 0.10, blue: 0.12).opacity(0.94))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9.5, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8)
                    )
            }
        }
        .accessibilityLabel("QuotaStats 動態島額度顯示，點擊展開儀表板，按住可拖曳位置")
    }
}

/// 上緣帶流體內凹耳翼（Concave Fillet）無縫融入實體黑瀏海、下緣圓潤收邊的一體化動態島幾何
struct NotchChinShape: Shape {
    var earRadius: CGFloat = 5.5
    let bottomRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        let e = min(earRadius, min(rect.width * 0.2, rect.height * 0.45))
        let r = min(bottomRadius, min((rect.width - 2 * e) * 0.5, rect.height - e))
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        // 右上流體內凹耳翼
        if e > 0 {
            p.addQuadCurve(
                to: CGPoint(x: rect.maxX - e, y: rect.minY + e),
                control: CGPoint(x: rect.maxX - e, y: rect.minY)
            )
        }
        p.addLine(to: CGPoint(x: rect.maxX - e, y: rect.maxY - r))
        // 右下外凸圓角
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX - e - r, y: rect.maxY),
            control: CGPoint(x: rect.maxX - e, y: rect.maxY)
        )
        p.addLine(to: CGPoint(x: rect.minX + e + r, y: rect.maxY))
        // 左下外凸圓角
        p.addQuadCurve(
            to: CGPoint(x: rect.minX + e, y: rect.maxY - r),
            control: CGPoint(x: rect.minX + e, y: rect.maxY)
        )
        p.addLine(to: CGPoint(x: rect.minX + e, y: rect.minY + e))
        // 左上流體內凹耳翼
        if e > 0 {
            p.addQuadCurve(
                to: CGPoint(x: rect.minX, y: rect.minY),
                control: CGPoint(x: rect.minX + e, y: rect.minY)
            )
        }
        p.closeSubpath()
        return p
    }
}

/// 僅描繪左內凹耳、左壁、底圓角與右壁、右內凹耳微光邊框（頂邊不描線以徹底融入黑瀏海）
struct NotchChinBottomStrokeShape: Shape {
    var earRadius: CGFloat = 5.5
    let bottomRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        let inset: CGFloat = 0.4
        let e = min(earRadius, min(rect.width * 0.2, rect.height * 0.45))
        let r = min(bottomRadius, min((rect.width - 2 * e) * 0.5, rect.height - e))
        let leftWallX = rect.minX + e + inset
        let rightWallX = rect.maxX - e - inset
        let bottomY = rect.maxY - inset

        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY + inset))
        if e > 0 {
            p.addQuadCurve(
                to: CGPoint(x: leftWallX, y: rect.minY + e),
                control: CGPoint(x: leftWallX, y: rect.minY + inset)
            )
        }
        p.addLine(to: CGPoint(x: leftWallX, y: bottomY - r))
        p.addQuadCurve(
            to: CGPoint(x: leftWallX + r, y: bottomY),
            control: CGPoint(x: leftWallX, y: bottomY)
        )
        p.addLine(to: CGPoint(x: rightWallX - r, y: bottomY))
        p.addQuadCurve(
            to: CGPoint(x: rightWallX, y: bottomY - r),
            control: CGPoint(x: rightWallX, y: bottomY)
        )
        p.addLine(to: CGPoint(x: rightWallX, y: rect.minY + e))
        if e > 0 {
            p.addQuadCurve(
                to: CGPoint(x: rect.maxX, y: rect.minY + inset),
                control: CGPoint(x: rightWallX, y: rect.minY + inset)
            )
        }
        return p
    }
}
