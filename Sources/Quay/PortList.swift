import SwiftUI

private enum Col {
    static let port: CGFloat = 100
    static let proto: CGFloat = 46
    static let pid: CGFloat = 56
    static let address: CGFloat = 150
    static let cpu: CGFloat = 50
    static let mem: CGFloat = 60
}

struct PortList: View {
    @ObservedObject var store: PortStore

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Theme.hairline).frame(height: 0.5)
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    LazyVStack(spacing: 0) {
                        if store.mode == .ports {
                            let rows = store.visibleSockets
                            ForEach(rows) { s in
                                SocketRow(store: store, socket: s, selected: store.selectedID == s.id)
                                    .id(s.id)
                            }
                            if rows.isEmpty { EmptyList(store: store) }
                        } else {
                            let groups = store.visibleGroups
                            ForEach(groups) { g in
                                ProcessRow(store: store, group: g, selected: store.selectedID == "p\(g.id)")
                                    .id("p\(g.id)")
                            }
                            if groups.isEmpty { EmptyList(store: store) }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .scrollIndicators(.automatic)
                .onChange(of: store.selectedID) { _, id in
                    guard let id else { return }
                    withAnimation(Motion.snappy) { proxy.scrollTo(id) }
                }
            }
        }
    }

    @ViewBuilder private var header: some View {
        HStack(spacing: 0) {
            if store.mode == .ports {
                HeaderCell(store: store, title: "Port", key: .port).frame(width: Col.port, alignment: .leading)
                HeaderCell(store: store, title: "Proto", key: nil).frame(width: Col.proto, alignment: .leading)
                HeaderCell(store: store, title: "Process", key: .process).frame(maxWidth: .infinity, alignment: .leading)
                HeaderCell(store: store, title: "PID", key: .pid).frame(width: Col.pid, alignment: .leading)
                HeaderCell(store: store, title: store.filter == .listening ? "Bound to" : "Remote",
                           key: store.filter == .listening ? nil : .state)
                    .frame(width: Col.address, alignment: .leading)
            } else {
                HeaderCell(store: store, title: "Process", key: .process).frame(maxWidth: .infinity, alignment: .leading)
                HeaderCell(store: store, title: "Ports", key: .port).frame(width: 190, alignment: .leading)
                HeaderCell(store: store, title: "Net", key: .traffic).frame(width: 64, alignment: .trailing)
            }
            HeaderCell(store: store, title: "CPU", key: .cpu).frame(width: Col.cpu, alignment: .trailing)
            HeaderCell(store: store, title: "Mem", key: .mem).frame(width: Col.mem, alignment: .trailing)
        }
        .padding(.leading, 20)
        .padding(.trailing, 14)
        .frame(height: 26)
    }
}

private struct HeaderCell: View {
    @ObservedObject var store: PortStore
    let title: String
    let key: SortKey?
    @State private var hovering = false

    var body: some View {
        let active = key != nil && store.sortKey == key
        Button { if let key { withAnimation(Motion.row) { store.toggleSort(key) } } } label: {
            HStack(spacing: 3) {
                Text(title.uppercased())
                    .font(Theme.sans(9, .semibold))
                    .tracking(0.9)
                if active {
                    Image(systemName: store.sortAscending ? "chevron.up" : "chevron.down")
                        .font(.system(size: 7, weight: .bold))
                }
            }
            .foregroundStyle(active ? Theme.text2 : (hovering && key != nil ? Theme.text2 : Theme.text3))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(key == nil)
        .onHover { hovering = $0 }
    }
}

// MARK: - Socket row

private struct SocketRow: View {
    @ObservedObject var store: PortStore
    let socket: SocketEntry
    let selected: Bool
    @State private var hovering = false

