// SPDX-License-Identifier: GPL-3.0-only
import AppKit

enum SizeChoice: Int, CaseIterable {
    case automatic = 0, small = 48, medium = 54, large = 64

    func width(for screen: NSSize) -> CGFloat {
        if self != .automatic { return CGFloat(rawValue) }
        // Work in logical points. Retina backing pixels must not double the size.
        return min(64, max(48, (min(screen.height, screen.width) / 31).rounded() * 2))
    }

    var title: String {
        switch self {
        case .automatic: return "自动（跟随屏幕）"
        case .small: return "小"
        case .medium: return "中"
        case .large: return "大（原版）"
        }
    }

    func frame(at origin: NSPoint, in bounds: NSRect) -> NSRect {
        let w = width(for: bounds.size)
        let x = max(bounds.minX, min(origin.x, bounds.maxX - w))
        let y = max(bounds.minY, min(origin.y, bounds.maxY - w * 2))
        return NSRect(x: x, y: y, width: w, height: w * 2)
    }
}

private func rgb(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
}

func batteryColor(_ remaining: Double?) -> Int {
    guard let value = remaining else { return 0x98a2ad }
    return value < 20 ? 0xe05a55 : value <= 50 ? 0xc28a22 : 0x248566
}

final class Widget: NSView {
    var quota: Quota?
    var problem: QueryError?
    var dark = false
    var onDrop: (() -> Void)?
    var previewTime: TimeInterval?
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    private var offset: NSPoint?
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            rightMouseDown(with: event)
            return
        }
        NSCursor.closedHand.push()
        offset = event.locationInWindow
    }
    override func mouseDragged(with event: NSEvent) {
        guard let offset else { return }
        let point = NSEvent.mouseLocation
        window?.setFrameOrigin(NSPoint(x: point.x - offset.x, y: point.y - offset.y))
    }
    override func mouseUp(with event: NSEvent) {
        guard offset != nil else { return }
        offset = nil
        NSCursor.pop()
        onDrop?()
    }

    override func rightMouseDown(with event: NSEvent) {
        if let menu { NSMenu.popUpContextMenu(menu, with: event, for: self) }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let scale = bounds.width / 64
        NSGraphicsContext.current?.cgContext.scaleBy(x: scale, y: scale)
        let body = NSBezierPath(roundedRect: NSRect(x: 6, y: 5, width: 52, height: 116),
                                xRadius: 26, yRadius: 26)
        rgb(dark ? 0x26292c : 0xfcfdfc).setFill()
        body.fill()
        rgb(dark ? 0x464b4f : 0xdde3df).setStroke()
        body.stroke()
        rgb(dark ? 0x44494c : 0xe9edea).setFill()
        NSRect(x: 20, y: 62.5, width: 24, height: 1).fill()
        let first = quota?.five_hour ?? Window()
        let weekly = quota?.weekly ?? Window()
        drawRow(first, first.countdown(now: previewTime ?? Date().timeIntervalSince1970), top: 13)
        drawRow(weekly, weekly.date(), top: 68)
    }

    private func drawRow(_ item: Window, _ label: String, top: CGFloat) {
        func text(_ string: String, center: CGFloat, size: CGFloat, weight: NSFont.Weight, color: NSColor) {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight),
                .foregroundColor: color
            ]
            let dimensions = string.size(withAttributes: attrs)
            string.draw(at: NSPoint(x: 32 - dimensions.width / 2, y: top + center - dimensions.height / 2),
                        withAttributes: attrs)
        }
        text(label, center: 8, size: 11, weight: .medium, color: rgb(dark ? 0xbfc8c2 : 0x59685f))
        let tint = rgb(batteryColor(problem == nil ? item.remaining : nil))
        tint.set()
        let battery = NSBezierPath(roundedRect: NSRect(x: 16, y: top + 17, width: 30, height: 11),
                                   xRadius: 2.5, yRadius: 2.5)
        battery.lineWidth = 1.3
        battery.stroke()
        NSBezierPath(roundedRect: NSRect(x: 47, y: top + 20, width: 2, height: 5), xRadius: 1, yRadius: 1).fill()
        if let remaining = item.remaining {
            if remaining > 0 {
                NSBezierPath(roundedRect: NSRect(x: 18, y: top + 19, width: 26 * remaining / 100, height: 7),
                             xRadius: 1, yRadius: 1).fill()
            }
        } else {
            NSRect(x: 26, y: top + 22, width: 9, height: 1).fill()
        }
        text(item.percentage, center: 38, size: 13, weight: .semibold,
             color: problem == nil ? rgb(dark ? 0xedf2ee : 0x25372c) : tint)
    }
}

// Render the actual view with fixed sample values, independent of the account.
func renderPreview(to url: URL) throws {
    let view = Widget(frame: NSRect(x: 0, y: 0, width: 64, height: 128))
    let now = Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 20, hour: 12))!
    view.previewTime = now.timeIntervalSince1970
    view.quota = .demo(now: now.timeIntervalSince1970)
    let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 256, pixelsHigh: 512,
                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                 isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    image.size = view.frame.size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
    let transform = NSAffineTransform()
    transform.translateX(by: 0, yBy: 128)
    transform.scaleX(by: 1, yBy: -1)
    transform.concat()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: NSGraphicsContext.current!.cgContext, flipped: true)
    view.draw(view.bounds)
    NSGraphicsContext.restoreGraphicsState()
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try image.representation(using: .png, properties: [:])!.write(to: url)
}
