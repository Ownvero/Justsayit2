import AppKit

// A voice print cut into a speech mark. Draw at the actual size of each icns member.
func icon(pixels: Int) throws -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                  samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                  bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    let scale = CGFloat(pixels) / 1024
    context.cgContext.scaleBy(x: scale, y: scale)
    NSColor(srgbRed: 0.02, green: 0.35, blue: 0.31, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 84, y: 84, width: 856, height: 856), xRadius: 200, yRadius: 200).fill()
    NSColor(srgbRed: 0.87, green: 1, blue: 0.95, alpha: 1).setFill()
    let heights: [CGFloat] = [160, 336, 516, 280, 408, 188]
    for (i,h) in heights.enumerated() {
        let x = 217 + 104 * i
        let tail: CGFloat = i == 2 ? 60 : 0
        NSBezierPath(roundedRect: NSRect(x: CGFloat(x), y: 540-h/2-tail, width: 70, height: h+tail),
                     xRadius: 35, yRadius: 35).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])!
}
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try icon(pixels: size * scale).write(to: folder.appendingPathComponent(name))
    }
}
