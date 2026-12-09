import SwiftUI

private enum Col {
    static let port: CGFloat = 62
    static let address: CGFloat = 150
    static let uptime: CGFloat = 62
    static let cpu: CGFloat = 50
    static let mem: CGFloat = 60
    static let pid: CGFloat = 54
    static let actions: CGFloat = 52
}

struct PortList: View {
    @ObservedObject var store: PortStore

    /// With the inspector open the list narrows; the numbers move over there.
    private var compact: Bool { store.selectedPID != nil }

    var body: some View {
        let rows = store.visibleSockets
        VStack(spacing: 0) {
            header
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    LazyVStack(spacing: 0) {
                        ForEach(rows) { s in
                            Row(store: store, socket: s, selected: store.selectedID == s.id, compact: compact)
                                .id(s.id)
                        }
                        if rows.isEmpty { empty }
                    }
                    .padding(.bottom, 6)
                }
                .onChange(of: store.selectedID) { _, id in
                    if let id { proxy.scrollTo(id) }
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            HeaderCell(store: store, title: "Port", key: .port).frame(width: Col.port, alignment: .leading)
            HeaderCell(store: store, title: "Name", key: .process).frame(maxWidth: .infinity, alignment: .leading)
            HeaderCell(store: store, title: store.filter == .connections ? "Remote" : "Address", key: nil)
                .frame(width: Col.address, alignment: .leading)
            if !compact {
                HeaderCell(store: store, title: "Up", key: .uptime).frame(width: Col.uptime, alignment: .trailing)
                HeaderCell(store: store, title: "CPU", key: .cpu).frame(width: Col.cpu, alignment: .trailing)
                HeaderCell(store: store, title: "Mem", key: .mem).frame(width: Col.mem, alignment: .trailing)
            }
            HeaderCell(store: store, title: "PID", key: .pid).frame(width: Col.pid, alignment: .trailing)
            Color.clear.frame(width: Col.actions)
        }
        .padding(.horizontal, 16)
        .frame(height: 26)
    }

    private var empty: some View {
        VStack(spacing: 6) {
            Text(emptyTitle).font(Theme.sans(12.5, .medium)).foregroundStyle(Theme.text2)
            Text(emptyHint).font(Theme.sans(11)).foregroundStyle(Theme.text3)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }

    private var emptyTitle: String {
        if !store.query.isEmpty { return "No matches for “\(store.query)”" }
        switch store.filter {
        case .sites: return "No local sites running"
        case .connections: return "No connections"
        case .all: return "Nothing listening"
        }
    }

    private var emptyHint: String {
        store.query.isEmpty ? "Start a dev server and it shows up here." : "Try a port, a tool (vite), or a folder name."
    }
}

private struct HeaderCell: View {
    @ObservedObject var store: PortStore
    let title: String
    let key: SortKey?

