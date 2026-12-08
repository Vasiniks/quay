import AppKit
import Combine
import Foundation
import SwiftUI

enum SocketFilter: String, CaseIterable, Identifiable {
    case listening = "Listening"
    case established = "Connections"
    case udp = "UDP"
    case all = "All"
    var id: String { rawValue }
}

enum ViewMode: String, CaseIterable, Identifiable {
    case ports = "Ports"
    case processes = "Processes"
    var id: String { rawValue }
}

enum SortKey: String {
    case port, process, pid, cpu, mem, state, traffic
}

/// A "port opened / closed" event surfaced as a toast while collapsed.
struct PortEvent: Equatable, Identifiable {
    enum Kind { case opened, closed }
    let id = UUID()
    let kind: Kind
    let port: Int
    let proto: String
    let process: String
    let exposed: Bool
}

/// Small fixed-size history per pid for sparklines.
struct Series {
    private(set) var values: [Double] = []
    let capacity: Int
    init(capacity: Int = 48) { self.capacity = capacity }
    mutating func push(_ v: Double) {
        values.append(v)
        if values.count > capacity { values.removeFirst(values.count - capacity) }
    }
    var last: Double { values.last ?? 0 }
}

/// Processes view row: one process and everything it has open.
struct ProcessGroup: Identifiable {
    let process: ProcessRecord
    let sockets: [SocketEntry]
    var id: Int32 { process.pid }
    var listening: [SocketEntry] { sockets.filter { $0.isListening || $0.isUDPBound } }
}

@MainActor
final class PortStore: ObservableObject {
    // Data
    @Published private(set) var snapshot = Snapshot()
    @Published private(set) var pendingEvents: [PortEvent] = []
    private(set) var cpuHistory: [Int32: Series] = [:]
    private(set) var memHistory: [Int32: Series] = [:]
    private(set) var netHistory: [Int32: Series] = [:]   // bytes/s
    private var lastBytes: [Int32: UInt64] = [:]
    private var lastScanAt: Date?
    /// When each socket id first appeared (absent for sockets present at launch).
    private var firstSeen: [String: Date] = [:]
    private var hasScanned = false

    // UI state
    @Published var filter: SocketFilter = .listening
    @Published var mode: ViewMode = .ports
    @Published var query = ""
    @Published var hideSystem: Bool {
        didSet { UserDefaults.standard.set(hideSystem, forKey: "hideSystem") }
    }
    @Published var sortKey: SortKey = .port
    @Published var sortAscending = true
    @Published var selectedID: String?
    @Published var pinned = false
    @Published var refreshInterval: Double {
        didSet {
            UserDefaults.standard.set(refreshInterval, forKey: "refreshInterval")
            restartTimer()
        }
    }
    @Published var toastsEnabled: Bool {
        didSet { UserDefaults.standard.set(toastsEnabled, forKey: "toastsEnabled") }
    }
    @Published var paused = false

    private var timer: Timer?
    private var scanning = false
    private var knownListeners: Set<String>?
    private let queue = DispatchQueue(label: "quay.scan", qos: .utility)

    init() {
        let d = UserDefaults.standard
        hideSystem = d.object(forKey: "hideSystem") as? Bool ?? false
        refreshInterval = d.object(forKey: "refreshInterval") as? Double ?? 1.5
        toastsEnabled = d.object(forKey: "toastsEnabled") as? Bool ?? true
    }

    func start() {
        refresh()
        restartTimer()
    }

