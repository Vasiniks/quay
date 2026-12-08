import SwiftUI

struct InspectorView: View {
    @ObservedObject var store: PortStore

    var body: some View {
        if let pid = store.selectedPID, let p = store.process(pid) {
            ProcessInspector(store: store, process: p, socket: store.selectedSocket)
                .id(pid)
                .transition(.opacity)
        } else if let pid = store.selectedPID {
            GoneState(pid: pid)
        } else {
            InspectorEmpty()
        }
    }
}

private struct ProcessInspector: View {
    @ObservedObject var store: PortStore
    let process: ProcessRecord
    let socket: SocketEntry?

    @State private var command = ""
    @State private var cwd: String?
    @State private var ancestry: [(pid: Int32, name: String)] = []
    @State private var confirmKill = false
    @State private var killNote: String?
    @State private var needsAdmin = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 18) {
                    identity
                    if let socket { socketCard(socket) }
                    metrics
                    lineage
                    commandBlock
                    socketsList
                }
                .padding(.horizontal, 18)
                .padding(.top, 16)
                .padding(.bottom, 14)
            }
            .scrollIndicators(.never)
            Rectangle().fill(Theme.hairline).frame(height: 0.5)
            actions
        }
        .task(id: process.pid) { await loadDetails() }
    }

    // MARK: Identity

    private var identity: some View {
        HStack(alignment: .top, spacing: 12) {
            ProcIcon(process: process, size: 38)
                .shadow(color: .black.opacity(0.5), radius: 6, y: 2)
            VStack(alignment: .leading, spacing: 4) {
                Text(process.name)
                    .font(Theme.sans(15, .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                HStack(spacing: 5) {
                    Tag(text: "PID \(process.pid)", color: Theme.text2)
                    Tag(text: process.user, color: process.uid == 0 ? Theme.rose : Theme.text2)
                    Tag(text: "up \(Fmt.duration(process.elapsed))", color: Theme.text3)
                }
                if !process.path.isEmpty {
                    CopyableText(text: process.path, display: Fmt.path(process.path),
                                 font: Theme.mono(10), color: Theme.text3)
                }
            }
        }
    }

    // MARK: Socket

    private func socketCard(_ s: SocketEntry) -> some View {
        let tint = Theme.tint(for: s)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: s.localPort.map { ":\($0)" } ?? ":*")
                    .font(Theme.mono(26, .semibold))
                    .foregroundStyle(tint)
                    .textSelection(.enabled)
                if let port = s.localPort, let svc = PortCatalog.name(for: port) {
                    Text(svc).font(Theme.sans(11.5)).foregroundStyle(Theme.text2)
                }
                Spacer()
                Tag(text: s.state?.short ?? "UDP", color: tint, filled: true)
            }
            VStack(spacing: 6) {
                kv("Protocol", s.protoLabel)
                kv("Local", s.localLabel, mono: true)
                if s.isConnected { kv("Remote", s.remoteLabel, mono: true) }
                if s.isListening { kv("Inbound", "\(store.inboundCount(for: s)) established") }
                kv("Traffic", "↓ \(Fmt.bytes(Double(s.rxBytes)))   ↑ \(Fmt.bytes(Double(s.txBytes)))", mono: true)
            }
            if s.isExposed {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "globe").font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.sodium)
                    Text(s.localAddress == "*"
                         ? "Bound to all interfaces — reachable from other devices on your network. Bind to 127.0.0.1 to keep it local."
                         : "Bound to \(s.localAddress) — reachable from that network.")
                        .font(Theme.sans(10.5))
                        .foregroundStyle(Theme.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(9)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.sodium.opacity(0.07)))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.sodium.opacity(0.2), lineWidth: 0.5))
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white.opacity(0.03)))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.5))
    }

    private func kv(_ k: String, _ v: String, mono: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(k).font(Theme.sans(10.5)).foregroundStyle(Theme.text3).frame(width: 62, alignment: .leading)
            Text(v).font(mono ? Theme.mono(10.5) : Theme.sans(11)).foregroundStyle(Theme.text)
                .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
            Spacer(minLength: 0)
        }
    }

    // MARK: Metrics

    private var metrics: some View {
        let cpu = store.cpuHistory[process.pid]?.values ?? []
        let mem = store.memHistory[process.pid]?.values ?? []
        let net = store.netHistory[process.pid]?.values ?? []
        return VStack(alignment: .leading, spacing: 8) {
            Eyebrow(text: "Resources", trailing: process.threads.map { "\($0) threads" })
            HStack(spacing: 6) {
                MetricCard(label: "CPU", value: Fmt.cpu(process.cpu), series: cpu, color: Theme.sodium, floor: 5)
                MetricCard(label: "Memory", value: Fmt.mem(kb: process.rssKB), series: mem, color: Theme.violet,
                           floor: (mem.max() ?? 0) * 1.05)
                MetricCard(label: "Network", value: Fmt.rate(net.last ?? 0), series: net, color: Theme.cyan, floor: 2048)
            }
        }
    }

    // MARK: Lineage

    private var lineage: some View {
        VStack(alignment: .leading, spacing: 8) {
            Eyebrow(text: "Lineage", trailing: ancestry.isEmpty ? nil : "\(ancestry.count) up")
            VStack(alignment: .leading, spacing: 0) {
                let chain = ancestry.reversed() + [(pid: process.pid, name: process.name)]
                ForEach(Array(chain.enumerated()), id: \.offset) { i, node in
                    let isSelf = node.pid == process.pid
                    HStack(spacing: 8) {
                        VStack(spacing: 0) {
                            Rectangle().fill(i == 0 ? .clear : Theme.hairlineStrong).frame(width: 1, height: 7)
                            Circle()
                                .fill(isSelf ? Theme.sodium : Theme.text4)
                                .frame(width: isSelf ? 7 : 5, height: isSelf ? 7 : 5)
                            Rectangle().fill(i == chain.count - 1 ? .clear : Theme.hairlineStrong).frame(width: 1, height: 7)
                        }
                        .frame(width: 9)
                        Text(node.name)
                            .font(Theme.sans(11.5, isSelf ? .semibold : .regular))
                            .foregroundStyle(isSelf ? Theme.text : Theme.text2)
                            .lineLimit(1)
                        Text(verbatim: "\(node.pid)")
                            .font(Theme.mono(10))
                            .foregroundStyle(Theme.text3)
                        Spacer(minLength: 0)
                    }
                    .frame(height: 19)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        // Jump to an ancestor if it owns sockets too.
                        if store.process(node.pid) != nil {
                            withAnimation(Motion.snappy) {
                                store.mode = .processes
                                store.selectedID = "p\(node.pid)"
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: Command

    private var commandBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Eyebrow(text: "Command")
            ScrollView(.vertical) {
                Text(command.isEmpty ? "…" : command)
                    .font(Theme.mono(10.5))
                    .foregroundStyle(Theme.text2)
                    .lineSpacing(2)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxHeight: 74)
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.black.opacity(0.35)))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.5))
            if let cwd {
                HStack(spacing: 6) {
                    Image(systemName: "folder").font(.system(size: 9.5)).foregroundStyle(Theme.text3)
                    CopyableText(text: cwd, display: Fmt.path(cwd), font: Theme.mono(10), color: Theme.text2)
                }
            }
        }
    }

    // MARK: Sockets

    private var socketsList: some View {
        let socks = store.sockets(of: process.pid)
        return VStack(alignment: .leading, spacing: 8) {
            Eyebrow(text: "Open sockets", trailing: "\(socks.count)")
            VStack(spacing: 2) {
                ForEach(socks.prefix(14)) { s in
                    HStack(spacing: 8) {
                        Circle().fill(Theme.tint(for: s)).frame(width: 5, height: 5)
                        Text(verbatim: s.localPort.map { ":\($0)" } ?? ":*")
                            .font(Theme.mono(10.5, .medium))
                            .foregroundStyle(s.isListening ? Theme.sodium : Theme.text)
                            .frame(width: 52, alignment: .leading)
                        Text(s.isConnected ? "→ \(s.remoteLabel)" : s.bindLabel)
                            .font(Theme.mono(10))
                            .foregroundStyle(Theme.text2)
                            .lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 4)
                        Text(s.state?.short ?? s.protoLabel)
                            .font(Theme.mono(9))
                            .foregroundStyle(Theme.text3)
                    }
                    .frame(height: 20)
                    .padding(.horizontal, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 5)
                            .fill(s.id == store.selectedID ? Theme.sodium.opacity(0.08) : .clear)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture {
                        store.mode = .ports
                        if !visibleInFilter(s) { store.filter = .all }
                        store.selectedID = s.id
                    }
                }
                if socks.count > 14 {
                    Text("+ \(socks.count - 14) more").font(Theme.sans(10)).foregroundStyle(Theme.text3)
                        .padding(.leading, 6).padding(.top, 2)
                }
            }
        }
    }

    private func visibleInFilter(_ s: SocketEntry) -> Bool {
        switch store.filter {
        case .listening: s.isListening
        case .established: s.transport == .tcp && s.isConnected
        case .udp: s.transport == .udp
        case .all: true
        }
    }

    // MARK: Actions

    private var actions: some View {
        let webPort = socket.flatMap { $0.isListening ? $0.localPort : nil }
            ?? store.sockets(of: process.pid).first(where: \.isListening)?.localPort
        return VStack(spacing: 8) {
            if let killNote {
                HStack(spacing: 6) {
                    Image(systemName: needsAdmin ? "lock.fill" : "info.circle")
                        .font(.system(size: 10))
                    Text(killNote).font(Theme.sans(10.5)).lineLimit(2)
                    Spacer()
                    if needsAdmin {
                        Button("Kill as admin…") {
                            Actions.signalAsAdmin(process.pid, force: false) { ok in
                                self.killNote = ok ? "Signal sent." : "Cancelled or failed."
                                self.needsAdmin = false
                                store.refresh()
                            }
                        }
                        .buttonStyle(.plain)
                        .font(Theme.sans(10.5, .semibold))
                        .foregroundStyle(Theme.sodium)
                    }
                }
                .foregroundStyle(Theme.text2)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            HStack(spacing: 6) {
                if let port = webPort, PortCatalog.isWebish(port) {
                    ActionButton(title: "Open :\(port)", symbol: "arrow.up.right", tint: Theme.sodium,
                                 prominent: true, help: "Open http://localhost:\(port) (⏎)") {
                        Actions.openInBrowser(port: port)
                    }
                }
                IconButton(symbol: "folder", help: "Reveal executable in Finder") {
                    Actions.reveal(path: process.appBundlePath ?? process.path)
                }
                .frame(width: 30, height: 28)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.045)))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.5))
                .disabled(process.path.isEmpty)
                IconButton(symbol: "doc.on.doc", help: "Copy command line") {
                    Actions.copy(command.isEmpty ? process.path : command)
                }
                .frame(width: 30, height: 28)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.045)))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.5))
                ActionButton(title: confirmKill ? "Confirm kill" : "Terminate",
                             symbol: confirmKill ? "exclamationmark.triangle.fill" : "xmark.octagon",
                             tint: Theme.red, prominent: confirmKill,
                             help: "SIGTERM — click twice. ⌥-click to SIGKILL (⌘⌫)") {
                    terminate(force: NSEvent.modifierFlags.contains(.option))
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .animation(Motion.snappy, value: confirmKill)
        .animation(Motion.snappy, value: killNote)
        .onReceive(NotificationCenter.default.publisher(for: .quayTerminateSelected)) { _ in
            terminate(force: false)
        }
    }

    private func terminate(force: Bool) {
        guard confirmKill else {
            confirmKill = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { confirmKill = false }
            return
        }
        confirmKill = false
        switch Actions.signal(process.pid, force: force) {
        case .ok: killNote = force ? "SIGKILL sent to \(process.pid)." : "SIGTERM sent to \(process.pid)."
                  needsAdmin = false
        case .notPermitted: killNote = "\(process.name) belongs to \(process.user)."; needsAdmin = true
        case .gone: killNote = "Process already exited."; needsAdmin = false
        case .failed(let e): killNote = e; needsAdmin = false
        }
        store.refresh()
    }

    private func loadDetails() async {
        let pid = process.pid
        let result = await Task.detached(priority: .userInitiated) { () -> (String, String?, [(pid: Int32, name: String)]) in
            (Actions.commandLine(pid), Actions.cwd(pid), LibProc.ancestry(pid))
        }.value
        command = result.0
        cwd = result.1
        ancestry = result.2
    }
}

