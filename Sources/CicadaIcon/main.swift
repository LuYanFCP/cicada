import AppKit

let papyrus = NSColor(srgbRed: 0.98, green: 0.965, blue: 0.933, alpha: 1)
let indigo = NSColor(srgbRed: 0.106, green: 0.173, blue: 0.294, alpha: 1)

enum CicadaLogo {
    static let indigo = rgb(0x1B2C4B)
    static let gold = rgb(0xC98B2B)
    static let slate = rgb(0x4C6691)
    static let papyrusLight = rgb(0xFAF6EE)

    static func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }

    static func gradient(_ stops: [(UInt32, CGFloat)], at locations: [CGFloat]) -> CGGradient {
        CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: stops.map { rgb($0.0, $0.1) } as CFArray,
                   locations: locations)!
    }

    static func drawSymbol(_ c: CGContext, primary: CGColor, sun: CGColor, wave: CGColor) {
        let center = CGPoint(x: 50, y: 45.5)
        c.saveGState()
        c.setLineCap(.round)
        c.setLineJoin(.round)

        c.setFillColor(sun)
        c.addEllipse(in: CGRect(x: center.x - 13.8, y: center.y - 13.8, width: 27.6, height: 27.6))
        c.fillPath()

        c.setStrokeColor(primary)
        c.setLineWidth(6.4)
        c.addArc(center: center, radius: 26.8, startAngle: -0.12 * .pi, endAngle: 1.12 * .pi, clockwise: false)
        c.strokePath()

        c.setStrokeColor(wave)
        c.setLineWidth(4.5)
        c.addArc(center: center, radius: 38.5, startAngle: -0.22 * .pi, endAngle: 0.22 * .pi, clockwise: false)
        c.strokePath()
        c.addArc(center: center, radius: 38.5, startAngle: 0.78 * .pi, endAngle: 1.22 * .pi, clockwise: false)
        c.strokePath()

        c.setStrokeColor(primary)
        c.setLineWidth(5.2)
        c.move(to: CGPoint(x: 40.5, y: 82))
        c.addLine(to: CGPoint(x: 59.5, y: 82))
        c.strokePath()
        c.restoreGState()
    }

    static func drawIcon(_ c: CGContext, unit: CGFloat) {
        c.saveGState()
        let box = CGPath(roundedRect: CGRect(x: 0, y: 0, width: 100, height: 100), cornerWidth: 23, cornerHeight: 23, transform: nil)
        c.addPath(box)
        c.clip()
        c.drawLinearGradient(gradient([(0xFAF6EE, 1), (0xEAE0CE, 1)], at: [0, 1]),
                             start: .zero, end: CGPoint(x: 0, y: 100), options: [])
        let glowCenter = CGPoint(x: 50, y: 44)
        c.drawRadialGradient(gradient([(0xD8A03F, 0.20), (0xD8A03F, 0)], at: [0, 1]),
                             startCenter: glowCenter, startRadius: 0, endCenter: glowCenter, endRadius: 52, options: [])

        c.saveGState()
        c.translateBy(x: 7, y: 7)
        c.scaleBy(x: 0.86, y: 0.86)
        drawSymbol(c, primary: indigo, sun: gold, wave: slate)
        c.restoreGState()

        c.addPath(CGPath(roundedRect: CGRect(x: 0.75, y: 0.75, width: 98.5, height: 98.5), cornerWidth: 22.25, cornerHeight: 22.25, transform: nil))
        c.setStrokeColor(rgb(0x1B2C4B, 0.11))
        c.setLineWidth(1.5)
        c.strokePath()
        c.restoreGState()
    }
}

func render(_ px: Int, dev: Bool, ios: Bool = false) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px) / 1024
    let body = ios ? NSRect(x: -80 * s, y: -80 * s, width: 1184 * s, height: 1184 * s) : NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let squircle = ios ? NSBezierPath(rect: NSRect(x: 0, y: 0, width: 1024 * s, height: 1024 * s))
        : NSBezierPath(roundedRect: body, xRadius: 185 * s, yRadius: 185 * s)
    if !ios {
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 20 * s
        shadow.shadowOffset = NSSize(width: 0, height: -8 * s)
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.20)
        shadow.set()
    }
    papyrus.setFill()
    squircle.fill()
    NSShadow().set()

    let c = NSGraphicsContext.current!.cgContext
    c.saveGState()
    c.translateBy(x: body.minX, y: body.maxY)
    c.scaleBy(x: body.width / 100, y: -body.height / 100)
    CicadaLogo.drawIcon(c, unit: body.width / 100)
    c.restoreGState()

    if dev {
        NSGraphicsContext.saveGraphicsState()
        squircle.addClip()
        indigo.setFill()
        let band = ios ? NSRect(x: 0, y: 0, width: 1024 * s, height: 190 * s) : NSRect(x: body.minX, y: body.minY, width: body.width, height: 168 * s)
        band.fill()
        let font = NSFont.systemFont(ofSize: 106 * s, weight: .heavy)
        let text = NSAttributedString(string: "DEV", attributes: [
            .font: font, .foregroundColor: papyrus, .kern: 14 * s,
        ])
        let size = text.size()
        text.draw(at: NSPoint(x: band.midX - size.width / 2 + 7 * s, y: band.minY + (band.height - size.height) / 2 + 4 * s))
        NSGraphicsContext.restoreGraphicsState()
    }
    NSGraphicsContext.restoreGraphicsState()
    if ios, let image = rep.cgImage,
       let opaque = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) {
        opaque.draw(image, in: CGRect(x: 0, y: 0, width: px, height: px))
        if let flat = opaque.makeImage() { return NSBitmapImageRep(cgImage: flat).representation(using: .png, properties: [:])! }
    }
    return rep.representation(using: .png, properties: [:])!
}

let args = Array(CommandLine.arguments.dropFirst())
let dev = args.contains("--dev")
if let i = args.firstIndex(of: "--ios"), i + 1 < args.count {
    try render(1024, dev: dev, ios: true).write(to: URL(fileURLWithPath: args[i + 1]))
    exit(0)
}
let out = URL(fileURLWithPath: args.first { $0 != "--dev" } ?? "AppIcon.iconset")
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try render(size, dev: dev).write(to: out.appendingPathComponent("icon_\(size)x\(size).png"))
    try render(size * 2, dev: dev).write(to: out.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
