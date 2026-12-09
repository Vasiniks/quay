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

/// Plain text button: dim until hovered.
struct TextButton: View {
    let title: String
    var color: Color = Theme.text2
    var help: String = ""
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Theme.sans(12))
                .foregroundStyle(hovering ? Theme.text : color)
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
    var color: Color = Theme.text2
    @State private var copied = false
    @State private var hovering = false

    var body: some View {
        Text(copied ? "Copied" : (display ?? text))
            .font(font)
            .foregroundStyle(hovering || copied ? Theme.text : color)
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
