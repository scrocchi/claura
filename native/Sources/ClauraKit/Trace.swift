import Foundation

/// Opt-in diagnostics: with CLAURA_TRACE=<file>, the engine appends one line per
/// tick and the output level. Off by default; nothing is written otherwise.
enum Trace {
    static let path = ProcessInfo.processInfo.environment["CLAURA_TRACE"]
    static var enabled: Bool { path != nil }
    nonisolated(unsafe) private static var handle: FileHandle? = {
        guard let path else { return nil }
        FileManager.default.createFile(atPath: path, contents: nil)
        return FileHandle(forWritingAtPath: path)
    }()
    private static let lock = NSLock()

    static func write(_ line: @autoclosure () -> String) {
        guard enabled else { return }
        let text = String(format: "%.3f ", ProcessInfo.processInfo.systemUptime) + line() + "\n"
        lock.lock(); defer { lock.unlock() }
        handle?.seekToEndOfFile()
        handle?.write(Data(text.utf8))
    }
}
