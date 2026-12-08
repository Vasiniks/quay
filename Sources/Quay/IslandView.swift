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
            let leftR = min(22, size.height / 2, size.width / 2)
            let rightR = 22 * clamp((size.width - 300) / max(1, full.width - 300))
            let shape = IslandShape(left: leftR, right: rightR)

            ZStack(alignment: .trailing) {
                shape.fill(Theme.ink)
                shape.fill(
                    LinearGradient(colors: [Color.white.opacity(0.045), .clear],
                                   startPoint: .top, endPoint: .center)
                )

                // Pill face
                PillFace(edge: edge, store: store)
                    .frame(width: size.width, height: size.height)
                    .opacity(edge.phase == .collapsed ? clamp(1 - t * 8) : 0)
                    .allowsHitTesting(edge.phase == .collapsed)

                // Toast face
                if case .toast(let ev) = edge.phase {
                    ToastFace(event: ev, store: store)
                        .frame(width: max(size.width, 286), height: size.height, alignment: .leading)
                        .frame(width: size.width, height: size.height, alignment: .leading)
                        .opacity(clamp((size.width - 120) / 140))
                        .transition(.opacity)
                }

                // Dashboard face: laid out at full size, revealed from the wall.
                let dashOpacity = clamp((t - 0.45) / 0.5)
                if t > 0.2 || edge.isExpanded {
                    DashboardView(store: store, edge: edge)
                        .frame(width: full.width, height: full.height)
                        .scaleEffect(0.985 + 0.015 * dashOpacity, anchor: .trailing)
                        .opacity(dashOpacity)
                        .frame(width: size.width, height: size.height, alignment: .trailing)
                        .allowsHitTesting(edge.isExpanded && t > 0.9)
                }
            }
            .clipShape(shape)
            .overlay(
                shape.stroke(
                    LinearGradient(colors: [Color.white.opacity(0.16), Color.white.opacity(0.05)],
                                   startPoint: .top, endPoint: .bottom),
                    lineWidth: 0.75)
            )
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
        let s = store.stats
        let tint = s.exposed > 0 ? Theme.sodium : (s.listening > 0 ? Theme.sodium : Theme.text3)
        VStack(spacing: 5) {
            PulseDot(color: tint, size: 5, animate: s.listening > 0)
            Text("\(s.listening)")
                .font(Theme.mono(s.listening > 99 ? 8.5 : 10, .bold))
                .foregroundStyle(Theme.text)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            // Three grip notches double as a drag affordance.
            VStack(spacing: 2) {
                ForEach(0..<3, id: \.self) { _ in
                    Capsule().fill(Theme.text3.opacity(0.6 + 0.4 * edge.approach))
                        .frame(width: 6, height: 1.5)
                }
            }
            .padding(.top, 2)
        }
        .padding(.leading, 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 3, coordinateSpace: .global)
                .onChanged { _ in edge.dragPill(true) }
                .onEnded { _ in edge.dragPill(false) }
        )
        .onTapGesture { edge.expand(true) }
        .help("Quay — \(s.listening) listening ports. Push the cursor into the edge to open; drag to move.")
    }
}

// MARK: - Toast

private struct ToastFace: View {
    let event: PortEvent
    @ObservedObject var store: PortStore

    var body: some View {
        let opened = event.kind == .opened
        let color = opened ? (event.exposed ? Theme.sodium : Theme.mint) : Theme.text3
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(color.opacity(0.14)).frame(width: 26, height: 26)
                Image(systemName: opened ? "arrow.down.right.circle.fill" : "xmark.circle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(color)
            }
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(verbatim: ":\(event.port)")
                        .font(Theme.mono(13.5, .semibold))
                        .foregroundStyle(opened ? Theme.text : Theme.text2)
                        .strikethrough(!opened, color: Theme.text3)
                    if let svc = PortCatalog.name(for: event.port) {
                        Text(svc).font(Theme.sans(10.5)).foregroundStyle(Theme.text3)
                    }
                }
                Text(opened ? "\(event.process) is listening" : "\(event.process) stopped listening")
                    .font(Theme.sans(10.5))
                    .foregroundStyle(Theme.text2)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if opened && event.exposed {
                Tag(text: "EXPOSED", color: Theme.sodium, filled: true)
                    .help("Bound to all interfaces — reachable from your network")
            } else {
                Tag(text: event.proto, color: Theme.text3)
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 14)
    }
}