private struct MetricCard: View {
    let label: String
    let value: String
    let series: [Double]
    let color: Color
    var floor: Double = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label.uppercased())
                .font(Theme.sans(8.5, .semibold)).tracking(0.8)
                .foregroundStyle(Theme.text3)
            Text(value)
                .font(Theme.mono(12, .semibold))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Sparkline(values: series, color: color, floor: floor)
                .frame(height: 22)
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.03)))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.5))
    }
}

private struct InspectorEmpty: View {
    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            QuayMark(size: 30, color: Theme.text4)
            VStack(spacing: 4) {
                Text("Select a port").font(Theme.sans(13, .semibold)).foregroundStyle(Theme.text2)
                Text("Inspect the process, its lineage,\nresources and every socket it holds.")
                    .font(Theme.sans(11)).foregroundStyle(Theme.text3).multilineTextAlignment(.center)
            }
            VStack(alignment: .leading, spacing: 6) {
                key("↑ ↓", "move selection")
                key("⏎", "open in browser")
                key("⌘F", "search")
                key("⌘1–4", "switch filter")
                key("⌘P", "pin open")
                key("⌥⌘P", "summon from anywhere")
            }
            .padding(.top, 6)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private func key(_ k: String, _ v: String) -> some View {
        HStack(spacing: 10) {
            Text(k).font(Theme.mono(10, .medium)).foregroundStyle(Theme.text2)
                .frame(width: 46, alignment: .trailing)
            Text(v).font(Theme.sans(10.5)).foregroundStyle(Theme.text3)
        }
    }
}

private struct GoneState: View {
    let pid: Int32
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "moon.zzz").font(.system(size: 20, weight: .light)).foregroundStyle(Theme.text3)
            Text("Process \(pid) is gone").font(Theme.sans(12.5, .medium)).foregroundStyle(Theme.text2)
            Text("It exited or closed its sockets.").font(Theme.sans(11)).foregroundStyle(Theme.text3)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension Notification.Name {
    static let quayTerminateSelected = Notification.Name("quayTerminateSelected")
}