    private func restartTimer() {
        timer?.invalidate()
        let t = Timer(timeInterval: refreshInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        t.tolerance = refreshInterval * 0.1
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func refresh() {
        guard !scanning, !paused else { return }
        scanning = true
        queue.async {
            let snap = Scanner.scan()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.scanning = false
                self.ingest(snap)
            }
        }
    }

    private func ingest(_ snap: Snapshot) {
        let dt = lastScanAt.map { snap.takenAt.timeIntervalSince($0) } ?? 0
        lastScanAt = snap.takenAt

        // Per-pid history.
        var bytes: [Int32: UInt64] = [:]
        for s in snap.sockets { bytes[s.pid, default: 0] += s.rxBytes + s.txBytes }
        for (pid, p) in snap.processes {
            cpuHistory[pid, default: Series()].push(p.cpu)
            memHistory[pid, default: Series()].push(Double(p.rssKB) * 1024)
            let now = bytes[pid] ?? 0
            if dt > 0, let before = lastBytes[pid] {
                // Closed sockets drop out of the sum; never report negative.
                let rate = now > before ? Double(now - before) / dt : 0
                netHistory[pid, default: Series()].push(rate)
            } else {
                netHistory[pid, default: Series()].push(0)
            }
        }
        lastBytes = bytes
        let live = Set(snap.processes.keys)
        cpuHistory = cpuHistory.filter { live.contains($0.key) }
        memHistory = memHistory.filter { live.contains($0.key) }
        netHistory = netHistory.filter { live.contains($0.key) }

        diffListeners(snap)
        let now = Date()
        let ids = Set(snap.sockets.map(\.id))
        if hasScanned {
            let oldIDs = Set(snapshot.sockets.map(\.id))
            for id in ids where firstSeen[id] == nil && !oldIDs.contains(id) {
                firstSeen[id] = now
            }
        }
        firstSeen = firstSeen.filter { ids.contains($0.key) && now.timeIntervalSince($0.value) < 30 }
        hasScanned = true
        withAnimation(Motion.row) { snapshot = snap }
    }

    // MARK: Port open/close events

    private func listenerKey(_ s: SocketEntry) -> String {
        "\(s.transport.rawValue):\(s.localPort ?? 0):\(s.pid)"
    }

    private func diffListeners(_ snap: Snapshot) {
        // TCP listeners only: UDP churns constantly (mDNS, QUIC) and would toast all day.
        let listeners = snap.sockets.filter { $0.isListening }
        var byKey: [String: SocketEntry] = [:]
        for s in listeners { byKey[listenerKey(s)] = s }
        let keys = Set(byKey.keys)
        defer { knownListeners = keys }
        guard let known = knownListeners, toastsEnabled else { return }

        var events: [PortEvent] = []
        var seenPorts = Set<Int>()
        for k in keys.subtracting(known) {
            guard let s = byKey[k], let port = s.localPort, seenPorts.insert(port).inserted else { continue }
            let p = snap.processes[s.pid]
            if hideSystem, p?.isSystem == true { continue }
            events.append(PortEvent(kind: .opened, port: port, proto: s.protoLabel,
                                    process: p?.name ?? s.processHint, exposed: s.isExposed))
        }
        let oldByKey = Dictionary(snapshot.sockets.filter(\.isListening).map { (listenerKey($0), $0) },
                                  uniquingKeysWith: { a, _ in a })
        for k in known.subtracting(keys) {
            guard let s = oldByKey[k], let port = s.localPort, seenPorts.insert(port).inserted else { continue }
            let p = snapshot.processes[s.pid]
            if hideSystem, p?.isSystem == true { continue }
            events.append(PortEvent(kind: .closed, port: port, proto: s.protoLabel,
                                    process: p?.name ?? s.processHint, exposed: false))
        }
        if !events.isEmpty {
            pendingEvents.append(contentsOf: events.sorted { $0.port < $1.port }.prefix(4))
        }
    }

    func popEvent() -> PortEvent? {
        guard !pendingEvents.isEmpty else { return nil }
        return pendingEvents.removeFirst()
    }

    func clearEvents() { pendingEvents.removeAll() }

    // MARK: Derived views

    func process(_ pid: Int32) -> ProcessRecord? { snapshot.processes[pid] }

    var stats: (listening: Int, connections: Int, udp: Int, processes: Int, exposed: Int, total: Int) {
        let socks = snapshot.sockets.filter { passesSystem($0) }
        let listeningPorts = Set(socks.filter(\.isListening).compactMap(\.localPort))
        let exposed = Set(socks.filter { $0.isListening && $0.isExposed }.compactMap(\.localPort))
        return (listeningPorts.count,
                socks.filter { $0.transport == .tcp && $0.state == .established }.count,
                socks.filter { $0.transport == .udp }.count,
                Set(socks.map(\.pid)).count,
                exposed.count,
                socks.count)
    }

    private func passesSystem(_ s: SocketEntry) -> Bool {
        guard hideSystem else { return true }
        return !(snapshot.processes[s.pid]?.isSystem ?? false)
    }

    private func passesFilter(_ s: SocketEntry) -> Bool {
        switch filter {
        case .listening: s.isListening
        case .established: s.transport == .tcp && s.isConnected
        case .udp: s.transport == .udp
        case .all: true
        }
    }

    private func matches(_ s: SocketEntry, _ q: String) -> Bool {
        guard !q.isEmpty else { return true }
        let p = snapshot.processes[s.pid]
        // ":3000" or "3000" matches ports exactly-prefix; words match names/paths/addresses.
        let digits = q.hasPrefix(":") ? String(q.dropFirst()) : q
        if let _ = Int(digits) {
            if let lp = s.localPort, String(lp).hasPrefix(digits) { return true }
            if let rp = s.remotePort, String(rp).hasPrefix(digits) { return true }
            if String(s.pid).hasPrefix(digits) { return true }
        }
        let hay = [p?.name ?? s.processHint, p?.appName ?? "", s.localAddress, s.remoteAddress,
                   PortCatalog.name(for: s.localPort ?? -1) ?? "", s.state?.rawValue ?? ""]
        return hay.contains { $0.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    /// Ports view rows. Dual-stack duplicates (same pid+port on v4 and v6) are
    /// merged into one row for listeners — the kernel's split is noise here.
    var visibleSockets: [SocketEntry] {
        let q = query.trimmingCharacters(in: .whitespaces)
        var rows = snapshot.sockets.filter { passesFilter($0) && passesSystem($0) && matches($0, q) }
        if filter == .listening || filter == .udp {
            var seen = Set<String>()
            rows = rows.filter { s in
                guard s.isListening || s.isUDPBound else { return true }
                let key = "\(s.transport)\(s.localPort ?? -1)\(s.pid)\(s.isLoopbackBind)"
                return seen.insert(key).inserted
            }
        }
        return rows.sorted(by: comparator)
    }

    var visibleGroups: [ProcessGroup] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let socks = snapshot.sockets.filter { passesFilter($0) && passesSystem($0) && matches($0, q) }
        let byPid = Dictionary(grouping: socks, by: \.pid)
        let groups = byPid.compactMap { pid, s -> ProcessGroup? in
            guard let p = snapshot.processes[pid] else { return nil }
            return ProcessGroup(process: p, sockets: s.sorted { ($0.localPort ?? 0) < ($1.localPort ?? 0) })
        }
        return groups.sorted { a, b in
            let r: Bool
            switch sortKey {
            case .cpu: r = a.process.cpu < b.process.cpu
            case .mem: r = a.process.rssKB < b.process.rssKB
            case .pid: r = a.process.pid < b.process.pid
            case .port: r = (a.listening.first?.localPort ?? 99999) < (b.listening.first?.localPort ?? 99999)
            case .traffic: r = traffic(a.process.pid) < traffic(b.process.pid)
            default: r = a.process.name.localizedCaseInsensitiveCompare(b.process.name) == .orderedAscending
            }
            return sortAscending ? r : !r
        }
    }

    /// Socket appeared within the last few seconds.
    func isNew(_ s: SocketEntry) -> Bool {
        guard let t = firstSeen[s.id] else { return false }
        return Date().timeIntervalSince(t) < 8
    }

    func traffic(_ pid: Int32) -> Double { netHistory[pid]?.last ?? 0 }

    private func comparator(_ a: SocketEntry, _ b: SocketEntry) -> Bool {
        let pa = snapshot.processes[a.pid], pb = snapshot.processes[b.pid]
        func ord<T: Comparable>(_ x: T, _ y: T, tie: Bool) -> Bool {
            x == y ? tie : (sortAscending ? x < y : x > y)
        }
        let tie = (a.localPort ?? 0, a.pid, a.id) < (b.localPort ?? 0, b.pid, b.id)
        switch sortKey {
        case .port: return ord(a.localPort ?? 0, b.localPort ?? 0, tie: a.id < b.id)
        case .pid: return ord(a.pid, b.pid, tie: tie)
        case .cpu: return ord(pa?.cpu ?? 0, pb?.cpu ?? 0, tie: tie)
        case .mem: return ord(pa?.rssKB ?? 0, pb?.rssKB ?? 0, tie: tie)
        case .state: return ord(a.state?.rawValue ?? "", b.state?.rawValue ?? "", tie: tie)
        case .traffic: return ord(a.rxBytes + a.txBytes, b.rxBytes + b.txBytes, tie: tie)
        case .process:
            return ord((pa?.name ?? a.processHint).lowercased(), (pb?.name ?? b.processHint).lowercased(), tie: tie)
        }
    }

    func toggleSort(_ key: SortKey) {
        if sortKey == key { sortAscending.toggle() } else {
            sortKey = key
            sortAscending = (key == .port || key == .process || key == .pid || key == .state)
        }
    }

    // MARK: Selection

    /// Row ids in display order, whichever mode is active.
    var orderedIDs: [String] {
        mode == .ports ? visibleSockets.map(\.id) : visibleGroups.map { "p\($0.process.pid)" }
    }

    var selectedSocket: SocketEntry? {
        guard let id = selectedID else { return nil }
        return snapshot.sockets.first { $0.id == id }
    }

    /// The pid the inspector shows: selected row's process.
    var selectedPID: Int32? {
        guard let id = selectedID else { return nil }
        if id.hasPrefix("p"), let pid = Int32(id.dropFirst()) { return pid }
        return selectedSocket?.pid
    }

    func moveSelection(_ delta: Int) {
        let ids = orderedIDs
        guard !ids.isEmpty else { return }
        if let cur = selectedID, let i = ids.firstIndex(of: cur) {
            selectedID = ids[max(0, min(ids.count - 1, i + delta))]
        } else {
            selectedID = delta >= 0 ? ids.first : ids.last
        }
    }

    func sockets(of pid: Int32) -> [SocketEntry] {
        snapshot.sockets.filter { $0.pid == pid }.sorted {
            let ra = $0.isListening ? 0 : ($0.isUDPBound ? 2 : 1)
            let rb = $1.isListening ? 0 : ($1.isUDPBound ? 2 : 1)
            return ra != rb ? ra < rb : ($0.localPort ?? 0) < ($1.localPort ?? 0)
        }
    }

    /// Established connections landing on a listener (same pid, same local port).
    func inboundCount(for s: SocketEntry) -> Int {
        guard s.isListening, let port = s.localPort else { return 0 }
        return snapshot.sockets.reduce(0) {
            $0 + (($1.pid == s.pid && $1.localPort == port && $1.state == .established) ? 1 : 0)
        }
    }
}
