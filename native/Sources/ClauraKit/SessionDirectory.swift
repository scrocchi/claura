import ClauraTransport
import ClauraScan
import Darwin
import Foundation

/// A transient, local inventory. The engine writes IDs and phases, never prompts or terminal contents.
public enum SessionDirectory {
    /// The identity shared between panel heartbeats and agent hooks.
    public struct Row: Codable, Equatable, Sendable {
        /// Opaque ID used to scope edits.
        public let id: String
        /// Current semantic activity or open for an inactive panel.
        public var phase: String
        /// Display title supplied by the local host.
        public var title: String?
        /// Parent workspace supplied by the host.
        public var workspace: String?
        /// Whether a custom mix is stored.
        public var custom = false
        /// Whether this session is muted by the user.
        public var muted = false
        /// Whether this session is the only audible one.
        public var solo = false
        /// Host application key and name, for grouping and app-wide rules.
        public var app: String?
        public var appName: String?
        /// Coding agent in the foreground, project and branch.
        public var agent: String?
        public var project: String?
        public var branch: String?
        /// Running command when there is no agent.
        public var command: String?
        /// Audible partials in hertz and the source level from 0 to 1, for the visualizer.
        public var tone: [Double]?
        public var level: Double?
        /// Recorded loops layered on this session.
        public var ambience: [String]?
        /// How Claura follows this application's terminals.
        public var follow: String?
    }

    private struct Report: Codable {
        let pid: Int32
        let rows: [Row]
    }

    static var file: URL {
        URL(fileURLWithPath: ClauraTransport.directory).appendingPathComponent("sessions.json")
    }

    static func publish(_ rows: [Row]) throws {
        try JSONEncoder().encode(Report(pid: getpid(), rows: rows)).write(to: file, options: .atomic)
    }

    /// Every open terminal of any application, merged with the engine's live leases.
    public static func list(store: AtmosphereStore) -> [Row] {
        let rules = store.rules()
        var inventory: [String: Row] = [:]
        // CLAURA_SCAN=0 limits the list to engine leases, for isolated tests.
        let scan = ProcessInfo.processInfo.environment["CLAURA_SCAN"] != "0"
        let projects: TerminalScan.Projects = rules.protectedFolders == true ? .all : .unprotected
        for terminal in scan ? TerminalScan.terminals(projects: projects) : [] {
            var row = Row(id: terminal.id, phase: "open",
                          title: terminal.project.map { String($0.prefix(96)) },
                          workspace: String(terminal.appName.prefix(72)))
            row.app = terminal.app
            row.appName = terminal.appName
            row.agent = terminal.agent
            row.project = terminal.project
            row.branch = terminal.branch.map { String($0.prefix(96)) }
            row.command = terminal.command
            row.follow = rules.mode(for: terminal.app)
            inventory[row.id] = row
        }
        let solo = store.solo()
        if let bytes = try? Data(contentsOf: file),
           let report = try? JSONDecoder().decode(Report.self, from: bytes),
           report.pid > 1, kill(report.pid, 0) == 0 {
            for live in report.rows {
                if var row = inventory[live.id] {
                    row.phase = live.phase
                    row.tone = live.tone
                    row.level = live.level
                    row.ambience = live.ambience
                    inventory[live.id] = row
                } else {
                    inventory[live.id] = live
                }
            }
        }
        return inventory.values.map { row in
            var entry = row
            entry.solo = solo == row.id
            if let profile = try? store.profile(row.id) {
                entry.custom = profile.mix != nil
                entry.muted = profile.muted
            }
            return entry
        }.sorted {
            ($0.workspace ?? "~", $0.agent == nil ? 1 : 0, $0.title ?? "", $0.id)
                < ($1.workspace ?? "~", $1.agent == nil ? 1 : 0, $1.title ?? "", $1.id)
        }
    }
}
