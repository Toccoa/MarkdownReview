import AppKit

// Coordinates in this file are points from the lower left. Finder supplies both
// icons and their localized labels, so only the artwork and arrow go in the image.
let output = URL(fileURLWithPath: CommandLine.arguments[1])
let lake = URL(fileURLWithPath: "Packaging/Peaks.svg")
guard let landscape = NSImage(contentsOf: lake) else {
    fatalError("无法读取群峰插画")
}
let ink = NSColor(srgbRed: 0.09, green: 0.21, blue: 0.36, alpha: 1)
let sky = NSColor(srgbRed: 0.68, green: 0.80, blue: 0.88, alpha: 1)

func centered(_ text: String, font: NSFont, y: CGFloat, color: NSColor) {
    let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
    let width = text.size(withAttributes: attributes).width
    text.draw(at: CGPoint(x: (700 - width) / 2, y: y), withAttributes: attributes)
}

for scale in [1, 2] {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 700 * scale,
        pixelsHigh: 480 * scale, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.current = context
    context.cgContext.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
    context.imageInterpolation = .high
    sky.setFill()
    NSRect(x: 0, y: 0, width: 700, height: 480).fill()
    landscape.draw(in: NSRect(x: 0, y: 0, width: 700, height: 230))
    let paper = NSColor(srgbRed: 0.98, green: 0.98, blue: 0.96, alpha: 1)
    let haze = NSColor(srgbRed: 0.89, green: 0.94, blue: 0.97, alpha: 1)
    NSGradient(colors: [haze.withAlphaComponent(0), haze, paper])!
        .draw(in: NSRect(x: 0, y: 178, width: 700, height: 302), angle: 90)

    centered("墨 页", font: NSFont(name: "Songti SC Bold", size: 36) ?? .systemFont(ofSize: 34, weight: .semibold),
             y: 407, color: ink)
    centered("将墨页拖入右侧的「应用程序」文件夹", font: .systemFont(ofSize: 15, weight: .medium),
             y: 378, color: ink.withAlphaComponent(0.82))

    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 301, y: 304))
    arrow.line(to: NSPoint(x: 399, y: 304))
    arrow.move(to: NSPoint(x: 384, y: 318))
    arrow.line(to: NSPoint(x: 399, y: 304))
    arrow.line(to: NSPoint(x: 384, y: 290))
    arrow.lineWidth = 3.5
    arrow.lineJoinStyle = .round
    arrow.lineCapStyle = .round
    ink.withAlphaComponent(0.7).setStroke()
    arrow.stroke()
    NSGraphicsContext.restoreGraphicsState()
    let name = scale == 1 ? "Lake.png" : "Lake@2x.png"
    try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(name))
}