    var body: some View {
        let p = store.process(socket.pid)
        let tint = Theme.tint(for: socket)
        let isNew = store.isNew(socket)
        HStack(spacing: 0) {
            // Port
            HStack(spacing: 6) {
                Text(verbatim: socket.localPort.map { ":\($0)" } ?? ":*")
                    .font(Theme.mono(12.5, .semibold))
                    .foregroundStyle(socket.isListening || socket.isUDPBound ? tint : Theme.text)
                if let port = socket.localPort, let svc = PortCatalog.name(for: port),
                   socket.isListening || socket.isUDPBound {
                    Text(svc)
                        .font(Theme.sans(9.5))
                        .foregroundStyle(Theme.text3)
                        .lineLimit(1)
                }
            }
            .frame(width: Col.port, alignment: .leading)

            Text(socket.protoLabel)
                .font(Theme.mono(9.5, .medium))
                .foregroundStyle(Theme.text3)
                .frame(width: Col.proto, alignment: .leading)

            // Process
            HStack(spacing: 7) {
                ProcIcon(process: p, size: 15)
                Text(p?.name ?? socket.processHint)
                    .font(Theme.sans(12, .medium))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if let app = p?.appName, app != p?.name, !(p?.name.hasPrefix(app) ?? false) {
                    Text(app).font(Theme.sans(10.5)).foregroundStyle(Theme.text3).lineLimit(1)
                }
                if isNew {
                    Text("NEW").font(Theme.mono(8, .bold)).foregroundStyle(Theme.mint)
                        .padding(.horizontal, 4).frame(height: 13)
                        .background(Capsule().fill(Theme.mint.opacity(0.12)))
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, 8)

            Text(verbatim: "\(socket.pid)")
                .font(Theme.mono(11))
                .foregroundStyle(Theme.text3)
                .frame(width: Col.pid, alignment: .leading)

            addressCell.frame(width: Col.address, alignment: .leading)

            Text(Fmt.cpu(p?.cpu ?? 0))
                .font(Theme.mono(11))
                .foregroundStyle((p?.cpu ?? 0) > 25 ? Theme.sodium : Theme.text2)
                .frame(width: Col.cpu, alignment: .trailing)
            Text(p.map { Fmt.mem(kb: $0.rssKB) } ?? "—")
                .font(Theme.mono(11))
                .foregroundStyle(Theme.text2)
                .frame(width: Col.mem, alignment: .trailing)
        }
        .padding(.leading, 20)
        .padding(.trailing, 14)
        .frame(height: 30)
        .background(RowBackground(selected: selected, hovering: hovering, tint: tint))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { store.selectedID = socket.id }
        .contextMenu { RowMenu(store: store, socket: socket, process: p) }
    }

    @ViewBuilder private var addressCell: some View {
        if socket.isListening || socket.isUDPBound {
            HStack(spacing: 5) {
                if socket.isExposed {
                    Image(systemName: "globe")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Theme.sodium)
                        .help("Reachable from other machines on your network")
                } else {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 8.5))
                        .foregroundStyle(Theme.text4)
                }
                Text(socket.bindLabel)
                    .font(socket.localAddress == "*" || socket.isLoopbackBind ? Theme.sans(11) : Theme.mono(10.5))
                    .foregroundStyle(socket.isExposed ? Theme.text : Theme.text2)
                    .lineLimit(1).truncationMode(.middle)
                let n = store.inboundCount(for: socket)
                if n > 0 {
                    Text("\(n)↔").font(Theme.mono(9.5, .medium)).foregroundStyle(Theme.cyan)
                        .help("\(n) established connection\(n == 1 ? "" : "s")")
                }
            }
        } else {
            HStack(spacing: 6) {
                Circle().fill(Theme.tint(for: socket)).frame(width: 5, height: 5)
                    .help(socket.state?.rawValue ?? "UDP")
                Text(socket.remoteLabel)
                    .font(Theme.mono(10.5))
                    .foregroundStyle(Theme.text2)
                    .lineLimit(1).truncationMode(.middle)
            }
        }
    }
}

// MARK: - Process row

private struct ProcessRow: View {
    @ObservedObject var store: PortStore
    let group: ProcessGroup
    let selected: Bool
    @State private var hovering = false

