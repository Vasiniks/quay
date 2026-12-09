import SwiftUI

struct PortList: View {
    @ObservedObject var store: PortStore

    var body: some View {
        let rows = store.visibleSockets
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(spacing: 0) {
                    ForEach(rows) { s in
                        Row(store: store, socket: s, selected: store.selectedID == s.id)
                            .id(s.id)
                    }
                    if rows.isEmpty {
                        Text(emptyText)
                            .font(Theme.sans(12))
                            .foregroundStyle(Theme.text3)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 60)
                    }
                }
                .padding(.vertical, 6)
            }
            .onChange(of: store.selectedID) { _, id in
                if let id { proxy.scrollTo(id) }
            }
        }
    }

    private var emptyText: String {
        if !store.query.isEmpty { return "No matches" }
        switch store.filter {
        case .sites: return "No local sites running"
        case .connections: return "No connections"
        case .all: return "Nothing listening"
        }
    }
}

private struct Row: View {
    @ObservedObject var store: PortStore
    let socket: SocketEntry
    let selected: Bool
    @State private var hovering = false

    var body: some View {
        let p = store.process(socket.pid)
        HStack(spacing: 0) {
            Text(verbatim: socket.localPort.map(String.init) ?? "*")
                .font(Theme.mono(12.5, .medium))
                .foregroundStyle(Theme.text)
                .frame(width: 62, alignment: .leading)

            HStack(spacing: 7) {
                ProcIcon(process: p)
                Text(p?.displayName ?? socket.processHint)
                    .font(Theme.sans(12.5))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                if let project = p?.project, socket.isListening {
                    Text(project)
                        .font(Theme.sans(12.5))
                        .foregroundStyle(Theme.text3)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, 10)

            Text(detail)
                .font(Theme.mono(11))
                .foregroundStyle(Theme.text3)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: 200, alignment: .leading)

            Text(verbatim: "\(socket.pid)")
                .font(Theme.mono(11))
                .foregroundStyle(Theme.text3)
                .frame(width: 56, alignment: .trailing)
        }
        .padding(.horizontal, 20)
        .frame(height: 28)
        .background(
            Rectangle().fill(selected ? Color.white.opacity(0.08) : (hovering ? Color.white.opacity(0.03) : .clear))
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { store.selectedID = selected ? nil : socket.id }
        .contextMenu {
            if let port = socket.localPort, socket.isListening {
                Button("Open localhost:\(String(port))") { Actions.openInBrowser(port: port) }
                Button("Copy port") { Actions.copy(String(port)) }
            }
            Button("Copy PID") { Actions.copy(String(socket.pid)) }
            Divider()
            Button("Quit process") { _ = Actions.signal(socket.pid, force: false); store.refresh() }
        }
    }

    /// One plain-language column: where it's reachable, or who it's talking to.
    private var detail: String {
        if socket.isConnected { return "→ " + socket.remoteLabel }
        var parts: [String] = []
        if let port = socket.localPort, let name = PortCatalog.name(for: port), store.filter != .connections,
           name != store.process(socket.pid)?.displayName {
            parts.append(name)
        }
        if socket.isExposed { parts.append("network") }
        if socket.transport == .udp { parts.append("udp") }
        return parts.joined(separator: " · ")
    }
}
