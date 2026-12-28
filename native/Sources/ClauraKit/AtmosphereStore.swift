import ClauraTransport
import Foundation

/// Atomic file store. The editor and CLI use the same directory as the local fork.
public struct AtmosphereStore: Sendable {
    /// Directory holding config.json, sounds and saved scenes.
    public let root: URL
    /// Use an isolated root in tests.
    public init(root: URL) { self.root = root }

    /// Resolve Claura's plugin data convention, including the pre-marketplace directory.
    public static func local(home: URL, environment: [String: String]) -> Self {
        Self(root: ClauraPaths.data(home: home,environment: environment))
    }

    private func file(_ name: String?) throws -> URL {
        guard let name else { return root.appendingPathComponent("config.json") }
        guard name.range(of: #"^[A-Za-z0-9_-]{1,64}$"#, options: .regularExpression) != nil else {
            throw Atmosphere.Failure.invalidName
        }
        return root.appendingPathComponent("saved").appendingPathComponent(name + ".json")
    }

    /// Load a saved atmosphere or initialize the first session with a new seed.
    public func load(_ name: String? = nil) throws -> Atmosphere {
        let url = try file(name)
        if name == nil && !FileManager.default.fileExists(atPath: url.path) {
            var p = try Atmosphere.element("earth")
            p.seedPinned = false
            p.seed = UInt64.random(in: 1...4_294_967_295)
            try save(p)
            return p
        }
        return try Atmosphere.decode(Data(contentsOf: url))
    }

    /// Save a validated atmosphere in a private directory by atomic replacement.
    public func save(_ value: Atmosphere, as name: String? = nil) throws {
        let url = try file(name)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(value.validated()).write(to: url, options: .atomic)
    }
}