    var body: some View {
        let active = key != nil && store.sortKey == key
        Button { if let key { store.toggleSort(key) } } label: {
            HStack(spacing: 3) {
                Text(title).font(Theme.sans(10.5, .medium))
                if active {
                    Image(systemName: store.sortAscending ? "chevron.up" : "chevron.down")
                        .font(.system(size: 7, weight: .bold))
                }
            }
            .foregroundStyle(active ? Theme.text : Theme.text3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(key == nil)
    }
}

private struct Row: View {
    @ObservedObject var store: PortStore
    let socket: SocketEntry
    let selected: Bool
    let compact: Bool
    @State private var hovering = false

    var body: some View {
        let p = store.process(socket.pid)
        let site = store.isSite(socket)
        HStack(spacing: 0) {
            Text(verbatim: socket.localPort.map(String.init) ?? "—")
                .font(Theme.mono(12.5, .semibold))
                .foregroundStyle(site ? Theme.yellowText : Theme.text)
                .frame(width: Col.port, alignment: .leading)

            HStack(spacing: 7) {
                ProcIcon(process: p)
                Text(p?.displayName ?? socket.processHint)
                    .font(Theme.sans(12.5, .medium))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .layoutPriority(1)
                if let project = p?.project, socket.isListening {
                    Text(project).font(Theme.sans(12)).foregroundStyle(Theme.text2).lineLimit(1)
                } else if let svc = socket.localPort.flatMap(PortCatalog.name(for:)),
                          svc != p?.displayName, socket.isListening || socket.isUDPBound {
                    Text(svc).font(Theme.sans(12)).foregroundStyle(Theme.text3).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, 10)

            address.frame(width: Col.address, alignment: .leading)

            if !compact {
                Text(p.map { Fmt.short($0.elapsed) } ?? "—")
                    .font(Theme.mono(11)).foregroundStyle(Theme.text3)
                    .frame(width: Col.uptime, alignment: .trailing)
                Text(Fmt.cpu(p?.cpu ?? 0))
                    .font(Theme.mono(11))
                    .foregroundStyle((p?.cpu ?? 0) >= 20 ? Theme.yellowText : Theme.text2)
                    .frame(width: Col.cpu, alignment: .trailing)
                Text(p.map { Fmt.mem(kb: $0.rssKB) } ?? "—")
                    .font(Theme.mono(11)).foregroundStyle(Theme.text2)
                    .frame(width: Col.mem, alignment: .trailing)
            }
            Text(verbatim: "\(socket.pid)")
                .font(Theme.mono(11)).foregroundStyle(Theme.text3)
                .frame(width: Col.pid, alignment: .trailing)

            HStack(spacing: 0) {
                if hovering || selected {
                    if let port = socket.localPort, socket.isListening, PortCatalog.isWebish(port) {
                        IconButton(symbol: "arrow.up.right", help: "Open localhost:\(port)") {
                            Actions.openInBrowser(port: port)
                        }
                    } else {
                        Color.clear.frame(width: 22)
                    }
                    IconButton(symbol: "xmark", help: "Stop process (SIGTERM)") {
                        _ = Actions.signal(socket.pid, force: false)
                        store.refresh()
                    }
                }
            }
            .frame(width: Col.actions, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .frame(height: 30)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(selected ? Theme.selection : (hovering ? Theme.hover : .clear))
                .padding(.horizontal, 6)
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { store.selectedID = selected ? nil : socket.id }
        .contextMenu {
            if let port = socket.localPort, socket.isListening {
                Button("Open localhost:\(String(port))") { Actions.openInBrowser(port: port) }
                Button("Copy URL") { Actions.copy("http://localhost:\(port)") }
                Button("Copy port") { Actions.copy(String(port)) }
            }
            Button("Copy PID") { Actions.copy(String(socket.pid)) }
            if let path = p?.path, !path.isEmpty {
                Button("Reveal in Finder") { Actions.reveal(path: p?.appBundlePath ?? path) }
            }
            Divider()
            Button("Stop (SIGTERM)") { _ = Actions.signal(socket.pid, force: false); store.refresh() }
            Button("Force stop (SIGKILL)") { _ = Actions.signal(socket.pid, force: true); store.refresh() }
        }
    }

    @ViewBuilder private var address: some View {
        if socket.isConnected {
            Text(verbatim: socket.remoteLabel)
                .font(Theme.mono(11)).foregroundStyle(Theme.text2)
                .lineLimit(1).truncationMode(.middle)
        } else {
            HStack(spacing: 5) {
                if socket.isExposed {
                    Circle().fill(Theme.yellow).frame(width: 5, height: 5)
                        .help("Reachable from other devices on your network")
                }
                Text(socket.isExposed ? (socket.localAddress == "*" ? "all interfaces" : socket.localAddress) : "localhost")
                    .font(Theme.sans(11.5))
                    .foregroundStyle(socket.isExposed ? Theme.text : Theme.text2)
                    .lineLimit(1).truncationMode(.middle)
                if socket.transport == .udp {
                    Text("udp").font(Theme.mono(10)).foregroundStyle(Theme.text3)
                }
                let n = store.inboundCount(for: socket)
                if n > 0 {
                    Text(verbatim: "\(n) conn").font(Theme.mono(10)).foregroundStyle(Theme.text3)
                }
            }
        }
    }
}
