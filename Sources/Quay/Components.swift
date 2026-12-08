import AppKit
import SwiftUI

/// The island outline: independent left/right radii so the collapsed pill can
/// sit flush against the wall (square right side) and round off as it
/// detaches into the dashboard.
struct IslandShape: Shape {
    var left: CGFloat
    var right: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(left, right) }
        set { left = newValue.first; right = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        let l = min(left, r.height / 2, r.width / 2)
        let rr = min(right, r.height / 2, r.width / 2)
        return Path(UnevenRoundedRectangle(
            topLeadingRadius: l, bottomLeadingRadius: l,
            bottomTrailingRadius: rr, topTrailingRadius: rr,
            style: .continuous).path(in: r).cgPath)
    }
}

struct Sparkline: View {
    let values: [Double]
    let color: Color
    var floor: Double = 0          // minimum scale so idle noise stays flat
    var filled = true

    var body: some View {
        GeometryReader { geo in
            let pts = points(in: geo.size)
            ZStack {
                if filled, pts.count > 1 {
                    Path { p in
                        p.move(to: CGPoint(x: pts[0].x, y: geo.size.height))
                        pts.forEach { p.addLine(to: $0) }
                        p.addLine(to: CGPoint(x: pts.last!.x, y: geo.size.height))
                        p.closeSubpath()
                    }
                    .fill(LinearGradient(colors: [color.opacity(0.22), color.opacity(0)],
                                         startPoint: .top, endPoint: .bottom))
                }
                Path { p in
                    guard let first = pts.first else { return }
                    p.move(to: first)
                    pts.dropFirst().forEach { p.addLine(to: $0) }
                }
                .stroke(color, style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
                if let last = pts.last {
                    Circle().fill(color).frame(width: 3.5, height: 3.5).position(last)
                }
            }
        }
    }

    private func points(in size: CGSize) -> [CGPoint] {
        guard values.count > 1 else {
            return [CGPoint(x: 0, y: size.height - 1), CGPoint(x: size.width, y: size.height - 1)]
        }
        let maxV = max(values.max() ?? 0, floor, 0.0001)
        let step = size.width / CGFloat(max(1, values.count - 1))
        return values.enumerated().map { i, v in
            CGPoint(x: CGFloat(i) * step,
                    y: size.height - 1 - CGFloat(v / maxV) * (size.height - 3))
        }
    }
}

/// Little bordered mono tag: "TCP4", "LISTEN".
struct Tag: View {
    let text: String
    var color: Color = Theme.text2
    var filled = false

    var body: some View {
        Text(text)
            .font(Theme.mono(9, .medium))
            .tracking(0.3)
            .foregroundStyle(color)
            .padding(.horizontal, 5)
            .frame(height: 16)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(filled ? color.opacity(0.13) : .clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(color.opacity(filled ? 0.0 : 0.28), lineWidth: 0.5)
            )
    }
}

/// Section label inside the inspector.
struct Eyebrow: View {
    let text: String
    var trailing: String? = nil
    var body: some View {
        HStack {
            Text(text.uppercased())
                .font(Theme.sans(9.5, .semibold))
                .tracking(1.1)
                .foregroundStyle(Theme.text3)
            Spacer()
            if let trailing {
                Text(trailing).font(Theme.mono(9.5)).foregroundStyle(Theme.text3)
            }
        }
    }
}

/// Quiet icon button with hover state.
struct IconButton: View {
    let symbol: String
    var active = false
    var tint: Color = Theme.sodium
    var help: String = ""
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(active ? tint : (hovering ? Theme.text : Theme.text2))
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(active ? tint.opacity(0.12) : (hovering ? Color.white.opacity(0.06) : .clear))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(Motion.fade) { hovering = h } }
        .help(help)
    }
}

/// Action button used in the inspector footer.
struct ActionButton: View {
    let title: String
    let symbol: String
    var tint: Color = Theme.text
    var prominent = false
    var help: String = ""
    let action: () -> Void
    @State private var hovering = false
    @State private var pressed = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 10.5, weight: .semibold))
                Text(title).font(Theme.sans(11.5, .medium)).lineLimit(1)
            }
            .foregroundStyle(prominent ? Theme.ink : tint)
            .padding(.horizontal, 10)
            .frame(height: 28)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(prominent ? tint.opacity(hovering ? 1 : 0.92)
                                    : (hovering ? tint.opacity(0.14) : Color.white.opacity(0.045)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(prominent ? .clear : Theme.hairline, lineWidth: 0.5)
            )
            .scaleEffect(pressed ? 0.97 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(pressed: $pressed))
        .onHover { h in withAnimation(Motion.fade) { hovering = h } }
        .help(help)
    }
}

struct PressStyle: ButtonStyle {
    @Binding var pressed: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { _, v in
                withAnimation(.smooth(duration: 0.12)) { pressed = v }
            }
    }
}

/// Status dot that breathes while something is listening.
struct PulseDot: View {
    let color: Color
    var size: CGFloat = 6
    var animate = true
    @State private var on = false

    var body: some View {
        ZStack {
            Circle().fill(color.opacity(0.35))
                .frame(width: size * 2.4, height: size * 2.4)
                .scaleEffect(on ? 1 : 0.4)
                .opacity(on ? 0 : 0.9)
            Circle().fill(color).frame(width: size, height: size)
                .shadow(color: color.opacity(0.7), radius: 3)
        }
        .frame(width: size * 2.4, height: size * 2.4)
        .onAppear {
            guard animate else { return }
            withAnimation(.easeOut(duration: 1.8).repeatForever(autoreverses: false)) { on = true }
        }
    }
}

/// App / executable icon for a process.
struct ProcIcon: View {
    let process: ProcessRecord?
    var size: CGFloat = 16
    var body: some View {
        Image(nsImage: IconCache.icon(for: process))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
    }
}

/// Text that copies itself on click, with a brief confirmation.
struct CopyableText: View {
    let text: String
    var display: String? = nil
    var font: Font = Theme.mono(11)
    var color: Color = Theme.text2
    var lineLimit: Int? = 1
    @State private var copied = false
    @State private var hovering = false

    var body: some View {
        Text(copied ? "Copied" : (display ?? text))
            .font(font)
            .foregroundStyle(copied ? Theme.mint : (hovering ? Theme.text : color))
            .lineLimit(lineLimit)
            .truncationMode(.middle)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .onTapGesture {
                Actions.copy(text)
                withAnimation(Motion.fade) { copied = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) {
                    withAnimation(Motion.fade) { copied = false }
                }
            }
            .help("Click to copy")
    }
}

/// The Quay mark: a mooring ring with a single bollard — a port you tie up to.
struct QuayMark: View {
    var size: CGFloat = 18
    var color: Color = Theme.sodium
    var body: some View {
        ZStack {
            Circle().strokeBorder(color, lineWidth: size * 0.13)
            RoundedRectangle(cornerRadius: size * 0.06)
                .fill(color)
                .frame(width: size * 0.13, height: size * 0.46)
                .offset(x: size * 0.36, y: size * 0.30)
                .rotationEffect(.degrees(-45))
            Circle().fill(color).frame(width: size * 0.24, height: size * 0.24)
        }
        .frame(width: size, height: size)
    }
}
