// SPDX-License-Identifier: GPL-3.0-only
import AppKit

let image = NSImage(contentsOfFile: "macos/quota-icon.svg")!
for points in [16, 32, 128, 256, 512] {
    for factor in 1...2 {
        let width = points * factor
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: width,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                      isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        image.draw(in: NSRect(x: 0, y: 0, width: width, height: width))
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(points)x\(points)" + (factor == 2 ? "@2x" : "") + ".png"
        let folder = URL(fileURLWithPath: CommandLine.arguments[1])
        try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
    }
}
