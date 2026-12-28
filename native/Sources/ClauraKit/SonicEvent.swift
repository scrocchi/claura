import Foundation

/// Minimal IPC vocabulary. Session IDs are opaque. No prompts, paths or tool payloads.
public struct SonicEvent: Codable, Sendable {
    /// Hosts can report these transitions without depending on Claude Code.
    public enum Kind: String, Codable, Sendable {
        case start, prompt, planning, thinking, reading, writing, tool, subagentStart, subagentStop
        case error, complete, input, permission, idle, end, active, waiting, paused, silence, audition, preview, stopPreview, stop, reload
    }
    /// Session identity or owning surface UUID.
    public var id: String
    /// Semantic event, independent of metrics such as CPU and token counts.
    public var kind: Kind
    /// Optional process lifetime and synthesis settings.
    public var pid: Int32?
    /// Explicit parameters for preview or custom controllers.
    public var options: Atmosphere?
    /// Host application that owns the terminal, so app-wide profiles apply.
    public var group: String?
    /// Construct a state transition.
    public init(_ kind: Kind, id: String, pid: Int32? = nil, options: Atmosphere? = nil, group: String? = nil) {
        self.kind = kind
        self.id = id.lowercased()
        self.pid = pid
        self.options = options
        self.group = group?.lowercased()
    }
}
