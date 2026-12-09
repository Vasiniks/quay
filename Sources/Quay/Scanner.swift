import Darwin
import Foundation

/// Reads the kernel's socket table and the processes behind it.
///
/// Sources, chosen for coverage without root:
/// - `netstat -anv` lists EVERY socket on the machine with its owning
///   `process:pid` and byte counters (libproc / lsof only see your own uid).
/// - libproc `proc_pidpath` + short BSD info give full path and ppid for any pid.
/// - one batched `ps` call gives cpu / rss / uid / elapsed for any pid.
enum Scanner {
    static func scan() -> Snapshot {
        let t0 = Date()
        var snap = Snapshot()
        let out = Shell.run("/usr/sbin/netstat", ["-anvW"])
        snap.sockets = parseNetstat(out)
        let pids = Array(Set(snap.sockets.map(\.pid))).filter { $0 > 0 }
        snap.processes = processes(for: pids)
        snap.takenAt = Date()
        snap.scanMillis = Date().timeIntervalSince(t0) * 1000
        return snap
    }

    // MARK: netstat

    static func parseNetstat(_ text: String) -> [SocketEntry] {
        var result: [SocketEntry] = []
        result.reserveCapacity(512)
        for raw in text.split(separator: "\n", omittingEmptySubsequences: true) {
            guard raw.hasPrefix("tcp") || raw.hasPrefix("udp") else { continue }
            if let s = parseLine(Substring(raw)) { result.append(s) }
        }
        return result
    }

    /// Columns: proto recvq sendq local foreign [state] rx tx rhiwat shiwat
    /// <process name, may contain spaces>:pid  state options gencnt flags flags1 usecnt rtncnt fltrs
    static func parseLine(_ line: Substring) -> SocketEntry? {
        let tok = line.split(separator: " ", omittingEmptySubsequences: true)
        guard tok.count >= 17 else { return nil }
        let proto = tok[0]
        let transport: Transport = proto.hasPrefix("tcp") ? .tcp : .udp
        let fam: IPFamily = proto.hasSuffix("46") ? .dual : (proto.hasSuffix("6") ? .v6 : .v4)
        let (la, lp) = splitAddress(tok[3])
        let (ra, rp) = splitAddress(tok[4])
        var i = 5
        var state: TCPState?
        if transport == .tcp {
            state = TCPState(rawValue: String(tok[5])) ?? .unknown
            i = 6
        }
        // From the tail: 8 fixed trailing columns.
        let tailCount = 8
        guard tok.count >= i + 4 + 1 + tailCount else { return nil }
        let rx = UInt64(tok[i]) ?? 0
        let tx = UInt64(tok[i + 1]) ?? 0
        let procStart = i + 4
        let procEnd = tok.count - tailCount   // exclusive
        guard procEnd > procStart else { return nil }
        let procField = tok[procStart..<procEnd].joined(separator: " ")
        guard let colon = procField.lastIndex(of: ":"),
              let pid = Int32(procField[procField.index(after: colon)...]) else { return nil }
        let hint = String(procField[..<colon])
        let gencnt = String(tok[tok.count - 6])
        return SocketEntry(transport: transport, family: fam,
                           localAddress: la, localPort: lp,
                           remoteAddress: ra, remotePort: rp,
                           state: state, rxBytes: rx, txBytes: tx,
                           pid: pid, processHint: hint, gencnt: gencnt)
    }

    /// "127.0.0.1.8080" / "*.443" / "fe80::1%lo0.5353" / "*.*"
    static func splitAddress(_ s: Substring) -> (String, Int?) {
        guard let dot = s.lastIndex(of: ".") else { return (String(s), nil) }
        let host = String(s[..<dot])
        let port = Int(s[s.index(after: dot)...])
        return (host, port)
    }

    // MARK: processes

