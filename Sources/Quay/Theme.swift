import AppKit
import SwiftUI

/// Quay's visual language: an ink-black instrument panel with sodium-lamp
/// amber for listeners (the thing you came to see), cool cyan for live
/// connections, violet for datagrams. Everything else steps back in greys.
enum Theme {
    static let ink = Color(hex: 0x08090B)
    static let shell = Color(hex: 0x0C0D10)
    static let surface = Color(hex: 0x121419)
    static let raised = Color(hex: 0x181B21)
    static let hover = Color.white.opacity(0.035)
    static let selection = Color(hex: 0xFFB547).opacity(0.10)
    static let hairline = Color.white.opacity(0.07)
    static let hairlineStrong = Color.white.opacity(0.12)

    static let text = Color(hex: 0xE9EAEC)
    static let text2 = Color(hex: 0x9097A1)
    static let text3 = Color(hex: 0x5C626C)
    static let text4 = Color(hex: 0x3A3F47)

    static let sodium = Color(hex: 0xFFB547)
    static let cyan = Color(hex: 0x5CD0FF)
    static let violet = Color(hex: 0xB79BFF)
    static let mint = Color(hex: 0x5EE3A1)
    static let red = Color(hex: 0xFF5F57)
    static let rose = Color(hex: 0xFF7A90)

    static func tint(for s: SocketEntry) -> Color {
        if s.transport == .udp { return violet }
        switch s.state {
        case .listen: return sodium
        case .established: return cyan
        case .closeWait, .lastAck, .closing: return rose
        case .timeWait, .finWait1, .finWait2, .closed: return text3
        case .synSent, .synReceived: return mint
        default: return text2
        }
    }

    // Type. SF Mono for anything you might copy or compare digit-by-digit;
    // SF Pro for words.
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
    static func sans(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .default)
    }
    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

/// SwiftUI animation vocabulary for in-panel changes (the panel frame itself
/// is driven by `SpringRect` in the edge controller).
enum Motion {
    static let snappy = Animation.smooth(duration: 0.22, extraBounce: 0.0)
    static let row = Animation.smooth(duration: 0.28, extraBounce: 0.02)
    static let fade = Animation.easeOut(duration: 0.14)
    static let tint = Animation.easeInOut(duration: 0.4)
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }
}

enum Fmt {
    static func bytes(_ b: Double) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var v = b, i = 0
        while v >= 1024, i < units.count - 1 { v /= 1024; i += 1 }
        return i == 0 ? "\(Int(v)) B" : String(format: v < 10 ? "%.1f %@" : "%.0f %@", v, units[i])
    }

    static func rate(_ bps: Double) -> String {
        bps < 1 ? "0 B/s" : bytes(bps) + "/s"
    }

    static func mem(kb: UInt64) -> String { bytes(Double(kb) * 1024) }

    static func cpu(_ v: Double) -> String {
        v < 10 ? String(format: "%.1f%%", v) : String(format: "%.0f%%", v)
    }

    static func duration(_ s: TimeInterval) -> String {
        let s = Int(s)
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m \(s % 60)s" }
        if s < 86400 { return "\(s / 3600)h \((s % 3600) / 60)m" }
        return "\(s / 86400)d \((s % 86400) / 3600)h"
    }

    /// Abbreviates $HOME to ~.
    static func path(_ p: String) -> String {
        let home = NSHomeDirectory()
        return p.hasPrefix(home) ? "~" + p.dropFirst(home.count) : p
    }
}

/// Well-known and dev-ecosystem port names. A port number alone tells you
/// little; "5173 · vite" tells you what to go and look at.
enum PortCatalog {
    static let names: [Int: String] = [
        20: "ftp-data", 21: "ftp", 22: "ssh", 23: "telnet", 25: "smtp", 53: "dns", 67: "dhcp",
        80: "http", 88: "kerberos", 110: "pop3", 123: "ntp", 137: "netbios", 138: "netbios",
        139: "smb", 143: "imap", 161: "snmp", 389: "ldap", 443: "https", 445: "smb",
        465: "smtps", 500: "ike", 548: "afp", 587: "submission", 631: "ipp/cups",
        993: "imaps", 995: "pop3s", 1080: "socks", 1194: "openvpn", 1420: "tauri",
        1433: "mssql", 1521: "oracle", 1883: "mqtt", 2049: "nfs", 2375: "docker",
        2376: "docker-tls", 3000: "dev server", 3001: "dev server", 3306: "mysql",
        3389: "rdp", 3283: "remote desktop", 4000: "dev server", 4200: "angular",
        4321: "astro", 4317: "otlp grpc", 4318: "otlp http", 4500: "ipsec nat",
        5000: "airplay / flask", 5001: "dev server", 5037: "adb", 5173: "vite",
        5174: "vite", 5222: "xmpp", 5353: "mdns", 5432: "postgres", 5500: "live server",
        5555: "adb", 5672: "amqp", 5900: "vnc", 5984: "couchdb", 6000: "x11",
        6006: "storybook", 6379: "redis", 6443: "kubernetes", 6463: "discord rpc",
        7000: "airplay", 7070: "rtsp", 7474: "neo4j", 8000: "http-alt", 8008: "http-alt",
        8080: "http-alt", 8081: "metro", 8443: "https-alt", 8888: "jupyter",
        9000: "php-fpm / minio", 9090: "prometheus", 9092: "kafka", 9200: "elasticsearch",
        9229: "node inspector", 9418: "git", 9999: "dev", 11211: "memcached",
        11434: "ollama", 15672: "rabbitmq ui", 19000: "expo", 19006: "expo web",
        24678: "vite hmr", 27017: "mongodb", 49152: "dynamic",
    ]

    static func name(for port: Int) -> String? { names[port] }

    /// Ports a browser can plausibly open.
    static func isWebish(_ port: Int) -> Bool {
        let notWeb: Set<Int> = [22, 25, 53, 3306, 5432, 6379, 27017, 11211, 5353, 9092, 1883, 5672, 2049, 445, 139, 137]
        return !notWeb.contains(port)
    }
}

/// App / executable icons, cached by path.
@MainActor
enum IconCache {
    private static var cache: [String: NSImage] = [:]

    static func icon(for p: ProcessRecord?) -> NSImage {
        let key = p?.appBundlePath ?? p?.path ?? ""
        if let hit = cache[key] { return hit }
        let img: NSImage
        if key.isEmpty {
            img = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil) ?? NSImage()
        } else {
            img = NSWorkspace.shared.icon(forFile: key)
        }
        img.size = NSSize(width: 64, height: 64)
        cache[key] = img
        return img
    }
}
