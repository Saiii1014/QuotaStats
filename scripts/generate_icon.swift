import AppKit
import Foundation

let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"
let size: CGFloat = 1024
let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: Int(size),
    pixelsHigh: Int(size),
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

// macOS 標準圖示留白與圓角底座
let pad: CGFloat = 100
let cardRect = NSRect(x: pad, y: pad, width: size - pad * 2, height: size - pad * 2)
let radius: CGFloat = 186

let bgPath = NSBezierPath(roundedRect: cardRect, xRadius: radius, yRadius: radius)
let bgGradient = NSGradient(colors: [
    NSColor(srgbRed: 0.14, green: 0.16, blue: 0.19, alpha: 1.0),
    NSColor(srgbRed: 0.08, green: 0.09, blue: 0.11, alpha: 1.0)
])!
bgGradient.draw(in: bgPath, angle: -90)

// 細膩內邊框高光
NSColor(calibratedWhite: 1.0, alpha: 0.12).setStroke()
bgPath.lineWidth = 6
bgPath.stroke()

func drawMeterBar(y: CGFloat, fraction: CGFloat, markerFrac: CGFloat, color: NSColor) {
    let trackX: CGFloat = 216
    let trackW: CGFloat = size - trackX * 2
    let trackH: CGFloat = 76
    let trackRect = NSRect(x: trackX, y: y, width: trackW, height: trackH)

    // 底槽
    NSColor(calibratedWhite: 1.0, alpha: 0.11).setFill()
    NSBezierPath(roundedRect: trackRect, xRadius: 38, yRadius: 38).fill()

    // 額度填充棒
    let fillRect = NSRect(x: trackX, y: y, width: trackW * fraction, height: trackH)
    color.setFill()
    NSBezierPath(roundedRect: fillRect, xRadius: 38, yRadius: 38).fill()

    // 時間基準刻度游標針
    let markerX = trackX + trackW * markerFrac
    let outerPin = NSRect(x: markerX - 16, y: y - 24, width: 32, height: trackH + 48)
    NSColor(srgbRed: 0.08, green: 0.09, blue: 0.11, alpha: 0.9).setFill()
    NSBezierPath(roundedRect: outerPin, xRadius: 16, yRadius: 16).fill()

    let innerPin = NSRect(x: markerX - 8, y: y - 16, width: 16, height: trackH + 32)
    NSColor(calibratedWhite: 0.96, alpha: 1.0).setFill()
    NSBezierPath(roundedRect: innerPin, xRadius: 8, yRadius: 8).fill()
}

// 上軌（Codex 風格青翠軌）與下軌（Antigravity 雙重配速軌）
drawMeterBar(
    y: 556,
    fraction: 0.78,
    markerFrac: 0.54,
    color: NSColor(srgbRed: 0.17, green: 0.80, blue: 0.70, alpha: 1.0)
)

drawMeterBar(
    y: 372,
    fraction: 0.44,
    markerFrac: 0.66,
    color: NSColor(srgbRed: 0.96, green: 0.65, blue: 0.15, alpha: 1.0)
)

NSGraphicsContext.restoreGraphicsState()

let pngData = rep.representation(using: .png, properties: [:])!
try! pngData.write(to: URL(fileURLWithPath: outPath))
