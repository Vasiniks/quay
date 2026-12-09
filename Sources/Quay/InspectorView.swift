import SwiftUI

struct InspectorView: View {
    @ObservedObject var store: PortStore

    var body: some View {
        if let pid = store.selectedPID, let p = store.process(pid) {
            Details(store: store, process: p, socket: store.selectedSocket)
                .id(pid)
        } else {
            VStack(spacing: 6) {
                Text("Process exited").font(Theme.sans(12.5, .medium)).foregroundStyle(Theme.text2)
                Text("It closed its sockets or quit.").font(Theme.sans(11)).foregroundStyle(Theme.text3)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct Details: View {
    @ObservedObject var store: PortStore
    let process: ProcessRecord
    let socket: SocketEntry?

    @State private var command = ""
    @State private var parents: [(pid: Int32, name: String)] = []
    @State private var confirmStop = false
    @State private var note: String?
    @State private var needsAdmin = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    if socket?.isExposed == true { exposure }
                    group("Process") {
                        row("PID", "\(process.pid)", mono: true)
                        if let parent = parents.first { row("Parent", "\(parent.name) · \(parent.pid)") }
                        row("User", process.user)
                        row("Running", Fmt.duration(process.elapsed))
                        row("CPU", Fmt.cpu(process.cpu), mono: true)
                        row("Memory", Fmt.mem(kb: process.rssKB), mono: true)
                        if let t = process.threads { row("Threads", "\(t)", mono: true) }
                    }
                    if let s = socket {
                        group("Socket") {
                            row("Protocol", s.protoLabel + (s.state.map { " · " + $0.rawValue.lowercased() } ?? ""))
                            row("Local", s.localLabel, mono: true)
                            if s.isConnected { row("Remote", s.remoteLabel, mono: true) }
                            if s.isListening { row("Clients", "\(store.inboundCount(for: s)) connected") }
                            row("Traffic", "↓ \(Fmt.bytes(Double(s.rxBytes)))  ↑ \(Fmt.bytes(Double(s.txBytes)))", mono: true)
                        }
                    }
                    group("Location") {
                        if let cwd = process.cwd, cwd != "/" {
                            copyRow("Folder", cwd)
                        }
                        if !process.path.isEmpty { copyRow("Binary", process.path) }
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Command").font(Theme.sans(10.5, .semibold)).foregroundStyle(Theme.text3)
                        Text(verbatim: command.isEmpty ? "…" : command)
                            .font(Theme.mono(10.5))
                            .foregroundStyle(Theme.text2)
                            .lineSpacing(2)
                            .lineLimit(8)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.field))
                    }
                    sockets
                }
                .padding(16)
            }
            footer
        }
        .task(id: process.pid) { await load() }
        .onReceive(NotificationCenter.default.publisher(for: .quayTerminateSelected)) { _ in stop(force: false) }
    }

    // MARK: Pieces

    private var header: some View {
        HStack(spacing: 11) {
            ProcIcon(process: process, size: 34)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(process.displayName)
                        .font(Theme.sans(15, .semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    if let project = process.project {
                        Text(project).font(Theme.sans(13)).foregroundStyle(Theme.text2).lineLimit(1)
                    }
                }
                if let port = webPort {
                    Button { Actions.openInBrowser(port: port) } label: {
                        HStack(spacing: 3) {
                            Text(verbatim: "localhost:\(port)").font(Theme.mono(11.5, .medium))
                            Image(systemName: "arrow.up.right").font(.system(size: 8.5, weight: .bold))
                        }
                        .foregroundStyle(Theme.yellowText)
                    }
                    .buttonStyle(.plain)
                    .help("Open in browser (⏎)")
                } else if let s = socket {
                    Text(verbatim: s.isConnected ? s.remoteLabel : s.localLabel)
                        .font(Theme.mono(11.5)).foregroundStyle(Theme.text2)
                }
            }
        }
    }

    private var exposure: some View {
        HStack(alignment: .top, spacing: 8) {
            Circle().fill(Theme.yellow).frame(width: 6, height: 6).padding(.top, 4)
            Text("Open to your network. Other devices can reach this port. Bind to 127.0.0.1 to keep it private.")
                .font(Theme.sans(11))
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.selection))
    }

    private var sockets: some View {
        let socks = store.sockets(of: process.pid)
        return Group {
            if socks.count > 1 {
                VStack(alignment: .leading, spacing: 6) {
                    Text("All sockets · \(socks.count)").font(Theme.sans(10.5, .semibold)).foregroundStyle(Theme.text3)
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(socks.prefix(12)) { s in
                            HStack(spacing: 8) {
                                Text(verbatim: s.localPort.map(String.init) ?? "—")
                                    .font(Theme.mono(10.5, .medium))
                                    .foregroundStyle(s.isListening ? Theme.text : Theme.text2)
                                    .frame(width: 44, alignment: .leading)
                                Text(verbatim: s.isConnected ? "→ \(s.remoteLabel)" : (s.isExposed ? "all interfaces" : "localhost"))
                                    .font(Theme.mono(10.5)).foregroundStyle(Theme.text2)
                                    .lineLimit(1).truncationMode(.middle)
                                Spacer(minLength: 4)
                                Text(s.state.map { $0.short.lowercased() } ?? "udp")
                                    .font(Theme.mono(9.5)).foregroundStyle(Theme.text3)
                            }
                            .padding(.horizontal, 6)
                            .frame(height: 20)
                            .background(RoundedRectangle(cornerRadius: 4)
                                .fill(s.id == socket?.id ? Theme.selection : .clear))
                            .contentShape(Rectangle())
                            .onTapGesture { select(s) }
                        }
                    }
                }
            }
        }
    }

    private var footer: some View {
        VStack(spacing: 0) {
            if let note {
                HStack(spacing: 8) {
                    Text(note).font(Theme.sans(11)).foregroundStyle(Theme.text2).lineLimit(2)
                    Spacer()
                    if needsAdmin {
                        PillButton(title: "Use admin…") {
                            Actions.signalAsAdmin(process.pid, force: false) { ok in
                                self.note = ok ? "Stopped." : "Cancelled."
                                self.needsAdmin = false
                                store.refresh()
                            }
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            }
            Rectangle().fill(Theme.hairline).frame(height: 0.5)
            HStack(spacing: 6) {
                if let port = webPort {
                    PillButton(title: "Open", symbol: "arrow.up.right", primary: true, help: "Open localhost:\(port)") {
                        Actions.openInBrowser(port: port)
                    }
                }
                PillButton(title: "", symbol: "folder", help: "Show the folder (or binary) in Finder") {
                    Actions.reveal(path: process.project != nil ? process.cwd! : (process.appBundlePath ?? process.path))
                }
                PillButton(title: "", symbol: "doc.on.doc", help: "Copy the full command") {
                    Actions.copy(command)
                }
                Spacer(minLength: 0)
                PillButton(title: confirmStop ? "Confirm" : "Stop", destructive: true,
                           help: "SIGTERM, press twice (⌥-click for SIGKILL)") {
                    stop(force: NSEvent.modifierFlags.contains(.option))
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 44)
        }
        .animation(.smooth(duration: 0.2), value: note)
    }

    private func group<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(Theme.sans(10.5, .semibold)).foregroundStyle(Theme.text3)
            VStack(alignment: .leading, spacing: 5) { content() }
        }
    }

    private func row(_ k: String, _ v: String, mono: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(k).font(Theme.sans(11.5)).foregroundStyle(Theme.text2).frame(width: 70, alignment: .leading)
            Text(verbatim: v).font(mono ? Theme.mono(11) : Theme.sans(11.5)).foregroundStyle(Theme.text)
                .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
            Spacer(minLength: 0)
        }
    }

    private func copyRow(_ k: String, _ path: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(k).font(Theme.sans(11.5)).foregroundStyle(Theme.text2).frame(width: 70, alignment: .leading)
            CopyableText(text: path, display: Fmt.path(path), font: Theme.mono(10.5))
            Spacer(minLength: 0)
        }
    }

    // MARK: Behaviour

    private var webPort: Int? {
        if let s = socket {
            guard s.isListening, let p = s.localPort, PortCatalog.isWebish(p) else { return nil }
            return p
        }
        return store.sockets(of: process.pid).first(where: \.isListening)?.localPort
    }

    private func select(_ s: SocketEntry) {
        if store.filter == .all && !(s.isListening || s.isUDPBound) { store.filter = .connections }
        if store.filter == .connections && !s.isConnected { store.filter = .all }
        if store.filter == .sites && !store.isSite(s) { store.filter = s.isConnected ? .connections : .all }
        store.selectedID = s.id
    }

    private func stop(force: Bool) {
        guard confirmStop else {
            confirmStop = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { confirmStop = false }
            return
        }
        confirmStop = false
        switch Actions.signal(process.pid, force: force) {
        case .ok: note = "Sent \(force ? "SIGKILL" : "SIGTERM") to \(process.displayName)."; needsAdmin = false
        case .notPermitted: note = "Owned by \(process.user)."; needsAdmin = true
        case .gone: note = "Already exited."; needsAdmin = false
        case .failed(let e): note = e; needsAdmin = false
        }
        store.refresh()
    }

    private func load() async {
        let pid = process.pid
        command = process.command
        let needsCommand = process.command.isEmpty
        let r = await Task.detached(priority: .userInitiated) {
            (needsCommand ? Actions.commandLine(pid) : nil, LibProc.ancestry(pid))
        }.value
        if let c = r.0 { command = c }
        parents = r.1
    }
}

extension Notification.Name {
    static let quayTerminateSelected = Notification.Name("quayTerminateSelected")
}
