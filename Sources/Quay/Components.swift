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

    /// Same geometry as scripts/make-icon.swift (0…100 units, y down): three
    /// isometric slabs, the top one yellow. Glyph bounds x 23…77, y 10.4…89.6.
    var body: some View {
        Canvas { ctx, sz in
            let a: CGFloat = 27, b: CGFloat = 27 * 0.57735, t: CGFloat = 8
            let u = min(sz.width, sz.height) / 79.2
            let ox = (sz.width - 54 * u) / 2, oy = (sz.height - 79.2 * u) / 2
            func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + (x - 23) * u, y: oy + (y - 10.4) * u) }
            func slab(_ cy: CGFloat, _ faces: (Color, Color, Color)) {
                func poly(_ pts: [(CGFloat, CGFloat)]) -> Path {
                    var p = Path()
                    p.addLines(pts.map { P(50 + $0.0, cy + $0.1) }); p.closeSubpath()
                    return p
                }
                ctx.fill(poly([(-a, 0), (0, b), (0, b + t), (-a, t)]), with: .color(faces.1))
                ctx.fill(poly([(0, b), (a, 0), (a, t), (0, b + t)]), with: .color(faces.2))
                ctx.fill(poly([(0, -b), (a, 0), (0, b), (-a, 0)]), with: .color(faces.0))
            }
            let plain = (ink, ink.opacity(0.72), ink.opacity(0.5))
            slab(66, plain); slab(46, plain)
            slab(26, (Theme.yellow, Color(hex: 0xDDA600), Color(hex: 0xB88900)))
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
