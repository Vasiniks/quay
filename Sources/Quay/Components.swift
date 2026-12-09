import AppKit
import SwiftUI

/// The island outline: independent left/right radii so the collapsed pill can
/// sit flush against the wall and round off as it detaches into the panel.
struct IslandShape: Shape {
    var left: CGFloat
    var right: CGFloat

    func path(in r: CGRect) -> Path {
        let l = min(left, r.height / 2, r.width / 2)
        let rr = min(right, r.height / 2, r.width / 2)
        return Path(UnevenRoundedRectangle(
            topLeadingRadius: l, bottomLeadingRadius: l,
            bottomTrailingRadius: rr, topTrailingRadius: rr,
            style: .continuous).path(in: r).cgPath)
    }
}

/// Quay's mark (same geometry as the app icon): a yellow ring with a
/// listening dot, and a pier crossing out of it — a Q.
struct QuayMark: View {
    var size: CGFloat = 16
    var ink: Color = Theme.text

    /// Same geometry as scripts/make-icon.swift (0…100 units, y down),
    /// cropped to the glyph's own bounds (x 12…88, y ~19.8…80.2).
    var body: some View {
        Canvas { ctx, sz in
            let a: CGFloat = 15, b: CGFloat = 15 * 0.577, t: CGFloat = 7.5
            let minX: CGFloat = 12, minY: CGFloat = 28.5 - b, span: CGFloat = 76
            let u = min(sz.width, sz.height) / span
            let dy = (sz.height - (64.5 + b + t - minY) * u) / 2
            func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: (x - minX) * u, y: (y - minY) * u + dy) }
            let top = CGPoint(x: 50, y: 28.5), l = CGPoint(x: 27, y: 64.5), r = CGPoint(x: 73, y: 64.5)
            let j = CGPoint(x: 50, y: 64.5 - 23 * 0.577)

            var links = Path()
            links.move(to: P(top.x, top.y)); links.addLine(to: P(j.x, j.y))
            links.move(to: P(l.x, l.y)); links.addLine(to: P(j.x, j.y)); links.addLine(to: P(r.x, r.y))
            ctx.stroke(links, with: .color(ink.opacity(0.85)),
                       style: StrokeStyle(lineWidth: max(1, 4.6 * u), lineCap: .round, lineJoin: .round))

            func cube(_ c: CGPoint, _ faces: (Color, Color, Color)) {
                func poly(_ pts: [(CGFloat, CGFloat)]) -> Path {
                    var p = Path()
                    p.addLines(pts.map { P(c.x + $0.0, c.y + $0.1) }); p.closeSubpath()
                    return p
                }
                ctx.fill(poly([(-a, 0), (0, b), (0, b + t), (-a, t)]), with: .color(faces.1))
                ctx.fill(poly([(0, b), (a, 0), (a, t), (0, b + t)]), with: .color(faces.2))
                ctx.fill(poly([(0, -b), (a, 0), (0, b), (-a, 0)]), with: .color(faces.0))
            }
            let client = (ink, ink.opacity(0.72), ink.opacity(0.5))
            cube(l, client); cube(r, client)
            cube(top, (Theme.yellow, Color(hex: 0xD9A300), Color(hex: 0xB88900)))
        }
        .frame(width: size, height: size)
    }
}

/// Small borderless icon button with hover state.
struct IconButton: View {
    let symbol: String
    var color: Color = Theme.text2
    var help: String = ""
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(hovering ? Theme.text : color)
                .frame(width: 22, height: 22)
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(hovering ? Theme.field : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}

/// Footer action button. `primary` is the single yellow call to action.
struct PillButton: View {
    let title: String
    var symbol: String? = nil
    var primary = false
    var destructive = false
    var help: String = ""
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol).font(.system(size: 10, weight: .semibold)) }
                if !title.isEmpty { Text(title).font(Theme.sans(11.5, .medium)).lineLimit(1) }
            }
            .foregroundStyle(primary ? Theme.onYellow : (destructive ? Theme.red : Theme.text))
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(primary ? Theme.yellow.opacity(hovering ? 0.88 : 1) : (hovering ? Theme.hover : Theme.field))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}

/// App / executable icon for a process.
struct ProcIcon: View {
    let process: ProcessRecord?
    var size: CGFloat = 14
    var body: some View {
        Image(nsImage: IconCache.icon(for: process))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
    }
}

/// Text that copies itself on click.
struct CopyableText: View {
    let text: String
    var display: String? = nil
    var font: Font = Theme.mono(11)
    var color: Color = Theme.text
    @State private var copied = false
    @State private var hovering = false

    var body: some View {
        Text(verbatim: copied ? "Copied" : (display ?? text))
            .font(font)
            .foregroundStyle(copied ? Theme.yellowText : (hovering ? Theme.text : color))
            .underline(hovering && !copied, color: Theme.text3)
            .lineLimit(1)
            .truncationMode(.middle)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .onTapGesture {
                Actions.copy(text)
                copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { copied = false }
            }
            .help("Click to copy")
    }
}