    static func processes(for pids: [Int32]) -> [Int32: ProcessRecord] {
        guard !pids.isEmpty else { return [:] }
        var map: [Int32: ProcessRecord] = [:]
        // ps: one call for every pid. -ww so nothing is cut.
        let list = pids.map(String.init).joined(separator: ",")
        let out = Shell.run("/bin/ps", ["-ww", "-o", "pid=,ppid=,uid=,%cpu=,rss=,etime=,command=", "-p", list])
        for line in out.split(separator: "\n") {
            let p = line.split(separator: " ", maxSplits: 6, omittingEmptySubsequences: true)
            guard p.count >= 6, let pid = Int32(p[0]) else { continue }
            let uid = UInt32(p[2]) ?? 0
            map[pid] = ProcessRecord(
                pid: pid, ppid: Int32(p[1]) ?? 0, uid: uid, user: userName(uid),
                name: "", path: "", cpu: Double(p[3]) ?? 0, rssKB: UInt64(p[4]) ?? 0,
                elapsed: parseEtime(String(p[5])), threads: nil,
                command: p.count > 6 ? String(p[6]) : "")
        }
        for pid in pids {
            var rec = map[pid] ?? ProcessRecord(pid: pid, ppid: 0, uid: 0, user: "?", name: "",
                                                path: "", cpu: 0, rssKB: 0, elapsed: 0, threads: nil)
            let path = LibProc.path(pid)
            rec.path = path
            rec.name = path.isEmpty ? LibProc.name(pid) : friendlyName(path)
            if let t = LibProc.threads(pid) { rec.threads = t }
            map[pid] = rec
        }
        // Working directories for our own processes: tells you WHICH project a
        // dev server is. Cached per pid — a process's cwd almost never moves.
        let me = UInt32(getuid())
        let ours = pids.filter { map[$0]?.uid == me }
        cwdLock.lock()
        cwdCache = cwdCache.filter { pids.contains($0.key) }
        let missing = ours.filter { cwdCache[$0] == nil }
        cwdLock.unlock()
        if !missing.isEmpty {
            let out = Shell.run("/usr/sbin/lsof", ["-a", "-d", "cwd", "-Fn", "-p", missing.map(String.init).joined(separator: ",")])
            var cur: Int32?
            var found: [Int32: String] = [:]
            for line in out.split(separator: "\n") {
                if line.hasPrefix("p") { cur = Int32(line.dropFirst()) }
                else if line.hasPrefix("n"), let c = cur { found[c] = String(line.dropFirst()) }
            }
            cwdLock.lock()
            for pid in missing { cwdCache[pid] = found[pid] ?? "" }
            cwdLock.unlock()
        }
        cwdLock.lock()
        for pid in ours { if let c = cwdCache[pid], !c.isEmpty { map[pid]?.cwd = c } }
        cwdLock.unlock()
        return map
    }

    nonisolated(unsafe) private static var cwdCache: [Int32: String] = [:]
    private static let cwdLock = NSLock()

    /// Executables named after their version ("~/.local/share/claude/versions/2.1.339")
    /// read as noise; walk up to the first component that names the tool.
    static func friendlyName(_ path: String) -> String {
        let comps = (path as NSString).pathComponents
        guard let last = comps.last else { return path }
        let isVersion: (String) -> Bool = { $0.allSatisfy { $0.isNumber || $0 == "." || $0 == "-" } && $0.contains(".") }
        guard isVersion(last) else { return last }
        let skip: Set<String> = ["versions", "bin", "current", "libexec", "share", "lib"]
        for c in comps.dropLast().reversed() where !skip.contains(c) && !isVersion(c) && c != "/" {
            return "\(c) \(last)"
        }
        return last
    }

    /// ps etime: [[dd-]hh:]mm:ss
    static func parseEtime(_ s: String) -> TimeInterval {
        var days = 0.0
        var rest = Substring(s)
        if let dash = s.firstIndex(of: "-") {
            days = Double(s[..<dash]) ?? 0
            rest = s[s.index(after: dash)...]
        }
        let parts = rest.split(separator: ":").compactMap { Double($0) }
        var secs = 0.0
        for v in parts { secs = secs * 60 + v }
        return days * 86400 + secs
    }

    nonisolated(unsafe) private static var userCache: [UInt32: String] = [:]
    private static let userLock = NSLock()
    static func userName(_ uid: UInt32) -> String {
        userLock.lock(); defer { userLock.unlock() }
        if let n = userCache[uid] { return n }
        var name = "\(uid)"
        if let pw = getpwuid(uid), let c = pw.pointee.pw_name { name = String(cString: c) }
        userCache[uid] = name
        return name
    }
}

// MARK: - libproc

enum LibProc {
    static func path(_ pid: Int32) -> String {
        var buf = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let n = proc_pidpath(pid, &buf, UInt32(buf.count))
        return n > 0 ? String(cString: buf) : ""
    }

    static func name(_ pid: Int32) -> String {
        var buf = [CChar](repeating: 0, count: 256)
        let n = proc_name(pid, &buf, UInt32(buf.count))
        return n > 0 ? String(cString: buf) : "pid \(pid)"
    }

    static func ppid(_ pid: Int32) -> Int32? {
        var info = proc_bsdshortinfo()
        let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &info, size) == size else { return nil }
        return Int32(info.pbsi_ppid)
    }

    /// Only readable for processes we own.
    static func threads(_ pid: Int32) -> Int? {
        var info = proc_taskinfo()
        let size = Int32(MemoryLayout<proc_taskinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, size) == size else { return nil }
        return Int(info.pti_threadnum)
    }

    /// pid → launchd chain, nearest parent first.
    static func ancestry(_ pid: Int32, limit: Int = 12) -> [(pid: Int32, name: String)] {
        var chain: [(Int32, String)] = []
        var cur = pid
        var seen: Set<Int32> = [pid]
        while chain.count < limit, let pp = ppid(cur), pp > 0, !seen.contains(pp) {
            seen.insert(pp)
            let p = path(pp)
            chain.append((pp, p.isEmpty ? name(pp) : (p as NSString).lastPathComponent))
            cur = pp
        }
        if cur != 1, ppid(cur) == 0, chain.last?.0 != 0 { /* reached kernel */ }
        return chain
    }
}

// MARK: - Shell

enum Shell {
    /// Runs a binary with args, returns stdout. Never throws: an empty string
    /// is a valid "nothing found" for every caller.
    static func run(_ launchPath: String, _ args: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: launchPath)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
}
