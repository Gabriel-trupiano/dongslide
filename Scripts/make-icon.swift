// Dessine l'icône de dongslide. Usage : swift make-icon.swift dossier.iconset
import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: r, green: g, blue: b, alpha: a)
}

func draw(size s: CGFloat) {
    let tile = NSRect(x: s * 0.1, y: s * 0.1, width: s * 0.8, height: s * 0.8)
    let shape = NSBezierPath(roundedRect: tile, xRadius: s * 0.18, yRadius: s * 0.18)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = color(0.5, 0.1, 0.3, 0.4)
    shadow.shadowBlurRadius = s * 0.03
    shadow.shadowOffset = NSSize(width: 0, height: -s * 0.012)
    shadow.set()
    color(0.95, 0.7, 0.83).setFill()
    shape.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(colorsAndLocations:
        (color(1, 0.97, 0.99), 0), (color(0.98, 0.76, 0.87), 0.3), (color(0.89, 0.50, 0.70), 0.5),
        (color(1, 0.88, 0.94), 0.55), (color(0.95, 0.66, 0.81), 1))!.draw(in: shape, angle: -80)
    color(1, 1, 1, 0.85).setStroke()
    shape.lineWidth = s * 0.012
    shape.stroke()

    // Deux bords à faire glisser, à des hauteurs différentes.
    for (x, level) in [(0.27, 0.68), (0.65, 0.4)] as [(CGFloat, CGFloat)] {
        let track = NSRect(x: s * x, y: s * 0.24, width: s * 0.08, height: s * 0.52)
        let groove = NSBezierPath(roundedRect: track, xRadius: s * 0.04, yRadius: s * 0.04)
        color(0.45, 0.08, 0.28, 0.28).setFill()
        groove.fill()
        var filled = track
        filled.size.height *= level
        NSGradient(starting: color(0.80, 0.12, 0.46), ending: color(1, 0.42, 0.70))!.draw(
            in: NSBezierPath(roundedRect: filled, xRadius: s * 0.04, yRadius: s * 0.04), angle: 90)
        let d = s * 0.17
        let knob = NSBezierPath(ovalIn: NSRect(x: track.midX - d / 2, y: filled.maxY - d / 2, width: d, height: d))
        NSGradient(colors: [.white, color(0.97, 0.78, 0.88), color(1, 0.93, 0.97)])!.draw(in: knob, angle: -90)
        color(0.75, 0.25, 0.5, 0.5).setStroke()
        knob.lineWidth = s * 0.006
        knob.stroke()
    }
}

for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        draw(size: CGFloat(pixels))
        let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
    }
}
