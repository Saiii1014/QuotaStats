import AppKit
import Foundation

enum StatusBarRenderer {
    /// 依據當前啟用的平台清單與外觀，繪製視網膜像素對齊的 Stats.app 風格多欄 Menu Bar 影像
    static func renderStatusImage(
        items: [QuotaStore.MenuBarMetricSummary],
        style: MenuBarWidgetStyle,
        alwaysColorize: Bool,
        isDarkMenuBar: Bool
    ) -> NSImage {
        let height: CGFloat = 22.0

        // 防呆保護：若使用者將所有平台皆取消勾選，顯示一顆原生儀表圖示確保仍可點開面板
        if items.isEmpty {
            let fallbackSize = NSSize(width: 22, height: height)
            let img = NSImage(size: fallbackSize, flipped: false) { rect in
                if let sym = NSImage(systemSymbolName: "gauge.with.dots.needle.67percent", accessibilityDescription: "QuotaStats") {
                    let config = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .semibold)
                    let configured = sym.withSymbolConfiguration(config) ?? sym
                    let s = configured.size
                    let drawRect = NSRect(
                        x: (rect.width - s.width) * 0.5,
                        y: (rect.height - s.height) * 0.5,
                        width: s.width,
                        height: s.height
                    )
                    configured.draw(in: drawRect)
                }
                return true
            }
            img.isTemplate = true
            return img
        }

        let sidePad: CGFloat = items.count >= 3 ? 3.5 : 4.0
        let dividerSpace: CGFloat = items.count >= 3 ? 7.5 : 9.0

        let cellWidths: [CGFloat] = items.map { item in
            measureCellWidth(for: item, style: style)
        }

        let totalCellsWidth = cellWidths.reduce(0, +)
        let totalWidth = sidePad * 2 + totalCellsWidth + dividerSpace * CGFloat(max(items.count - 1, 0))
        let size = NSSize(width: ceil(totalWidth), height: height)

        let image = NSImage(size: size, flipped: true) { _ in
            let primaryInk = isDarkMenuBar
                ? NSColor(calibratedWhite: 1.0, alpha: 0.95)
                : NSColor(calibratedWhite: 0.06, alpha: 0.92)
            let secondaryInk = isDarkMenuBar
                ? NSColor(calibratedWhite: 1.0, alpha: 0.68)
                : NSColor(calibratedWhite: 0.08, alpha: 0.65)
            let trackInk = isDarkMenuBar
                ? NSColor(calibratedWhite: 1.0, alpha: 0.20)
                : NSColor(calibratedWhite: 0.0, alpha: 0.16)
            let dividerInk = isDarkMenuBar
                ? NSColor(calibratedWhite: 1.0, alpha: 0.18)
                : NSColor(calibratedWhite: 0.0, alpha: 0.14)

            var currentX = sidePad
            for (index, item) in items.enumerated() {
                let cWidth = cellWidths[index]
                let cellRect = NSRect(x: currentX, y: 0, width: cWidth, height: height)

                let accent = QuotaPalette.nsMenuBarAccent(
                    severity: item.severity,
                    alwaysColorize: alwaysColorize,
                    isDarkMenuBar: isDarkMenuBar
                )
                let valueInk = (item.severity != .healthy) ? accent : primaryInk

                switch style {
                case .barWithText:
                    drawBarWithTextCell(
                        item: item,
                        in: cellRect,
                        tagColor: secondaryInk,
                        valueColor: valueInk,
                        trackColor: trackInk,
                        fillColor: accent
                    )
                case .compactText:
                    drawCompactTextCell(
                        item: item,
                        in: cellRect,
                        tagColor: secondaryInk,
                        valueColor: valueInk,
                        dotColor: (item.severity != .healthy || alwaysColorize) ? accent : nil
                    )
                case .ringWithText:
                    drawRingWithTextCell(
                        item: item,
                        in: cellRect,
                        tagColor: secondaryInk,
                        valueColor: valueInk,
                        trackColor: trackInk,
                        ringColor: accent
                    )
                }

                // 兩欄之間的微縮分隔線
                if index < items.count - 1 {
                    let divX = floor(currentX + cWidth + dividerSpace * 0.5) + 0.5
                    let path = NSBezierPath()
                    path.move(to: NSPoint(x: divX, y: 5.0))
                    path.line(to: NSPoint(x: divX, y: height - 5.0))
                    path.lineWidth = 1.0
                    dividerInk.setStroke()
                    path.stroke()
                }
                currentX += cWidth + dividerSpace
            }
            return true
        }

