import Foundation

enum Transport: String, Hashable, Sendable {
    case tcp, udp
    var label: String { rawValue.uppercased() }
}

enum IPFamily: String, Hashable, Sendable {
    case v4 = "4", v6 = "6", dual = "46"
}

enum TCPState: String, Hashable, Sendable {
    case listen = "LISTEN"
    case established = "ESTABLISHED"
    case synSent = "SYN_SENT"
    case synReceived = "SYN_RCVD"
    case finWait1 = "FIN_WAIT_1"
    case finWait2 = "FIN_WAIT_2"
    case closeWait = "CLOSE_WAIT"
    case closing = "CLOSING"
    case lastAck = "LAST_ACK"
    case timeWait = "TIME_WAIT"
    case closed = "CLOSED"
    case unknown = "?"

    var short: String {
        switch self {
        case .listen: "LISTEN"
        case .established: "ESTAB"
        case .synSent: "SYN→"
        case .synReceived: "SYN←"
        case .finWait1: "FIN 1"
        case .finWait2: "FIN 2"
        case .closeWait: "CLOSE_W"
        case .closing: "CLOSING"
        case .lastAck: "LAST_ACK"
        case .timeWait: "TIME_W"
        case .closed: "CLOSED"
        case .unknown: "—"
        }
    }
}

/// One socket as reported by the kernel (via netstat -anv).
struct SocketEntry: Identifiable, Hashable, Sendable {
    let transport: Transport
    let family: IPFamily
    let localAddress: String     // "*", "127.0.0.1", "::1", "fe80::1%lo0"
    let localPort: Int?          // nil for "*"
    let remoteAddress: String    // "*" for unconnected
    let remotePort: Int?
    let state: TCPState?         // nil for UDP
    let rxBytes: UInt64
    let txBytes: UInt64
    let pid: Int32
    let processHint: String      // truncated name from netstat
    let gencnt: String           // kernel generation count: unique per socket

    var id: String { gencnt.isEmpty ? "\(transport)\(family)\(localAddress):\(localPort ?? 0)>\(remoteAddress):\(remotePort ?? 0)#\(pid)" : gencnt }

    var isListening: Bool { state == .listen }
    var isUDPBound: Bool { transport == .udp && remoteAddress == "*" }
    var isConnected: Bool { remoteAddress != "*" }

    var protoLabel: String { transport.label + family.rawValue }

    var isLoopbackBind: Bool {
        Self.isLoopback(localAddress)
    }

    /// Listener reachable from other machines: bound to all interfaces or to a
    /// non-loopback address. Shown as a warning — the single most useful
    /// security fact about a dev server.
    var isExposed: Bool {
        guard isListening || isUDPBound else { return false }
        return !isLoopbackBind
    }

    var bindLabel: String {
        switch localAddress {
        case "*": "all interfaces"
        case "127.0.0.1", "::1", "localhost": "loopback"
        default: localAddress
        }
    }

    var remoteLabel: String {
        guard isConnected else { return "—" }
        let host = Self.isLoopback(remoteAddress) ? "localhost" : remoteAddress
        return Self.join(host, remotePort)
    }

    var localLabel: String { Self.join(localAddress == "*" ? "*" : localAddress, localPort) }

    static func join(_ host: String, _ port: Int?) -> String {
        let p = port.map(String.init) ?? "*"
        return host.contains(":") ? "[\(host)]:\(p)" : "\(host):\(p)"
    }

    static func isLoopback(_ a: String) -> Bool {
        a == "::1" || a.hasPrefix("127.") || a == "localhost" || a.hasPrefix("fe80::1%lo")
    }
}

/// Process metadata joined onto sockets.
struct ProcessRecord: Identifiable, Hashable, Sendable {
    let pid: Int32
    var ppid: Int32
    var uid: UInt32
    var user: String
    var name: String          // full executable name (not netstat's 16-char cut)
    var path: String          // absolute executable path, "" if unreadable
    var cpu: Double           // %, ps-style (100 = one core)
    var rssKB: UInt64
    var elapsed: TimeInterval // seconds since launch
    var threads: Int?         // only readable for our own uid
    var command: String = ""  // full command line
    var cwd: String?          // working directory (own processes only)

    /// What a human calls it: "vite" rather than "node".
    var displayName: String {
        if let tool = DevTool.detect(name: name, command: command) { return tool }
        // "python3.14" → "python"
        if name.hasPrefix("python") { return "python" }
        return name
    }

    /// Project folder name for a dev server ("another test").
    var project: String? {
        guard let cwd, cwd != "/", cwd != NSHomeDirectory() else { return nil }
        return (cwd as NSString).lastPathComponent
    }

    var id: Int32 { pid }

    /// Outermost .app bundle the executable lives in, if any. Chrome helpers
    /// resolve to Google Chrome.app — which is what a human recognises.
    var appBundlePath: String? {
        guard let r = path.range(of: ".app/") else { return path.hasSuffix(".app") ? path : nil }
        return String(path[..<r.lowerBound]) + ".app"
    }

    var appName: String? {
        appBundlePath.map { (($0 as NSString).lastPathComponent as NSString).deletingPathExtension }
    }

    var isSystem: Bool {
        uid == 0 || (uid < 500 && uid != UInt32(getuid()))
            || path.hasPrefix("/System/") || path.hasPrefix("/usr/libexec/")
            || path.hasPrefix("/usr/sbin/") || path.hasPrefix("/sbin/")
    }
}

/// One immutable scan result.
struct Snapshot: Sendable {
    var sockets: [SocketEntry] = []
    var processes: [Int32: ProcessRecord] = [:]
    var takenAt = Date.distantPast
    var scanMillis: Double = 0
}

/// Recognises the dev tool behind a generic runtime from its command line.
enum DevTool {
    static let runtimes = ["node", "bun", "deno", "python", "ruby", "php", "java"]
    static let tools = [
        "vite", "next", "astro", "nuxt", "remix", "svelte-kit", "webpack", "parcel", "react-scripts",
        "expo", "storybook", "wrangler", "esbuild", "turbo", "nodemon", "tsx", "ts-node", "serve",
        "http-server", "live-server", "eleventy", "gatsby", "docusaurus", "vitepress", "angular",
        "ng", "vue-cli-service", "uvicorn", "gunicorn", "flask", "django", "streamlit", "jupyter",
        "http.server", "rails", "jekyll", "puma", "hugo", "artisan",
    ]

    static func detect(name: String, command: String) -> String? {
        let lower = name.lowercased()
        guard runtimes.contains(where: { lower.hasPrefix($0) }) else { return nil }
        let args = command.split(separator: " ").dropFirst().prefix(6)
        for a in args {
            if a.hasPrefix("-") { continue }
            let base = ((String(a) as NSString).lastPathComponent as NSString).deletingPathExtension
            if base == "manage", command.contains("runserver") { return "django" }
            if let t = tools.first(where: { base == $0 || base.hasPrefix($0 + "-") }) {
                return t == "ng" ? "angular" : t
            }
        }
        return nil
    }
}
