import SwiftUI

/// Root of the panel. Reads the window's live size (driven by the edge
/// controller's springs) and cross-fades three faces — pill, toast,
/// dashboard — off that size, so content and outline can never disagree.
struct IslandView: View {
    @ObservedObject var edge: EdgeModel
    @ObservedObject var store: PortStore

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let full = edge.dashboardSize
            // 0 at pill, 1 at full dashboard width.
            let t = clamp((size.width - 30) / max(1, full.width - 30))
            let leftR = min(14, size.height / 2, size.width / 2)
            let rightR = 14 * clamp((size.width - 300) / max(1, full.width - 300))
            let shape = IslandShape(left: leftR, right: rightR)

            ZStack(alignment: .trailing) {
                shape.fill(Theme.ink)

                // Pill face
                PillFace(edge: edge, store: store)
                    .frame(width: size.width, height: size.height)
                    .opacity(edge.phase == .collapsed ? clamp(1 - t * 8) : 0)
                    .allowsHitTesting(edge.phase == .collapsed)

                // Toast face
                if case .toast(let ev) = edge.phase {
                    ToastFace(event: ev, store: store)
                        .frame(width: max(size.width, 240), height: size.height, alignment: .leading)
                        .frame(width: size.width, height: size.height, alignment: .leading)
                        .opacity(clamp((size.width - 120) / 140))
                        .transition(.opacity)
                }

                // Dashboard face: laid out at full size, revealed from the wall.
                let dashOpacity = clamp((t - 0.45) / 0.5)
                if t > 0.2 || edge.isExpanded {
                    DashboardView(store: store, edge: edge)
                        .frame(width: full.width, height: full.height)
                                                .opacity(dashOpacity)
                        .frame(width: size.width, height: size.height, alignment: .topTrailing)
                        .allowsHitTesting(edge.isExpanded && t > 0.9)
                }
            }
            .clipShape(shape)
            .overlay(shape.stroke(Color.white.opacity(0.1), lineWidth: 0.5))
        }
        .ignoresSafeArea()
    }

    private func clamp(_ v: CGFloat) -> CGFloat { max(0, min(1, v)) }
}

// MARK: - Pill

private struct PillFace: View {
    @ObservedObject var edge: EdgeModel
    @ObservedObject var store: PortStore

    var body: some View {
        let n = store.count(store.filter)
        Text(verbatim: "\(n)")
            .font(Theme.mono(n > 99 ? 8.5 : 10.5, .medium))
            .foregroundStyle(n > 0 ? Theme.text : Theme.text3)
            .minimumScaleFactor(0.6)
            .lineLimit(1)
            .padding(.leading, 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 3, coordinateSpace: .global)
                    .onChanged { _ in edge.dragPill(true) }
                    .onEnded { _ in edge.dragPill(false) }
            )
            .onTapGesture { edge.expand(true) }
            .help("\(n) open ports. Push the cursor into the edge to open, or drag to move.")
    }
}

// MARK: - Toast

private struct ToastFace: View {
    let event: PortEvent
    @ObservedObject var store: PortStore

    var body: some View {
        let opened = event.kind == .opened
        HStack(spacing: 8) {
            Text(verbatim: "\(event.port)")
                .font(Theme.mono(13, .medium))
                .foregroundStyle(Theme.text)
            Text(event.process)
                .font(Theme.sans(12))
                .foregroundStyle(Theme.text2)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(opened ? "started" : "stopped")
                .font(Theme.sans(12))
                .foregroundStyle(opened ? Theme.text2 : Theme.text3)
        }
        .padding(.leading, 18)
        .padding(.trailing, 16)
    }
}
