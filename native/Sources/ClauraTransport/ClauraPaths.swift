import Foundation

/// Locations shared by the standalone editor, CLI and optional hosts.
public struct ClauraPaths {
    /// Preserve existing data in place. New users need no Claude configuration.
    public static func data(home: URL, environment: [String:String]) -> URL {
        if let root=environment["CLAURA_DATA"], !root.isEmpty { return URL(fileURLWithPath: root) }
        let native=home.appendingPathComponent("Library/Application Support/Claura")
        let old=(environment["CLAUDE_CONFIG_DIR"].map { URL(fileURLWithPath:$0) }
            ?? home.appendingPathComponent(".claude")).appendingPathComponent("plugins/data")
        for dir in [native,old.appendingPathComponent("claura-claura-marketplace"),old.appendingPathComponent("claura")] {
            if FileManager.default.fileExists(atPath:dir.appendingPathComponent("config.json").path) { return dir }
        }
        return native
    }

    /// Resource directory of a packaged executable, including symlink invocations.
    public static var resources: URL? {
        let macOS = Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent()
        guard macOS?.lastPathComponent == "MacOS" else { return nil }
        return macOS?.deletingLastPathComponent().appendingPathComponent("Resources")
    }
}
