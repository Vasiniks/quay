import AppKit
import Carbon.HIToolbox
import Foundation

enum Actions {
    enum KillResult: Equatable {
        case ok
        case notPermitted
        case gone
        case failed(String)
    }

    static func signal(_ pid: Int32, force: Bool) -> KillResult {
        guard pid > 1 else { return .notPermitted }
        if Darwin.kill(pid, force ? SIGKILL : SIGTERM) == 0 { return .ok }
        switch errno {
        case EPERM: return .notPermitted
        case ESRCH: return .gone
        default: return .failed(String(cString: strerror(errno)))
        }
    }

    /// Escalate through the standard macOS admin prompt. Runs off the main
    /// thread: the auth dialog blocks until answered.
    static func signalAsAdmin(_ pid: Int32, force: Bool, completion: @escaping @MainActor (Bool) -> Void) {
        let sig = force ? "-9" : "-15"
        let source = "do shell script \"/bin/kill \(sig) \(pid)\" with administrator privileges"
        DispatchQueue.global(qos: .userInitiated).async {
            var err: NSDictionary?
            let ok = NSAppleScript(source: source)?.executeAndReturnError(&err) != nil
            DispatchQueue.main.async { completion(ok) }
        }
    }

    static func openInBrowser(port: Int) {
        let scheme = (port == 443 || port == 8443) ? "https" : "http"
        if let url = URL(string: "\(scheme)://localhost:\(port)") {
            NSWorkspace.shared.open(url)
        }
    }

    static func reveal(path: String) {
        guard !path.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// Full command line (works for any user's process).
    static func commandLine(_ pid: Int32) -> String {
        Shell.run("/bin/ps", ["-ww", "-o", "command=", "-p", String(pid)])
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Working directory — readable only for our own processes.
    static func cwd(_ pid: Int32) -> String? {
        let out = Shell.run("/usr/sbin/lsof", ["-a", "-p", String(pid), "-d", "cwd", "-Fn"])
        return out.split(separator: "\n").first { $0.hasPrefix("n/") }.map { String($0.dropFirst()) }
    }
}

/// System-wide hotkey via Carbon (no Accessibility permission needed).
final class HotKey {
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void

    nonisolated(unsafe) private static var instances: [UInt32: HotKey] = [:]

    init(keyCode: UInt32, modifiers: UInt32, id: UInt32 = 1, action: @escaping () -> Void) {
        self.action = action
        HotKey.instances[id] = self
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            HotKey.instances[hk.id]?.action()
            return noErr
        }, 1, &spec, nil, &handler)
        let hkID = EventHotKeyID(signature: OSType(0x51554159), id: id) // 'QUAY'
        RegisterEventHotKey(keyCode, modifiers, hkID, GetApplicationEventTarget(), 0, &ref)
    }

    deinit {
        if let ref { UnregisterEventHotKey(ref) }
        if let handler { RemoveEventHandler(handler) }
    }
}
