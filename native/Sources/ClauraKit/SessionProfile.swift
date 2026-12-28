import Foundation

/// Preferences are keyed by the opaque session ID, independently from named scenes.
public struct SessionProfile: Codable, Sendable, Equatable {
    /// If absent, the session inherits the shared mix even when locally muted.
    public var mix: Atmosphere?
    /// Independent mute. It never overrides master mute or a host veto.
    public var muted: Bool = false

    /// Start with the shared sound.
    public init() {}

    /// Return an editable snapshot. Session volume is a percentage of the master.
    public func editor(_ base: Atmosphere) -> Atmosphere {
        var p = mix ?? base
        if mix == nil { p.volume = 100 }
        p.engine = base.engine
        p.enabled = base.enabled
        p.muted = base.muted
        return p
    }

    func effective(_ base: Atmosphere) -> Atmosphere {
        var p = editor(base)
        p.volume *= base.volume / 100
        p.muted = base.muted || muted
        return p
    }
}

extension AtmosphereStore {
    var profiles: URL { root.appendingPathComponent("sessions", isDirectory: true) }

    private func profileURL(_ id: String) throws -> URL {
        let key = id.lowercased()
        guard !key.isEmpty, key.utf8.count <= 128,
              key.utf8.allSatisfy({ (48...57).contains($0) || (97...122).contains($0) || [45,46,95,58].contains($0) })
        else { throw Atmosphere.Failure.invalidName }
        return profiles.appendingPathComponent("s-" + key + ".json")
    }

    /// Load a session without creating a file until its first edit.
    public func profile(_ id: String) throws -> SessionProfile {
        let url = try profileURL(id)
        guard FileManager.default.fileExists(atPath: url.path) else { return SessionProfile() }
        let profile = try JSONDecoder().decode(SessionProfile.self, from: Data(contentsOf: url))
        _ = try profile.mix?.validated()
        return profile
    }

    /// Atomic, per-session replacement. Resetting discards only this override.
    public func saveProfile(_ profile: SessionProfile, id: String) throws {
        let url = try profileURL(id)
        let fm = FileManager.default
        if profile == SessionProfile() {
            if fm.fileExists(atPath: url.path) { try fm.removeItem(at: url) }
            return
        }
        _ = try profile.mix?.validated()
        try fm.createDirectory(at: profiles, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(profile).write(to: url, options: .atomic)
    }
}

extension AtmosphereStore {
    /// Profile key holding the defaults of every terminal of one host application.
    public static func groupProfileID(_ group: String) -> String? {
        let key = "app:" + group.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber || "-._".contains($0)) }
        return key.count > 4 && key.utf8.count <= 128 ? key : nil
    }

    private var soloURL: URL { root.appendingPathComponent("solo.json") }

    /// The only session currently audible, if the user soloed one.
    public func solo() -> String? {
        guard let data = try? Data(contentsOf: soloURL),
              let value = try? JSONDecoder().decode([String: String].self, from: data) else { return nil }
        return value["id"]
    }

    /// Solo one session, or clear the solo with nil.
    public func setSolo(_ id: String?) throws {
        if let id {
            _ = try profile(id)  // validates the identifier
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try JSONEncoder().encode(["id": id.lowercased()]).write(to: soloURL, options: .atomic)
        } else if FileManager.default.fileExists(atPath: soloURL.path) {
            try FileManager.default.removeItem(at: soloURL)
        }
    }

    var soloModified: Date? {
        try? soloURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }
}
