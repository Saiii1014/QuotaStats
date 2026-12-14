import AppKit
import SwiftUI

/// 原生雙模式語意色彩與排版規範（確保深淺色模式皆符合 ≥4.5:1 文字對比度）
enum QuotaPalette {
    // 額度健康色（進度軌實心色棒與圖示用）
    static func healthyFill(isDark: Bool) -> Color {
        isDark
            ? Color(red: 0.18, green: 0.80, blue: 0.71) // #2ECCB5
            : Color(red: 0.05, green: 0.56, blue: 0.51) // #0D8F82
    }

    // 青翠底襯上的高對比專用文字色（確保疊於半透明青翠膠囊底上深淺模式對比度皆 ≥ 6.8:1，遠超 WCAG 4.5:1）
    static func accentBadgeText(isDark: Bool) -> Color {
        isDark
            ? Color(red: 0.42, green: 0.94, blue: 0.85) // #6BF0D9
            : Color(red: 0.02, green: 0.36, blue: 0.32) // #055C52
    }

    static func warningFill(isDark: Bool) -> Color {
        isDark
            ? Color(red: 0.96, green: 0.65, blue: 0.14) // #F5A624
            : Color(red: 0.80, green: 0.42, blue: 0.02) // #CC6B05
    }

    static func criticalFill(isDark: Bool) -> Color {
        isDark
            ? Color(red: 0.97, green: 0.38, blue: 0.38) // #F86161
            : Color(red: 0.82, green: 0.15, blue: 0.18) // #D1262E
    }

    static func meterFill(for severity: QuotaSeverity, isDark: Bool) -> Color {
        switch severity {
        case .healthy: return healthyFill(isDark: isDark)
        case .warning: return warningFill(isDark: isDark)
        case .critical: return criticalFill(isDark: isDark)
        }
    }

    static func statusTextColor(for severity: QuotaSeverity, isOverPace: Bool, isDark: Bool) -> Color {
        if severity == .critical {
            return isDark
                ? Color(red: 0.99, green: 0.52, blue: 0.52)
                : Color(red: 0.72, green: 0.11, blue: 0.14)
        }
        if severity == .warning || isOverPace {
            return isDark
                ? Color(red: 0.98, green: 0.74, blue: 0.26)
                : Color(red: 0.64, green: 0.33, blue: 0.00)
        }
        return isDark
            ? Color(red: 0.42, green: 0.86, blue: 0.78)
            : Color(red: 0.04, green: 0.46, blue: 0.42)
    }

    // Antigravity 專案分段比例色（維持 OWN-WORLD 冷銀石墨中性色階，與 Codex 青翠色高對比區隔且不引入色盤外彩度）
    static func agySegmentFill(isDark: Bool) -> Color {
        isDark
            ? Color(white: 0.72)
            : Color(white: 0.38)
    }

    // 高對比輔助文字色（深色與淺色皆確保對比度 ≥ 4.7:1，避免系統預設 tertiary 過淡）
    static func mutedText(isDark: Bool) -> Color {
        isDark
            ? Color(white: 0.74)
            : Color(white: 0.34)
    }

    static func subtleText(isDark: Bool) -> Color {
        isDark
            ? Color(white: 0.64)
            : Color(white: 0.40)
    }

    static func trackBackground(isDark: Bool) -> Color {
        isDark
            ? Color.white.opacity(0.12)
            : Color.black.opacity(0.085)
    }

    static func overPaceGapFill(severity: QuotaSeverity, isDark: Bool) -> Color {
        if severity == .critical {
            return isDark
                ? Color(red: 0.97, green: 0.38, blue: 0.38).opacity(0.24)
                : Color(red: 0.82, green: 0.15, blue: 0.18).opacity(0.16)
        }
        return isDark
            ? Color(red: 0.96, green: 0.65, blue: 0.14).opacity(0.22)
            : Color(red: 0.80, green: 0.42, blue: 0.02).opacity(0.15)
    }

    static func chromeSurface(isDark: Bool) -> Color {
        isDark
            ? Color(red: 0.13, green: 0.14, blue: 0.16).opacity(0.75)
            : Color(red: 0.94, green: 0.95, blue: 0.96).opacity(0.85)
    }

    static func canvasFallback(isDark: Bool) -> Color {
        isDark
            ? Color(red: 0.10, green: 0.11, blue: 0.13)
            : Color(red: 0.98, green: 0.985, blue: 0.99)
    }

    static func hairline(isDark: Bool) -> Color {
        isDark
            ? Color.white.opacity(0.10)
            : Color.black.opacity(0.09)
    }

    static func badgeBackground(isDark: Bool) -> Color {
        isDark
            ? Color.white.opacity(0.10)
            : Color.black.opacity(0.065)
    }

    // MARK: - AppKit Menu Bar 專用色

    static func nsMenuBarAccent(
        severity: QuotaSeverity,
        alwaysColorize: Bool,
        isDarkMenuBar: Bool
    ) -> NSColor {
        switch severity {
        case .critical:
            return isDarkMenuBar
                ? NSColor(srgbRed: 1.0, green: 0.36, blue: 0.36, alpha: 1.0)
                : NSColor(srgbRed: 0.82, green: 0.12, blue: 0.15, alpha: 1.0)
        case .warning:
            return isDarkMenuBar
                ? NSColor(srgbRed: 0.99, green: 0.70, blue: 0.18, alpha: 1.0)
                : NSColor(srgbRed: 0.80, green: 0.42, blue: 0.00, alpha: 1.0)
        case .healthy:
            if alwaysColorize {
                return isDarkMenuBar
                    ? NSColor(srgbRed: 0.20, green: 0.84, blue: 0.72, alpha: 1.0)
                    : NSColor(srgbRed: 0.04, green: 0.55, blue: 0.48, alpha: 1.0)
            } else {
                return isDarkMenuBar
                    ? NSColor(calibratedWhite: 1.0, alpha: 0.95)
                    : NSColor(calibratedWhite: 0.06, alpha: 0.92)
            }
        }
    }
}

/// 原生 macOS 毛玻璃底層封裝
struct PopoverVisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