    var body: some View {
        let p = group.process
        let listeners = group.listening.compactMap(\.localPort)
        let unique = Array(NSOrderedSet(array: listeners)) as? [Int] ?? listeners
        HStack(spacing: 0) {
            HStack(spacing: 9) {
                ProcIcon(process: p, size: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(p.name).font(Theme.sans(12, .medium)).foregroundStyle(Theme.text).lineLimit(1)
                    Text(verbatim: "pid \(p.pid) · \(p.user)\(p.appName.map { " · \($0)" } ?? "")")
                        .font(Theme.mono(9.5)).foregroundStyle(Theme.text3).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 4) {
                ForEach(unique.prefix(3), id: \.self) { port in
                    Text(verbatim: ":\(port)")
                        .font(Theme.mono(10, .semibold))
                        .foregroundStyle(Theme.sodium)
                        .padding(.horizontal, 5).frame(height: 17)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Theme.sodium.opacity(0.1)))
                }
                let rest = unique.count - 3
                let conns = group.sockets.count - group.listening.count
                if rest > 0 {
                    Text("+\(rest)").font(Theme.mono(9.5)).foregroundStyle(Theme.text3)
                }
                if conns > 0 {
                    Text("\(conns)↔").font(Theme.mono(9.5, .medium)).foregroundStyle(Theme.cyan.opacity(0.85))
                }
                if unique.isEmpty && conns == 0 {
                    Text("—").font(Theme.mono(10)).foregroundStyle(Theme.text4)
                }
            }
            .frame(width: 190, alignment: .leading)

            Text(Fmt.rate(store.traffic(p.pid)))
                .font(Theme.mono(10))
                .foregroundStyle(store.traffic(p.pid) > 1024 ? Theme.cyan : Theme.text3)
                .frame(width: 64, alignment: .trailing)
            Text(Fmt.cpu(p.cpu))
                .font(Theme.mono(11))
                .foregroundStyle(p.cpu > 25 ? Theme.sodium : Theme.text2)
                .frame(width: Col.cpu, alignment: .trailing)
            Text(Fmt.mem(kb: p.rssKB))
                .font(Theme.mono(11))
                .foregroundStyle(Theme.text2)
                .frame(width: Col.mem, alignment: .trailing)
        }
        .padding(.leading, 20)
        .padding(.trailing, 14)
        .frame(height: 38)
        .background(RowBackground(selected: selected, hovering: hovering, tint: Theme.sodium))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { store.selectedID = "p\(p.pid)" }
    }
}

private struct RowBackground: View {
    let selected: Bool
    let hovering: Bool
    let tint: Color
    var body: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(selected ? tint.opacity(0.09) : (hovering ? Theme.hover : .clear))
                .padding(.horizontal, 8)
            if selected {
                Capsule().fill(tint).frame(width: 2.5, height: 14).padding(.leading, 11)
            }
        }
        .animation(Motion.fade, value: hovering)
    }
}

private struct RowMenu: View {
    let store: PortStore
    let socket: SocketEntry
    let process: ProcessRecord?

    var body: some View {
        if let port = socket.localPort, socket.isListening, PortCatalog.isWebish(port) {
            Button("Open localhost:\(port)") { Actions.openInBrowser(port: port) }
            Divider()
        }
        if let port = socket.localPort { Button("Copy Port") { Actions.copy(String(port)) } }
        Button("Copy PID") { Actions.copy(String(socket.pid)) }
        Button("Copy Address") { Actions.copy(socket.isConnected ? socket.remoteLabel : socket.localLabel) }
        if let path = process?.path, !path.isEmpty {
            Button("Copy Executable Path") { Actions.copy(path) }
            Button("Reveal in Finder") { Actions.reveal(path: path) }
        }
        Divider()
        Button("Terminate (SIGTERM)") { _ = Actions.signal(socket.pid, force: false); store.refresh() }
        Button("Force Kill (SIGKILL)") { _ = Actions.signal(socket.pid, force: true); store.refresh() }
    }
}

private struct EmptyList: View {
    @ObservedObject var store: PortStore
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: store.query.isEmpty ? "dot.radiowaves.left.and.right" : "magnifyingglass")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(Theme.text3)
            Text(store.query.isEmpty ? "Nothing \(store.filter == .listening ? "listening" : "here") right now"
                                     : "No matches for “\(store.query)”")
                .font(Theme.sans(12.5, .medium))
                .foregroundStyle(Theme.text2)
            Text(store.query.isEmpty ? "Start a dev server and it will appear here instantly."
                                     : "Try a port (:3000), a process name, or an address.")
                .font(Theme.sans(11))
                .foregroundStyle(Theme.text3)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 70)
    }
}
