// Renders Quay's app icon: three isometric blocks on a network tree, the
// server lit yellow, on the standard macOS tile.
// Usage: swift scripts/make-icon.swift Resources/AppIcon.iconset
import AppKit

func rgb(_ hex: UInt32) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: 1)
}

/// Glyph geometry in 0…100 units across the tile body, y pointing down.
/// Keep in sync with `QuayMark` in Sources/Quay/Components.swift.
enum Glyph {
    static let a: CGFloat = 15, b: CGFloat = 15 * 0.577, t: CGFloat = 7.5
    static let top = CGPoint(x: 50, y: 28.5)
    static let left = CGPoint(x: 27, y: 64.5), right = CGPoint(x: 73, y: 64.5)
    static let junction = CGPoint(x: 50, y: 64.5 - 23 * 0.577)
    static let link: CGFloat = 4.6
}

func render(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext

    // macOS icon grid: 824/1024 body with ~185 radius.
    let inset = s * 100 / 1024
    let body = CGRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let radius = body.width * 0.225
    let squircle = CGPath(roundedRect: body, cornerWidth: radius, cornerHeight: radius, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.012), blur: s * 0.03,
                  color: NSColor.black.withAlphaComponent(0.35).cgColor)
    ctx.addPath(squircle); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(squircle); ctx.clip()
    let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                          colors: [rgb(0x2C2C2F), rgb(0x0B0B0C)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: body.maxY), end: CGPoint(x: 0, y: body.minY), options: [])
    ctx.restoreGState()
    ctx.addPath(squircle)
    ctx.setStrokeColor(NSColor(white: 1, alpha: 0.10).cgColor)
    ctx.setLineWidth(max(1, s * 0.004))
    ctx.strokePath()

    // Glyph space → pixels (flip y).
    let u = body.width / 100
    func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: body.minX + x * u, y: body.maxY - y * u) }

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.010), blur: s * 0.022,
                  color: NSColor.black.withAlphaComponent(0.55).cgColor)
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)

    // Links run under the blocks.
    ctx.setStrokeColor(NSColor(white: 1, alpha: 0.92).cgColor)
    ctx.setLineWidth(Glyph.link * u); ctx.setLineCap(.round); ctx.setLineJoin(.round)
    ctx.move(to: P(Glyph.top.x, Glyph.top.y)); ctx.addLine(to: P(Glyph.junction.x, Glyph.junction.y))
    ctx.move(to: P(Glyph.left.x, Glyph.left.y)); ctx.addLine(to: P(Glyph.junction.x, Glyph.junction.y))
    ctx.addLine(to: P(Glyph.right.x, Glyph.right.y))
    ctx.strokePath()

    func cube(_ c: CGPoint, _ topC: CGColor, _ leftC: CGColor, _ rightC: CGColor) {
        let a = Glyph.a, b = Glyph.b, t = Glyph.t
        func poly(_ pts: [(CGFloat, CGFloat)], _ col: CGColor) {
            ctx.beginPath()
            ctx.move(to: P(c.x + pts[0].0, c.y + pts[0].1))
            for p in pts.dropFirst() { ctx.addLine(to: P(c.x + p.0, c.y + p.1)) }
            ctx.closePath(); ctx.setFillColor(col); ctx.fillPath()
        }
        poly([(-a, 0), (0, b), (0, b + t), (-a, t)], leftC)
        poly([(0, b), (a, 0), (a, t), (0, b + t)], rightC)
        poly([(0, -b), (a, 0), (0, b), (-a, 0)], topC)
    }
    cube(Glyph.left, rgb(0xFFFFFF), rgb(0xC4C4C9), rgb(0x909096))
    cube(Glyph.right, rgb(0xFFFFFF), rgb(0xC4C4C9), rgb(0x909096))
    cube(Glyph.top, rgb(0xFFCC00), rgb(0xD9A300), rgb(0xB88900))

    ctx.endTransparencyLayer()
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let out = CommandLine.arguments[1]
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try! render(base).write(to: URL(fileURLWithPath: "\(out)/icon_\(base)x\(base).png"))
    try! render(base * 2).write(to: URL(fileURLWithPath: "\(out)/icon_\(base)x\(base)@2x.png"))
}
try! render(1024).write(to: URL(fileURLWithPath: "\(out)/../AppIcon-1024.png"))
