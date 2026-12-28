import Foundation
import ClauraTransport

/// Thin host interface. The client has no synthesizer, model schema or device ownership.
public struct ClauraClient: Sendable {
    /// Settings needed by a host that also plays terminal-local tracks.
    public struct Settings: Decodable, Equatable, Sendable {
        /// Global playback switch.
        public var enabled:Bool = true
        /// Global mute.
        public var muted:Bool = false
        /// Selected playback backend.
        public var engine:String = "generative"
        /// Shared file name.
        public var sound:String = "birds"
        /// Master volume in percent.
        public var volume:Double = 15

        init() {}
        /// Accept legacy, partial MP3 settings without interpreting the synthesis schema.
        public init(from decoder:Decoder) throws {
            let values=try decoder.container(keyedBy:Keys.self)
            enabled=try values.decodeIfPresent(Bool.self,forKey:.enabled) ?? true
            muted=try values.decodeIfPresent(Bool.self,forKey:.muted) ?? false
            engine=try values.decodeIfPresent(String.self,forKey:.engine) ?? "mp3"
            sound=try values.decodeIfPresent(String.self,forKey:.sound) ?? "birds"
            volume=min(100,max(0,try values.decodeIfPresent(Double.self,forKey:.volume) ?? 15))
        }
        private enum Keys:String,CodingKey { case enabled,muted,engine,sound,volume }
    }

    /// Heartbeats from a host with persistent terminal panels.
    public enum State:String,Sendable { case active,waiting,paused,silence,input,permission,end }
    /// Executable supplied by the desktop installation.
    public let engine:URL
    /// User data root shared with the owner.
    public let root:URL
    /// Local files used by the editor.
    public let studio:URL

    /// Resolve a sibling engine in the desktop app or a per-user installation.
    public init(home:URL,environment:[String:String],bundle:Bundle = .main) {
        root=ClauraPaths.data(home:home,environment:environment)
        let fm=FileManager.default
        let portable=home.appendingPathComponent("Applications/Claura.app/Contents/MacOS/claura-engine")
        let candidates = [bundle.bundleURL.appendingPathComponent("Contents/MacOS/claura-engine"),
                          portable,URL(fileURLWithPath:"/Applications/Claura.app/Contents/MacOS/claura-engine"),
                          home.appendingPathComponent(".local/bin/claura-engine")]
        let executable=(candidates.first { fm.isExecutableFile(atPath:$0.path) } ?? portable).resolvingSymlinksInPath()
        engine=executable
        let packaged=executable.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/Studio")
        let custom=home.appendingPathComponent("Library/Application Support/Claura/Studio")
        studio=fm.fileExists(atPath:custom.appendingPathComponent("index.html").path) ? custom : packaged
    }

    /// Read the small subset needed to route local tracks.
    public func settings() throws -> Settings {
        let url=root.appendingPathComponent("config.json")
        guard FileManager.default.fileExists(atPath:url.path) else { return Settings() }
        return try JSONDecoder().decode(Settings.self,from:Data(contentsOf:url))
    }

    /// Publish one panel transition. The owner stops automatically when the last lease expires.
    public func send(_ state:State,id:UUID) throws {
        let packet=try JSONEncoder().encode(["kind":state.rawValue,"id":id.uuidString.lowercased()])
        try ClauraTransport.publish(packet,engine:engine,start:state != .end)
    }

    /// While the editor is closed the engine keeps following sessions but stays silent.
    /// Independent from the user's own mute, so reopening never undoes it.
    public func setPaused(_ paused:Bool) {
        let flag=root.appendingPathComponent("paused")
        let fm=FileManager.default
        if paused {
            try? fm.createDirectory(at:root,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            try? Data().write(to:flag,options:.atomic)
        } else if fm.fileExists(atPath:flag.path) {
            try? fm.removeItem(at:flag)
        }
        _ = ClauraTransport.send(Data(#"{"kind":"reload","id":"desktop"}"#.utf8))
    }

    func request(_ data:Data) throws -> Data {
        guard data.count<=65536 else { throw CocoaError(.fileWriteOutOfSpace) }
        let input=Pipe(),output=Pipe(),child=Process()
        child.executableURL=engine
        child.arguments=["studio"]
        child.standardInput=input
        child.standardOutput=output
        child.standardError=FileHandle.nullDevice
        try child.run()
        try input.fileHandleForWriting.write(contentsOf:data)
        try input.fileHandleForWriting.close()
        let result=output.fileHandleForReading.readDataToEndOfFile()
        child.waitUntilExit()
        guard child.terminationStatus==0 else { throw CocoaError(.fileReadCorruptFile) }
        return result
    }
}
