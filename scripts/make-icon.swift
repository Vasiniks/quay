// Renders Quay's app icon: a yellow ring (the port) with a listening dot,
// crossed by a white pier — together a Q. Usage: swift make-icon.swift <out.iconset>
import AppKit

let yellow = NSColor(srgbRed: 1.0, green: 0.80, blue: 0.0, alpha: 1)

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

    // Soft drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.012), blur: s * 0.03,
                  color: NSColor.black.withAlphaComponent(0.35).cgColor)
    ctx.addPath(squircle); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath()
    ctx.restoreGState()

    // Body: near-black with a faint top light
    ctx.saveGState()
    ctx.addPath(squircle); ctx.clip()
    let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                          colors: [NSColor(white: 0.13, alpha: 1).cgColor, NSColor(white: 0.04, alpha: 1).cgColor] as CFArray,
                          locations: [0, 1])!
    ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: body.maxY), end: CGPoint(x: 0, y: body.minY), options: [])
    ctx.restoreGState()
    // Hairline rim
    ctx.addPath(squircle)
    ctx.setStrokeColor(NSColor(white: 1, alpha: 0.10).cgColor)
    ctx.setLineWidth(max(1, s * 0.004))
    ctx.strokePath()

    let c = CGPoint(x: body.midX - body.width * 0.03, y: body.midY + body.height * 0.03)
    let r = body.width * 0.25
    let ring = body.width * 0.085

    // Pier (white): a capsule leaving the ring toward the bottom-right corner.
    ctx.saveGState()
    ctx.translateBy(x: c.x, y: c.y)
    ctx.rotate(by: -.pi / 4)
    let pierW = ring * 0.92
    let pier = CGRect(x: r * 0.55, y: -pierW / 2, width: r * 1.05, height: pierW)
    ctx.addPath(CGPath(roundedRect: pier, cornerWidth: pierW / 2, cornerHeight: pierW / 2, transform: nil))
    ctx.setFillColor(NSColor.white.cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Ring (yellow), with a gap cut where the pier passes under it.
    ctx.saveGState()
    ctx.setStrokeColor(yellow.cgColor)
    ctx.setLineWidth(ring)
    ctx.setLineCap(.round)
    let gap: CGFloat = 0.34
    ctx.addArc(center: c, radius: r, startAngle: -.pi / 4 + gap, endAngle: -.pi / 4 - gap + 2 * .pi, clockwise: false)
    ctx.strokePath()
    ctx.restoreGState()

    // Listening dot
    let d = body.width * 0.105
    ctx.setFillColor(yellow.cgColor)
    ctx.fillEllipse(in: CGRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d))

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
