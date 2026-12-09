import SwiftUI

struct InspectorView: View {
    @ObservedObject var store: PortStore

    var body: some View {
        if let pid = store.selectedPID, let p = store.process(pid) {
            Details(store: store, process: p, socket: store.selectedSocket)
                .id(pid)
        } else {
            Text("Process exited")
                .font(Theme.sans(12))
                .foregroundStyle(Theme.text3)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct Details: View {
    @ObservedObject var store: PortStore
    let process: ProcessRecord
    let socket: SocketEntry?

    @State private var command = ""
    @State private var cwd: String?
    @State private var parents: [(pid: Int32, name: String)] = []
    @State private var confirmQuit = false
    @State private var note: String?
    @State private var needsAdmin = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 10) {
                        ProcIcon(process: process, size: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(process.displayName)
                                .font(Theme.sans(14, .semibold))
                                .foregroundStyle(Theme.text)
                                .lineLimit(1)
                            if let s = socket, let port = s.localPort {
                                Text(verbatim: s.isConnected ? "\(port) → \(s.remoteLabel)" : "localhost:\(port)")
                                    .font(Theme.mono(11))
                                    .foregroundStyle(Theme.text2)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        row("PID", "\(process.pid)")
                        row("User", process.user)
                        row("Running", Fmt.duration(process.elapsed))
                        row("CPU", Fmt.cpu(process.cpu))
                        row("Memory", Fmt.mem(kb: process.rssKB))
                        if let s = socket {
                            row("Bound to", s.isConnected ? s.localLabel : s.bindLabel)
                            row("Protocol", s.protoLabel + (s.state.map { " · \($0.rawValue.lowercased())" } ?? ""))
                        }
                        if let parent = parents.first {
                            row("Parent", "\(parent.name) (\(parent.pid))")
                        }
                    }

                    if socket?.isExposed == true {
                        Text("Bound to all interfaces: other devices on your network can reach it.")
                            .font(Theme.sans(11))
                            .foregroundStyle(Theme.text2)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if !process.path.isEmpty {
                        section("Path") {
                            CopyableText(text: process.path, display: Fmt.path(process.path), font: Theme.mono(10.5))
                        }
                    }
                    if let cwd {
                        section("Folder") {
                            CopyableText(text: cwd, display: Fmt.path(cwd), font: Theme.mono(10.5))
                        }
                    }
                    section("Command") {
                        Text(command.isEmpty ? "…" : command)
                            .font(Theme.mono(10.5))
                            .foregroundStyle(Theme.text2)
                            .lineLimit(6)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    let socks = store.sockets(of: process.pid)
                    if socks.count > 1 {
                        section("Sockets (\(socks.count))") {
                            VStack(alignment: .leading, spacing: 3) {
                                ForEach(socks.prefix(10)) { s in
                                    let port = s.localPort.map(String.init) ?? "*"
                                    Text(verbatim: s.isConnected ? "\(port) → \(s.remoteLabel)" : "\(port) \(s.transport.rawValue)")
                                        .font(Theme.mono(10.5))
                                        .foregroundStyle(s.id == socket?.id ? Theme.text : Theme.text3)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                }
                .padding(18)
            }

            if let note {
                HStack {
                    Text(note).font(Theme.sans(11)).foregroundStyle(Theme.text2)
                    Spacer()
                    if needsAdmin {
                        TextButton(title: "Use admin…", color: Theme.text) {
                            Actions.signalAsAdmin(process.pid, force: false) { ok in
                                self.note = ok ? "Stopped." : "Cancelled."
                                self.needsAdmin = false
                                store.refresh()
                            }
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 6)
            }

            Rectangle().fill(Theme.hairline).frame(height: 0.5)
            HStack(spacing: 18) {
                if let port = webPort {
                    TextButton(title: "Open", color: Theme.text) { Actions.openInBrowser(port: port) }
                }
                TextButton(title: "Reveal") { Actions.reveal(path: process.appBundlePath ?? process.path) }
                TextButton(title: "Copy command") { Actions.copy(command) }
                Spacer()
                TextButton(title: confirmQuit ? "Confirm" : "Quit", color: confirmQuit ? Theme.red : Theme.text2,
                           help: "Send SIGTERM (⌥-click for SIGKILL)") {
                    quit(force: NSEvent.modifierFlags.contains(.option))
                }
            }
            .padding(.horizontal, 18)
            .frame(height: 40)
        }
        .task(id: process.pid) { await load() }
        .onReceive(NotificationCenter.default.publisher(for: .quayTerminateSelected)) { _ in quit(force: false) }
    }

    private var webPort: Int? {
        if let s = socket, s.isListening { return s.localPort }
        return store.sockets(of: process.pid).first(where: \.isListening)?.localPort
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(k).font(Theme.sans(11.5)).foregroundStyle(Theme.text3).frame(width: 72, alignment: .leading)
            Text(verbatim: v).font(Theme.sans(11.5)).foregroundStyle(Theme.text)
                .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
        }
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(Theme.sans(11)).foregroundStyle(Theme.text3)
            content()
        }
    }

    private func quit(force: Bool) {
        guard confirmQuit else {
            confirmQuit = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { confirmQuit = false }
            return
        }
        confirmQuit = false
        switch Actions.signal(process.pid, force: force) {
        case .ok: note = "Stopped \(process.name)."; needsAdmin = false
        case .notPermitted: note = "Owned by \(process.user)."; needsAdmin = true
        case .gone: note = "Already exited."; needsAdmin = false
        case .failed(let e): note = e; needsAdmin = false
        }
        store.refresh()
    }

    private func load() async {
        let pid = process.pid
        command = process.command
        cwd = process.cwd
        // The scan already has command + cwd; only fall back to ps when it didn't.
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
