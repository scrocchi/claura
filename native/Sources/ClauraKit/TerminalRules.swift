import Foundation

/// How Claura follows the terminals of each host application, set from the Studio.
public struct TerminalRules: Codable, Equatable, Sendable {
    /// `agents`: sound while a coding agent runs in the foreground.
    /// `commands`: sound while any foreground command runs.
    /// `off`: ignore this application's terminals.
    public static let modes = ["agents", "commands", "off"]
    /// Mode for applications without their own rule.
    public var fallback = "agents"
    /// Mode by application key (bundle identifier or multiplexer name).
    public var apps: [String: String] = [:]
    /// Read git branches inside Documents, Desktop and other privacy-guarded folders.
    /// Off by default: macOS asks for permission, and asks again after every update
    /// of an ad-hoc signed build.
    public var protectedFolders: Bool? = nil

    public init() {}

    public func mode(for app: String) -> String { apps[app.lowercased()] ?? fallback }

    func validated() throws -> Self {
        guard Self.modes.contains(fallback), apps.count <= 256,
              apps.allSatisfy({ Self.modes.contains($0.value) && !$0.key.isEmpty && $0.key.utf8.count <= 128 })
        else { throw Atmosphere.Failure.invalid }
        return self
    }
}

extension AtmosphereStore {
    var rulesURL: URL { root.appendingPathComponent("terminals.json") }

    /// Current rules; a missing or unreadable file means the defaults.
    public func rules() -> TerminalRules {
        guard let data = try? Data(contentsOf: rulesURL),
              let value = try? JSONDecoder().decode(TerminalRules.self, from: data).validated() else { return TerminalRules() }
        return value
    }

    /// Replace the rules atomically.
    public func saveRules(_ rules: TerminalRules) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(rules.validated()).write(to: rulesURL, options: .atomic)
    }

    public var rulesModified: Date? {
        try? rulesURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }
}
