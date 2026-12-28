import Darwin
import Foundation

/// Terminal discovery from the kernel process table only. It works for any
/// emulator (Terminal, iTerm2, Ghostty, VS Code, Warp, tmux…)
/// because every interactive shell owns a pseudo-terminal; nothing is read
/// from the screen and no host cooperates.
public enum TerminalScan {
    /// Facts that do not change during a process's life are looked up once.
    final class Cache: @unchecked Sendable {
        private let lock = NSLock()
        private var hosts: [String: (key: String, name: String)] = [:]
        private var agents: [String: String] = [:]
        private var projects: [String: (String?, String?, Double)] = [:]

        func host(_ key: String, _ make: () -> (key: String, name: String)) -> (key: String, name: String) {
            if let hit = lock.withLock({ hosts[key] }) { return hit }
            let value = make()
            lock.withLock { if hosts.count > 512 { hosts.removeAll() }; hosts[key] = value }
            return value
        }
        func agent(_ key: String, _ make: () -> String?) -> String? {
            if let hit = lock.withLock({ agents[key] }) { return hit.isEmpty ? nil : hit }
            let value = make()
            lock.withLock { if agents.count > 2048 { agents.removeAll() }; agents[key] = value ?? "" }
            return value
        }
        /// Branches change, so project lookups expire after 20 seconds.
        func project(_ dir: String, _ make: () -> (String?, String?)) -> (String?, String?) {
            let now = ProcessInfo.processInfo.systemUptime
            if let hit = lock.withLock({ projects[dir] }), now - hit.2 < 20 { return (hit.0, hit.1) }
            let value = make()
            lock.withLock { if projects.count > 512 { projects.removeAll() }; projects[dir] = (value.0, value.1, now) }
            return value
        }
    }
    static let cache = Cache()

    /// One process as seen by the kernel.
    public struct Process: Sendable, Equatable {
        public let pid: Int32
        public let ppid: Int32
        public let pgid: Int32
        /// Foreground process group of the controlling terminal.
        public let tpgid: Int32
        /// Controlling terminal device, or nil for none.
        public let tty: UInt32?
        public let name: String
        public let uid: uid_t
        public let started: Double
    }

    /// One live pseudo-terminal and what runs in it.
    public struct Terminal: Sendable, Equatable, Codable {
        /// Stable while this terminal lives: device name plus its session leader.
        public let id: String
        /// Device, e.g. ttys004.
        public let device: String
        /// Host application key: bundle identifier, or a process name such as tmux.
        public let app: String
        /// Human name of the host application.
        public let appName: String
        /// Coding agent in the foreground, if one is recognised.
        public let agent: String?
        /// Foreground command other than the shell, if any.
        public let command: String?
        /// Process to watch for activity: the agent, else the foreground command.
        public let pid: Int32?
        /// Folder name of the working directory's project.
        public let project: String?
        /// Git branch of that project.
        public let branch: String?
    }

    // MARK: Process table

