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

    // Per-pid state carried between scans (scans run on one serial queue).
    private struct CPUSample { let total: UInt64; let at: UInt64 }
    private struct PSInfo { let cpu: Double; let rssKB: UInt64; let elapsed: TimeInterval; let at: Date; let command: String }
    nonisolated(unsafe) private static var cpuSamples: [Int32: CPUSample] = [:]
    nonisolated(unsafe) private static var psCache: [Int32: PSInfo] = [:]
    nonisolated(unsafe) private static var argsCache: [Int32: String] = [:]
    nonisolated(unsafe) private static var scanCount = 0
    private static let stateLock = NSLock()

    static let bootTime: Date = {
        var tv = timeval()
        var size = MemoryLayout<timeval>.size
        var mib: [Int32] = [CTL_KERN, KERN_BOOTTIME]
        guard sysctl(&mib, 2, &tv, &size, nil, 0) == 0 else { return .distantPast }
        return Date(timeIntervalSince1970: TimeInterval(tv.tv_sec))
    }()

    /// Own processes are read straight from the kernel (libproc), no spawns.
    /// Other users' processes need `ps`; that's the expensive part of a scan,
    /// so it runs for them only every third scan or when a pid is new.
    static func processes(for pids: [Int32]) -> [Int32: ProcessRecord] {
        guard !pids.isEmpty else { return [:] }
        stateLock.lock(); defer { stateLock.unlock() }
        scanCount += 1
        let now = Date()
        let nowAbs = mach_absolute_time()
        var map: [Int32: ProcessRecord] = [:]
        var foreign: [Int32] = []

        for pid in pids {
            guard let short = LibProc.shortInfo(pid) else { continue }   // exited
            let path = LibProc.path(pid)
            var rec = ProcessRecord(
                pid: pid, ppid: short.ppid, uid: short.uid, user: userName(short.uid),
                name: path.isEmpty ? LibProc.name(pid) : friendlyName(path), path: path,
                cpu: 0, rssKB: 0, elapsed: 0, threads: nil)
            if let task = LibProc.taskInfo(pid) {
                let total = LibProc.machToNanos(task.pti_total_user + task.pti_total_system)
                if let prev = cpuSamples[pid], nowAbs > prev.at, total >= prev.total {
                    let wall = Double(LibProc.machToNanos(nowAbs - prev.at))
                    rec.cpu = Double(total - prev.total) / wall * 100
                }
                cpuSamples[pid] = CPUSample(total: total, at: nowAbs)
                rec.rssKB = task.pti_resident_size / 1024
                rec.threads = Int(task.pti_threadnum)
                if let start = LibProc.startTime(pid) { rec.elapsed = now.timeIntervalSince(start) }
                if argsCache[pid] == nil { argsCache[pid] = LibProc.arguments(pid) ?? path }
                rec.command = argsCache[pid] ?? path
                rec.cwd = LibProc.cwd(pid)
            } else {
                foreign.append(pid)
            }
            map[pid] = rec
        }

        let query = scanCount % 3 == 1 ? foreign : foreign.filter { psCache[$0] == nil }
        if !query.isEmpty {
            let out = Shell.run("/bin/ps", ["-ww", "-o", "pid=,%cpu=,rss=,etime=,command=",
                                            "-p", query.map(String.init).joined(separator: ",")])
            for line in out.split(separator: "\n") {
                let p = line.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: true)
                guard p.count >= 4, let pid = Int32(p[0]) else { continue }
                psCache[pid] = PSInfo(cpu: Double(p[1]) ?? 0, rssKB: UInt64(p[2]) ?? 0,
                                      elapsed: parseEtime(String(p[3])), at: now,
                                      command: p.count > 4 ? String(p[4]) : "")
            }
        }
        for pid in foreign {
            guard let c = psCache[pid] else { continue }
            map[pid]?.cpu = c.cpu
            map[pid]?.rssKB = c.rssKB
            map[pid]?.elapsed = c.elapsed + now.timeIntervalSince(c.at)
            map[pid]?.command = c.command
        }

        // Early-boot processes carry a bogus start time (before the clock was
        // set), which reads as "57 years". Nothing has run longer than the system.
        let sinceBoot = now.timeIntervalSince(bootTime)
        for pid in map.keys where map[pid]!.elapsed > sinceBoot { map[pid]!.elapsed = sinceBoot }

        let live = Set(pids)
        cpuSamples = cpuSamples.filter { live.contains($0.key) }
        psCache = psCache.filter { live.contains($0.key) }
        argsCache = argsCache.filter { live.contains($0.key) }
        return map
    }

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

    /// ppid + uid: readable for every process.
    static func shortInfo(_ pid: Int32) -> (ppid: Int32, uid: UInt32)? {
        var info = proc_bsdshortinfo()
        let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &info, size) == size else { return nil }
        return (Int32(info.pbsi_ppid), info.pbsi_uid)
    }

    /// CPU times, memory, threads. Only readable for processes we own.
    static func taskInfo(_ pid: Int32) -> proc_taskinfo? {
        var info = proc_taskinfo()
        let size = Int32(MemoryLayout<proc_taskinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, size) == size else { return nil }
        return info
    }

    static func startTime(_ pid: Int32) -> Date? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(info.pbi_start_tvsec) + TimeInterval(info.pbi_start_tvusec) / 1e6)
    }

    /// Current working directory (own processes).
    static func cwd(_ pid: Int32) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: info.pvi_cdir.vip_path) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        return path.isEmpty ? nil : path
    }

    /// argv joined by spaces, via KERN_PROCARGS2 (own processes).
    static func arguments(_ pid: Int32) -> String? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return nil }
        var buf = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buf, &size, nil, 0) == 0 else { return nil }
        let argc = buf.withUnsafeBytes { $0.load(as: Int32.self) }
        var i = 4
        while i < size, buf[i] != 0 { i += 1 }      // exec path
        while i < size, buf[i] == 0 { i += 1 }      // padding
        var args: [String] = []
        while i < size, args.count < argc {
            let start = i
            while i < size, buf[i] != 0 { i += 1 }
            args.append(String(decoding: buf[start..<i], as: UTF8.self))
            i += 1
        }
        return args.isEmpty ? nil : args.joined(separator: " ")
    }

    nonisolated(unsafe) private static var timebase: mach_timebase_info_data_t = {
        var t = mach_timebase_info_data_t()
        mach_timebase_info(&t)
        return t
    }()

    /// proc_taskinfo times are mach ticks on Apple silicon, nanoseconds on Intel.
    static func machToNanos(_ t: UInt64) -> UInt64 {
        timebase.numer == timebase.denom ? t : t * UInt64(timebase.numer) / UInt64(timebase.denom)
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