        // 我們已手動精準適配深淺色 Menu Bar 與紅黃警示色，因此關閉 template 避免警示色被洗掉
        image.isTemplate = false
        return image
    }

    // MARK: - 樣式 1：Stats 經典雙行微縮＋迷你進度條

    private static func drawBarWithTextCell(
        item: QuotaStore.MenuBarMetricSummary,
        in rect: NSRect,
        tagColor: NSColor,
        valueColor: NSColor,
        trackColor: NSColor,
        fillColor: NSColor
    ) {
        let tagFont = NSFont.systemFont(ofSize: 7.5, weight: .bold)
        let valFont = NSFont.monospacedDigitSystemFont(ofSize: 8.5, weight: .semibold)

        let tagAttrs: [NSAttributedString.Key: Any] = [
            .font: tagFont,
            .foregroundColor: tagColor,
            .kern: 0.2
        ]
        let valText = formatPercentText(item)
        let valAttrs: [NSAttributedString.Key: Any] = [
            .font: valFont,
            .foregroundColor: valueColor
        ]

        let tagStr = NSAttributedString(string: item.tag, attributes: tagAttrs)
        let valStr = NSAttributedString(string: valText, attributes: valAttrs)

        tagStr.draw(at: NSPoint(x: rect.minX, y: 2.5))
        let valSize = valStr.size()
        valStr.draw(at: NSPoint(x: rect.maxX - valSize.width, y: 2.0))

        // 下排迷你膠囊進度軌
        let barRect = NSRect(x: rect.minX, y: 14.5, width: rect.width, height: 3.6)
        let trackPath = NSBezierPath(roundedRect: barRect, xRadius: 1.8, yRadius: 1.8)
        trackColor.setFill()
        trackPath.fill()

        if item.percent != nil {
            let frac = CGFloat(min(max(item.fraction, 0.0), 1.0))
            let fillW = frac > 0 ? max(barRect.width * frac, 3.6) : 0
            if fillW > 0 {
                let fillRect = NSRect(x: barRect.minX, y: barRect.minY, width: min(fillW, barRect.width), height: barRect.height)
                let fillPath = NSBezierPath(roundedRect: fillRect, xRadius: 1.8, yRadius: 1.8)
                fillColor.setFill()
                fillPath.fill()
            }
        }
    }

    // MARK: - 樣式 2：極簡上下雙行百分比

    private static func drawCompactTextCell(
        item: QuotaStore.MenuBarMetricSummary,
        in rect: NSRect,
        tagColor: NSColor,
        valueColor: NSColor,
        dotColor: NSColor?
    ) {
        let tagFont = NSFont.systemFont(ofSize: 7.5, weight: .bold)
        let valFont = NSFont.monospacedDigitSystemFont(ofSize: 10.0, weight: .semibold)

        let tagStr = NSAttributedString(string: item.tag, attributes: [
            .font: tagFont,
            .foregroundColor: tagColor,
            .kern: 0.3
        ])
        let valStr = NSAttributedString(string: formatPercentText(item), attributes: [
            .font: valFont,
            .foregroundColor: valueColor
        ])

        let tagSize = tagStr.size()
        let valSize = valStr.size()

        if let dotColor {
            let totalTagW = 4.5 + tagSize.width
            let startX = rect.midX - totalTagW * 0.5
            let dotRect = NSRect(x: startX, y: 3.8, width: 3.2, height: 3.2)
            dotColor.setFill()
            NSBezierPath(ovalIn: dotRect).fill()
            tagStr.draw(at: NSPoint(x: startX + 4.5, y: 1.2))
        } else {
            tagStr.draw(at: NSPoint(x: rect.midX - tagSize.width * 0.5, y: 1.2))
        }

        valStr.draw(at: NSPoint(x: rect.midX - valSize.width * 0.5, y: 9.8))
    }

    // MARK: - 樣式 3：迷你圓環＋雙行文字

    private static func drawRingWithTextCell(
        item: QuotaStore.MenuBarMetricSummary,
        in rect: NSRect,
        tagColor: NSColor,
        valueColor: NSColor,
        trackColor: NSColor,
        ringColor: NSColor
    ) {
        let ringDiameter: CGFloat = 13.0
        let lineWidth: CGFloat = 2.2
        let center = NSPoint(x: rect.minX + ringDiameter * 0.5 + 1.0, y: rect.midY)
        let radius = (ringDiameter - lineWidth) * 0.5

        let bgRing = NSBezierPath()
        bgRing.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
        bgRing.lineWidth = lineWidth
        trackColor.setStroke()
        bgRing.stroke()

        if item.percent != nil && item.fraction > 0.005 {
            // flipped 座標系中，-90 度為正上方 12 點鐘方向，順時針增加角度
            let startAngle: CGFloat = -90.0
            let sweep = CGFloat(min(max(item.fraction, 0.0), 1.0)) * 360.0
            let fgRing = NSBezierPath()
            fgRing.appendArc(
                withCenter: center,
                radius: radius,
                startAngle: startAngle,
                endAngle: startAngle + sweep,
                clockwise: false
            )
            fgRing.lineWidth = lineWidth
            fgRing.lineCapStyle = .round
            ringColor.setStroke()
            fgRing.stroke()
        }

        let textX = rect.minX + ringDiameter + 4.0
        let tagStr = NSAttributedString(string: item.tag, attributes: [
            .font: NSFont.systemFont(ofSize: 7.2, weight: .bold),
            .foregroundColor: tagColor,
            .kern: 0.2
        ])
        let valStr = NSAttributedString(string: formatPercentText(item), attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 9.2, weight: .semibold),
            .foregroundColor: valueColor
        ])

        tagStr.draw(at: NSPoint(x: textX, y: 2.0))
        valStr.draw(at: NSPoint(x: textX, y: 10.0))
    }

    private static func measureCellWidth(
        for item: QuotaStore.MenuBarMetricSummary,
        style: MenuBarWidgetStyle
    ) -> CGFloat {
        let valText = formatPercentText(item)
        switch style {
        case .barWithText:
            let tagW = (item.tag as NSString).size(withAttributes: [
                .font: NSFont.systemFont(ofSize: 7.5, weight: .bold),
                .kern: 0.2
            ]).width
            let valW = (valText as NSString).size(withAttributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 8.5, weight: .semibold)
            ]).width
            // 保證標籤與 100% 三位數之間至少有 5.5pt 清晰呼吸間距
            return max(46.0, ceil(tagW + valW + 5.5))
        case .compactText:
            let valW = (valText as NSString).size(withAttributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 10.0, weight: .semibold)
            ]).width
            return max(33.0, ceil(valW + 4.0))
        case .ringWithText:
            let valW = (valText as NSString).size(withAttributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 9.2, weight: .semibold)
            ]).width
            return max(48.0, ceil(17.0 + valW + 2.0))
        }
    }

    private static func formatPercentText(_ item: QuotaStore.MenuBarMetricSummary) -> String {
        if let pct = item.percent {
            return "\(pct)%"
        }
        return item.hasError ? "!" : "--"
    }
}
