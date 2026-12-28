import ClauraKit
import ClauraScan
import ClauraTransport
import Darwin
import Foundation

/// Follows every open terminal of any application and reports its agent's
/// activity to the engine. Heartbeats use the same terminal identifier as the
/// agent hooks, so a terminal with hooks gets their detail on one session.
struct TerminalWatch {
    let store: AtmosphereStore
    /// Average share of one core over `window` above which an agent counts as working.
    /// A Claude Code turn mostly waits on the model: its TUI then uses 1.5–2.5 %,
    /// while an idle agent stays under 1 %.
    var threshold = 0.01
    /// Seconds averaged, so a single quiet sample does not end a turn.
    var window = 8.0
    /// Working persists this long after the average last crossed the threshold.
    var hold = 10.0

    private struct Track {
        var pid: Int32
        var samples: [(time: Double, cpu: Double)] = []
        var lastBusy = -Double.infinity
        var group: String

        /// Share of one core over roughly the last `window` seconds.
        mutating func rate(adding cpu: Double, at now: Double, window: Double) -> Double? {
            samples.append((now, cpu))
            samples.removeAll { now - $0.time > window + 0.5 }
            guard let first = samples.first, now - first.time >= 1.5 else { return nil }
            return max(0, cpu - first.cpu) / (now - first.time)
        }
    }

    /// Print each followed terminal's averaged CPU, to calibrate the threshold.
    func calibrate(seconds: Double = 16) async {
        var tracks: [String: Track] = [:]
        let end = ProcessInfo.processInfo.systemUptime + seconds
        while ProcessInfo.processInfo.systemUptime < end {
            let now = ProcessInfo.processInfo.systemUptime
            let table = TerminalScan.processes()
            let children = Dictionary(grouping: table, by: \.ppid)
            var line: [String] = []
            for terminal in TerminalScan.terminals(from: table, projects: .skip) {
                guard terminal.agent != nil, let pid = terminal.pid else { continue }
                var track = tracks[terminal.id] ?? Track(pid: pid, group: terminal.app)
                let rate = track.rate(adding: TerminalScan.groupCPU(pid, in: table, children: children), at: now, window: window)
                tracks[terminal.id] = track
                line.append("\(terminal.device)=\(rate.map { String(format: "%.2f", $0 * 100) } ?? "-")")
            }
            print(line.joined(separator: " "))
            try? await Task.sleep(for: .seconds(2))
        }
    }

    func run(interval: Double = 2) async -> Never {
        var tracks: [String: Track] = [:]
        signal(SIGPIPE, SIG_IGN)
        while true {
            let now = ProcessInfo.processInfo.systemUptime
            let rules = store.rules()
            let table = TerminalScan.processes()
            let children = Dictionary(grouping: table, by: \.ppid)
            var seen: Set<String> = []
            for terminal in TerminalScan.terminals(from: table, projects: .skip) {
                let mode = rules.mode(for: terminal.app)
                let pid: Int32? = switch mode {
                case "agents": terminal.agent == nil ? nil : terminal.pid
                case "commands": terminal.pid
                default: nil
                }
                guard let pid else { continue }
                seen.insert(terminal.id)
                let cpu = TerminalScan.groupCPU(pid, in: table, children: children)
                var track = tracks[terminal.id].flatMap { $0.pid == pid ? $0 : nil }
                    ?? Track(pid: pid, group: terminal.app)
                if let rate = track.rate(adding: cpu, at: now, window: window), rate >= threshold {
                    track.lastBusy = now
                }
                let kind: SonicEvent.Kind = now - track.lastBusy < hold ? .active : .waiting
                // Heartbeats keep the lease alive; only a busy agent wakes the engine.
                send(SonicEvent(kind, id: terminal.id, group: terminal.app), start: kind == .active)
                tracks[terminal.id] = track
            }
            for (id, track) in tracks where !seen.contains(id) {
                send(SonicEvent(.end, id: id, group: track.group), start: false)
                tracks[id] = nil
            }
            // On battery, look half as often.
            try? await Task.sleep(for: .seconds(Power.saving ? interval * 2 : interval))
        }
    }

    private func send(_ event: SonicEvent, start: Bool) {
        guard let data = try? JSONEncoder().encode(event) else { return }
        if !start {
            _ = ClauraTransport.send(data)
            return
        }
        try? AgentEvents.dispatch(event, start: true)
    }
}

/// Installs the watcher as a per-user launch agent so it follows terminals
/// without the Studio window open.
enum WatchAgent {
    static let label = "org.claura.watch"

    static var plist: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static func connect(engine: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: plist.deletingLastPathComponent(), withIntermediateDirectories: true)
        let body: [String: Any] = [
            "Label": label,
            "ProgramArguments": [engine.path, "watch"],
            "RunAtLoad": true,
            "KeepAlive": true,
            // Not Background: the engine this agent starts inherits launchd's role, and a
            // background role keeps the render thread off real-time priority (crackling).
            // The scan is cheap; low-priority I/O is enough.
            "ProcessType": "Standard",
            "LowPriorityIO": true,
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: body, format: .xml, options: 0)
        _ = launchctl(["bootout", "gui/\(getuid())/\(label)"])
        try data.write(to: plist, options: .atomic)
        guard launchctl(["bootstrap", "gui/\(getuid())", plist.path]) == 0 else { throw Atmosphere.Failure.unavailable }
    }

    static func disconnect() throws {
        _ = launchctl(["bootout", "gui/\(getuid())/\(label)"])
        if FileManager.default.fileExists(atPath: plist.path) { try FileManager.default.removeItem(at: plist) }
    }

    private static func launchctl(_ args: [String]) -> Int32 {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        child.arguments = args
        child.standardOutput = FileHandle.nullDevice
        child.standardError = FileHandle.nullDevice
        do { try child.run() } catch { return -1 }
        child.waitUntilExit()
        return child.terminationStatus
    }
}
