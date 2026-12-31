// Render the same monitor and phone mark as the Android launcher at native sizes.
import AppKit

let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let mint = NSColor(srgbRed: 0.39, green: 0.91, blue: 0.82, alpha: 1)
let ocean = NSColor(srgbRed: 0.05, green: 0.12, blue: 0.21, alpha: 1)
let sky = NSColor(srgbRed: 0.11, green: 0.29, blue: 0.34, alpha: 1)

func line(_ a: CGPoint, _ b: CGPoint, width: CGFloat, color: NSColor) {
    let path = NSBezierPath()
    color.setStroke()
    path.lineWidth = width
    path.lineCapStyle = .round
    path.move(to: a)
    path.line(to: b)
    path.stroke()
}

for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let size = base * scale
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let graphics = NSGraphicsContext(bitmapImageRep: rep) else { fatalError("Missing bitmap context") }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        graphics.cgContext.scaleBy(x: CGFloat(size) / 108, y: CGFloat(size) / 108)
        let icon = NSBezierPath(roundedRect: NSRect(x: 10, y: 10, width: 88, height: 88), xRadius: 20, yRadius: 20)
        let shadow = NSShadow()
        shadow.shadowOffset = NSSize(width: 0, height: -2)
        shadow.shadowBlurRadius = 3
        shadow.shadowColor = .black.withAlphaComponent(0.25)
        NSGraphicsContext.saveGraphicsState()
        shadow.set()
        ocean.setFill()
        icon.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGradient(starting: ocean, ending: sky)?.draw(in: icon, angle: 62)
        NSColor.white.withAlphaComponent(0.16).setStroke()
        icon.lineWidth = 0.8
        icon.stroke()
        let monitor = NSBezierPath(roundedRect: NSRect(x: 24, y: 42, width: 52, height: 35), xRadius: 5, yRadius: 5)
        mint.setStroke()
        monitor.lineWidth = base == 16 ? 6 : 5
        monitor.stroke()
        line(CGPoint(x: 42, y: 42), CGPoint(x: 42, y: 32), width: 5, color: mint)
        line(CGPoint(x: 33, y: 32), CGPoint(x: 51, y: 32), width: 5, color: mint)
        let phone = NSBezierPath(roundedRect: NSRect(x: 60, y: 28, width: 23, height: 37), xRadius: 6, yRadius: 6)
        ocean.setFill()
        phone.fill()
        ocean.setStroke()
        phone.lineWidth = 11
        phone.stroke()
        NSColor.white.setStroke()
        phone.lineWidth = base == 16 ? 5 : 4
        phone.stroke()
        if base > 16 { line(CGPoint(x: 69, y: 34), CGPoint(x: 74, y: 34), width: 2.5, color: .white) }
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(base)x\(base)" + (scale == 2 ? "@2x" : "") + ".png"
        try rep.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(name))
    }
}
