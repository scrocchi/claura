import Foundation
import ClauraWire
import Darwin

/// Private per-login IPC. Clients have no audio or DSP dependencies.
public struct ClauraTransport {
    /// A separate private directory allows isolated integration testing.
    public static var directory: String {
        ProcessInfo.processInfo.environment["CLAURA_SOCKET_DIR"] ?? "/private/tmp/claura-\(geteuid())"
    }

    /// Try a single, non-blocking delivery.
    public static func send(_ data: Data) -> Bool {
        guard !data.isEmpty, data.count < 8192 else { return false }
        return data.withUnsafeBytes { buffer in
            cl_send(directory,buffer.baseAddress?.assumingMemoryBound(to:CChar.self),Int32(buffer.count))
                == Int32(buffer.count)
        }
    }

    /// Start a short-lived owner only if no existing process accepted this packet.
    public static func publish(_ data: Data, engine: URL, start: Bool) throws {
        guard !send(data),start else { return }
        guard data.count < 8192 else { throw CocoaError(.fileWriteOutOfSpace) }
        let child=Process()
        child.executableURL=engine
        child.arguments=["receive"]
        let input=Pipe()
        child.standardInput=input
        child.standardOutput=FileHandle.nullDevice
        child.standardError=FileHandle.nullDevice
        child.currentDirectoryURL=FileManager.default.homeDirectoryForCurrentUser
        try child.run()
        try input.fileHandleForWriting.write(contentsOf:data)
        try input.fileHandleForWriting.close()
        // Wait for the initial bind to preserve order for short commands.
        let ping=Data(#"{"kind":"reload","id":"bootstrap"}"#.utf8)
        for _ in 0..<60 {
            if send(ping) { return }
            usleep(10000)
        }
        throw CocoaError(.fileWriteUnknown)
    }
}
