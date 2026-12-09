import AppKit
import Carbon.HIToolbox
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = PortStore()
    let edge = EdgeModel()
    private var panel: EdgePanel?
    private var controller: EdgeController?
    private var hotKey: HotKey?
    private var outsideClickMonitor: Any?
    private var keyMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if CommandLine.arguments.contains("--dump") {
            dumpAndQuit()
            return
        }
        terminateOlderInstances()

        let panel = EdgePanel()
        let host = FirstMouseHostingView(rootView: IslandView(edge: edge, store: store))
        panel.contentView = host
        host.translatesAutoresizingMaskIntoConstraints = true
        host.autoresizingMask = [.width, .height]
        self.panel = panel
        if CommandLine.arguments.contains("--light") { panel.appearance = NSAppearance(named: .aqua) }

        let controller = EdgeController(panel: panel, model: edge, store: store)
        self.controller = controller
        controller.start()
        store.start()
        if CommandLine.arguments.contains("--expanded") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { controller.expand(sticky: true) }
            let args = CommandLine.arguments
            if args.contains("--sites") { store.filter = .sites }
            if args.contains("--settings") { store.showSettings = true }
            if let i = args.firstIndex(of: "--select-port"), i + 1 < args.count, let port = Int(args[i + 1]) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [store] in
                    store.selectedID = store.visibleSockets.first { $0.localPort == port }?.id
                }
            }
        }

        // Clicking anywhere else dismisses an open dashboard (unless pinned).
        // Global mouse-button monitors need no special permission.
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.controller?.handleOutsideClick() }
        }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // Local monitors are delivered on the main thread.
            guard let self else { return event }
            nonisolated(unsafe) let e = event
            nonisolated(unsafe) var result: NSEvent?
            MainActor.assumeIsolated { result = self.handleKey(e) }
            return result
        }

        // ⌥⌘P: summon / dismiss from anywhere.
        hotKey = HotKey(keyCode: UInt32(kVK_ANSI_P), modifiers: UInt32(cmdKey | optionKey)) { [weak self] in
            DispatchQueue.main.async { self?.controller?.toggleFromHotkey() }
        }
    }

    /// Newest instance wins, so rebuilding and relaunching never leaves two islands.
    private func terminateOlderInstances() {
        guard let bid = Bundle.main.bundleIdentifier else { return }
        let me = ProcessInfo.processInfo.processIdentifier
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: bid)
        where app.processIdentifier != me && app.processIdentifier < me {
            app.terminate()
        }
    }

    // MARK: Keyboard (only while the panel is key)

    private func handleKey(_ e: NSEvent) -> NSEvent? {
        guard let panel, e.window === panel, edge.isExpanded else { return e }
        let flags = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let cmd = flags.contains(.command)
        let editing = panel.firstResponder is NSTextView
        let chars = e.charactersIgnoringModifiers?.lowercased() ?? ""

        switch Int(e.keyCode) {
        case kVK_Escape:
            if !store.query.isEmpty { store.query = "" } else { controller?.collapse() }
            return nil
        case kVK_DownArrow:
            store.moveSelection(1); return nil
        case kVK_UpArrow:
            store.moveSelection(-1); return nil
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if let s = store.selectedSocket, s.isListening, let port = s.localPort {
                Actions.openInBrowser(port: port)
            } else if let pid = store.selectedPID,
                      let port = store.sockets(of: pid).first(where: \.isListening)?.localPort {
                Actions.openInBrowser(port: port)
            } else {
                store.moveSelection(0)
            }
            return nil
        case kVK_Delete where cmd && !editing:
            NotificationCenter.default.post(name: .quayTerminateSelected, object: nil)
            return nil
        default: break
        }

        guard cmd else { return e }
        switch chars {
        case "f": edge.focusSearchToken += 1; return nil
        case "p": store.pinned.toggle(); return nil
        case "r": store.refresh(); return nil
        case "1": store.showSettings = false; store.filter = .all; return nil
        case "2": store.showSettings = false; store.filter = .sites; return nil
        case "3": store.showSettings = false; store.filter = .connections; return nil
        case ",": store.showSettings.toggle(); return nil
        case "w": controller?.collapse(); return nil
        case "q": NSApp.terminate(nil); return nil
        case "c" where !editing:
            if let s = store.selectedSocket {
                Actions.copy(s.localPort.map(String.init) ?? String(s.pid))
            } else if let pid = store.selectedPID {
                Actions.copy(String(pid))
            }
            return nil
        default: return e
        }
    }

    // MARK: Diagnostics

    /// `Quay --dump`: print what the scanner sees and exit. Used to verify
    /// parsing against the live kernel table without any UI.
    private func dumpAndQuit() {
        _ = Scanner.scan()
        Thread.sleep(forTimeInterval: 1)
        let snap = Scanner.scan()
        let listening = snap.sockets.filter(\.isListening)
        print("sockets=\(snap.sockets.count) listening=\(listening.count) processes=\(snap.processes.count) scan=\(Int(snap.scanMillis))ms")
        for s in listening.sorted(by: { ($0.localPort ?? 0) < ($1.localPort ?? 0) }) {
            let p = snap.processes[s.pid]
            print(String(format: "%-6@ %-6d %-16@ %-28@ pid=%-6d user=%-10@ cpu=%5.1f rss=%@ %@",
                         s.protoLabel, s.localPort ?? 0, s.bindLabel, p?.name ?? s.processHint, s.pid,
                         p?.user ?? "?", p?.cpu ?? 0, Fmt.mem(kb: p?.rssKB ?? 0), s.isExposed ? "EXPOSED" : ""))
        }
        print("— own-process detail (tool · project · cwd · command)")
        for s in listening where snap.processes[s.pid]?.uid == getuid() {
            let p = snap.processes[s.pid]!
            print("  \(s.localPort ?? 0) \(p.displayName) · \(p.project ?? "-") · threads=\(p.threads ?? -1) · \(String(p.command.prefix(70)))")
        }
        let other = Dictionary(grouping: snap.sockets.filter { !$0.isListening }) { $0.state?.rawValue ?? "UDP" }
        print("non-listening:", other.mapValues(\.count))
        exit(0)
    }
}

@main
enum QuayMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