    /// Snapshot every process. `login` runs as root between the emulator and
    /// the shell, so the table is not limited to this user; terminals are.
    public static func processes() -> [Process] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0 else { return [] }
        size += size / 8
        let stride = MemoryLayout<kinfo_proc>.stride
        var buffer = [kinfo_proc](repeating: kinfo_proc(), count: size / stride)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else { return [] }
        return buffer.prefix(size / stride).map { info in
            var info = info
            let name = withUnsafeBytes(of: &info.kp_proc.p_comm) { raw in
                String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
            }
            let dev = UInt32(bitPattern: info.kp_eproc.e_tdev)
            let start = info.kp_proc.p_un.__p_starttime
            return Process(
                pid: info.kp_proc.p_pid, ppid: info.kp_eproc.e_ppid, pgid: info.kp_eproc.e_pgid,
                tpgid: info.kp_eproc.e_tpgid, tty: dev == UInt32.max ? nil : dev, name: name,
                uid: info.kp_eproc.e_ucred.cr_uid,
                started: Double(start.tv_sec) + Double(start.tv_usec) / 1e6)
        }
    }

    /// Kernel-reported executable path.
    public static func path(_ pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(cString: buffer)
    }

    /// Argument vector, without the environment.
    public static func arguments(_ pid: Int32) -> [String] {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return [] }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &bytes, &size, nil, 0) == 0, size > 4 else { return [] }
        let argc = bytes.withUnsafeBytes { $0.load(as: Int32.self) }
        var index = 4
        while index < size && bytes[index] != 0 { index += 1 }  // executable path
        while index < size && bytes[index] == 0 { index += 1 }
        var result: [String] = []
        while result.count < argc && index < size {
            let start = index
            while index < size && bytes[index] != 0 { index += 1 }
            result.append(String(decoding: bytes[start..<index], as: UTF8.self))
            index += 1
        }
        return result
    }

    /// Current directory of a process.
    public static func directory(_ pid: Int32) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: &info.pvi_cdir.vip_path) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        return path.isEmpty ? nil : path
    }

    /// Total CPU time in seconds.
    public static func cpuSeconds(_ pid: Int32) -> Double? {
        var usage = rusage_info_v0()
        let ok = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V0, $0) == 0
            }
        }
        guard ok else { return nil }
        return Double(usage.ri_user_time + usage.ri_system_time) * timebase / 1e9
    }

    private static let timebase: Double = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return Double(info.numer) / Double(max(1, info.denom))
    }()

    // MARK: Identification

    /// Executable names of coding agents, matched against the binary and the
    /// first script argument (node, bun, python launchers).
    public static let agents: [String: String] = [
        "claude": "Claude Code", "codex": "Codex", "gemini": "Gemini", "aider": "Aider",
        "opencode": "OpenCode", "cursor-agent": "Cursor", "amp": "Amp", "goose": "Goose",
        "qwen": "Qwen", "crush": "Crush", "grok": "Grok", "droid": "Droid", "copilot": "Copilot",
        "kiro": "Kiro", "kimi": "Kimi", "deepseek": "DeepSeek", "auggie": "Auggie", "cline": "Cline",
        "antigravity": "Antigravity", "pi": "Pi",
    ]
    static let shells: Set<String> = ["zsh", "bash", "fish", "sh", "dash", "tcsh", "csh", "ksh", "nu", "xonsh", "login", "-zsh", "-bash", "-fish", "-sh"]
    static let launchers: Set<String> = ["node", "bun", "deno", "python", "python3", "npx", "bunx", "uv", "uvx", "pnpm"]

    /// The agent run by this process, if any.
    public static func agent(pid: Int32, name: String) -> String? {
        let args = arguments(pid)
        var candidates = [name, path(pid).map { ($0 as NSString).lastPathComponent } ?? ""]
        if let first = args.first { candidates.append((first as NSString).lastPathComponent) }
        let base = candidates.map { $0.lowercased() }
        if base.contains(where: launchers.contains) || base.contains(where: { $0.hasPrefix("python") }) {
            for arg in args.dropFirst().prefix(4) where !arg.hasPrefix("-") {
                candidates.append((arg as NSString).lastPathComponent)
                // e.g. node …/@openai/codex/bin/codex.js
                candidates.append(contentsOf: arg.split(separator: "/").suffix(3).map(String.init))
            }
        }
        for raw in candidates {
            var key = raw.lowercased()
            for suffix in [".js", ".mjs", ".cjs", ".py", ".exe"] where key.hasSuffix(suffix) {
                key.removeLast(suffix.count)
            }
            if let name = agents[key] { return name }
        }
        return nil
    }

    /// Outermost application bundle containing a process's executable.
    static func bundle(of pid: Int32) -> (key: String, name: String)? {
        guard let path = path(pid), let range = path.range(of: ".app/") else { return nil }
        let app = String(path[..<range.lowerBound]) + ".app"
        let info = Bundle(path: app)?.infoDictionary
        let file = ((app as NSString).lastPathComponent as NSString).deletingPathExtension
        let name = info?["CFBundleDisplayName"] as? String ?? info?["CFBundleName"] as? String ?? file
        let key = (info?["CFBundleIdentifier"] as? String) ?? file
        // A development build often calls itself by its binary name; the bundle file is friendlier.
        return (key.lowercased(), file.count > 2 && name != file && name.contains(" ") ? file : name)
    }

    /// The host of a terminal: the first app bundle above its session, else a multiplexer or remote shell.
    static func host(of root: Process, table: [Int32: Process]) -> (key: String, name: String) {
        var current = table[root.ppid]
        var hops = 0
        while let process = current, process.pid > 1, hops < 24 {
            if let found = bundle(of: process.pid) { return found }
            let name = process.name.lowercased()
            if ["tmux", "screen", "zellij", "sshd", "mosh-server"].contains(name) {
                return (name == "sshd" || name == "mosh-server" ? "ssh" : name, name == "sshd" ? "SSH" : name.capitalized)
            }
            current = table[process.ppid]
            hops += 1
        }
        if let parent = table[root.ppid], parent.pid > 1 {
            return (parent.name.lowercased(), parent.name)
        }
        return ("unknown", "Terminal")
    }

    /// How far the scan may look into a terminal's folder.
    public enum Projects: Sendable {
        /// No project or branch (the background watcher needs neither).
        case skip
        /// Git root and branch, except inside folders macOS guards with a privacy prompt.
        case unprotected
        /// Git root and branch everywhere (the user granted folder access).
        case all
    }

    /// Folders whose contents macOS guards with a privacy prompt (TCC). The path of a
    /// process's working directory comes from the kernel; reading inside these asks.
    public static func isProtected(_ path: String, home: String = NSHomeDirectory()) -> Bool {
        let guarded = ["Documents", "Desktop", "Downloads", "Library/Mobile Documents", "Library/CloudStorage",
                       "Pictures", "Movies", "Music"].map { home + "/" + $0 }
        return path.hasPrefix("/Volumes/") || guarded.contains { path == $0 || path.hasPrefix($0 + "/") }
    }

    /// Project folder and branch from the nearest git root.
    public static func project(at directory: String?, reading: Projects = .unprotected) -> (String?, String?) {
        guard let directory else { return (nil, nil) }
        if reading == .skip || (reading == .unprotected && isProtected(directory)) {
            // The folder name needs no file access.
            let name = URL(fileURLWithPath: directory).lastPathComponent
            return (directory == NSHomeDirectory() ? "~" : name, nil)
        }
        var url = URL(fileURLWithPath: directory)
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        for _ in 0..<16 {
            let git = url.appendingPathComponent(".git")
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: git.path, isDirectory: &isDir) {
                var head = git.appendingPathComponent("HEAD")
                if !isDir.boolValue, let text = try? String(contentsOf: git, encoding: .utf8),
                   let line = text.split(separator: "\n").first, line.hasPrefix("gitdir: ") {
                    let target = String(line.dropFirst(8))
                    head = URL(fileURLWithPath: target, relativeTo: url).appendingPathComponent("HEAD")
                }
                let ref = (try? String(contentsOf: head, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
                let branch = ref.map { $0.hasPrefix("ref: refs/heads/") ? String($0.dropFirst(16)) : String($0.prefix(7)) }
                return (url.lastPathComponent, branch)
            }
            if url.path == home || url.path == "/" { break }
            url.deleteLastPathComponent()
        }
        let name = URL(fileURLWithPath: directory).lastPathComponent
        return (directory == home ? "~" : name, nil)
    }

    /// Device name such as ttys004.
    public static func deviceName(_ dev: UInt32) -> String {
        guard let name = devname(dev_t(bitPattern: dev), S_IFCHR) else { return String(dev, radix: 16) }
        return String(cString: name)
    }

    /// Session leader of a terminal: the earliest process on it that leads its session.
    static func leader(_ members: [Process]) -> Process? {
        let leaders = members.filter { getsid($0.pid) == $0.pid }
        return (leaders.isEmpty ? members : leaders).min { $0.started < $1.started }
    }

    /// The identifier shared by the scanner and agent hooks for one terminal.
    public static func identifier(device: String, leader: Int32) -> String {
        "tty-" + device.lowercased().filter { $0.isLetter || $0.isNumber } + "-" + String(leader)
    }

    /// The terminal identifier of the process running this code, walking up to
    /// the first ancestor with a controlling terminal. Used by hooks so their
    /// events land on the same session as the scanner's heartbeats.
    public static func identifierForAncestor(of pid: Int32 = getpid()) -> String? {
        let table = Dictionary(processes().map { ($0.pid, $0) }) { a, _ in a }
        var current = table[pid]
        var hops = 0
        while let process = current, hops < 16 {
            if let tty = process.tty {
                let members = table.values.filter { $0.tty == tty }
                guard let root = leader(members) else { return nil }
                return identifier(device: deviceName(tty), leader: root.pid)
            }
            current = table[process.ppid]
            hops += 1
        }
        return nil
    }

    /// Every live terminal of this user.
    public static func terminals(from all: [Process] = processes(), projects: Projects = .unprotected) -> [Terminal] {
        let table = Dictionary(all.map { ($0.pid, $0) }) { a, _ in a }
        let me = getuid()
        // Only terminals where this user runs something.
        let mine = Set(all.filter { $0.uid == me }.compactMap(\.tty))
        let byTTY = Dictionary(grouping: all.filter { $0.tty.map(mine.contains) ?? false }, by: { $0.tty! })
        var result: [Terminal] = []
        for (tty, members) in byTTY {
            guard let root = leader(members) else { continue }
            let device = deviceName(tty)
            guard device.hasPrefix("ttys") || device.hasPrefix("pts") else { continue }
            let host = cache.host("\(root.pid)@\(root.started)") { TerminalScan.host(of: root, table: table) }
            let foreground = members.filter { $0.pgid == root.tpgid && $0.tpgid > 0 }
                .sorted { $0.started < $1.started }
            var agentName: String?
            var agentPID: Int32?
            for process in foreground {
                if let found = cache.agent("\(process.pid)@\(process.started)", { TerminalScan.agent(pid: process.pid, name: process.name) }) {
                    agentName = found
                    agentPID = process.pid
                    break
                }
            }
            let command = foreground.first { !shells.contains($0.name.lowercased()) }
            let cwd = directory(agentPID ?? command?.pid ?? root.pid)
                ?? directory(members.max { $0.started < $1.started }?.pid ?? root.pid)
            let (project, branch): (String?, String?) = switch projects {
            case .skip: (nil, nil)
            case .unprotected: cwd.map { dir in cache.project("u:" + dir) { TerminalScan.project(at: dir) } } ?? (nil, nil)
            case .all: cwd.map { dir in cache.project("a:" + dir) { TerminalScan.project(at: dir, reading: .all) } } ?? (nil, nil)
            }
            result.append(Terminal(
                id: identifier(device: device, leader: root.pid), device: device,
                app: host.key, appName: host.name, agent: agentName, command: command?.name,
                pid: agentPID ?? command?.pid, project: project, branch: branch))
        }
        return result.sorted { ($0.appName, $0.device) < ($1.appName, $1.device) }
    }

    /// CPU seconds of a process and everything it started, plus its foreground group.
    public static func groupCPU(_ pid: Int32, in all: [Process]) -> Double {
        groupCPU(pid, in: all, children: Dictionary(grouping: all, by: \.ppid))
    }

    /// Same, with a child index built once per scan.
    public static func groupCPU(_ pid: Int32, in all: [Process], children: [Int32: [Process]]) -> Double {
        guard let target = all.first(where: { $0.pid == pid }) else { return 0 }
        var ids: Set<Int32> = [pid]
        for p in all where p.pgid == target.pgid && p.tty == target.tty { ids.insert(p.pid) }
        var queue = Array(ids)
        while let next = queue.popLast() {
            for child in children[next] ?? [] where ids.insert(child.pid).inserted { queue.append(child.pid) }
        }
        return ids.reduce(0) { $0 + (cpuSeconds($1) ?? 0) }
    }
}
