import ClauraWire
import ClauraTransport
import Darwin
import Foundation

/// One local renderer per login. Other hosts forward semantic events via AF_UNIX.
public actor AudioHub {
    private let store: AtmosphereStore
    private var fd: Int32 = -1
    private var mixer = SessionRouter()
    private var graph: AudioGraph?
    private let track=TrackPlayer()
    private let ambience=AmbiencePlayer()
    private var config: Atmosphere?
    private var lastRead = -Double.infinity
    private var lastRows: [SessionDirectory.Row]?
    private var lastSession = -Double.infinity
    private var uptime: Double { ProcessInfo.processInfo.systemUptime }
    private var failureTime = -Double.infinity
    private var packet = [UInt8](repeating: 0, count: 8192)
    private var lastModification: Date?
    private var needsSeed = false
    private var pump: Task<Void, Never>?
    private var paused = false
    private var saving = false
    /// When nothing became audible; the device is released after a full fade.
    private var quietSince: Double?

    /// Construct a lazy host. No audio device is opened until there is signal.
    public init(store: AtmosphereStore) { self.store = store }

    deinit {
        pump?.cancel()
        if fd >= 0 { cl_close(fd) }
    }

    /// Send an event to an existing owner.
    public static func forward(_ event: SonicEvent) -> Bool {
        guard let data = try? JSONEncoder().encode(event) else { return false }
        return ClauraTransport.send(data)
    }

    /// Route a session or editor event to the owner, taking over if necessary.
    public func send(_ event: SonicEvent) {
        if fd < 0 {
            if Self.forward(event) { return }
            if [.end, .stop, .stopPreview].contains(event.kind) { return }
            fd = cl_open(ClauraTransport.directory)
            guard fd >= 0 else {
                // Another client may have won the lock just before binding.
                for _ in 0..<40 {
                    if Self.forward(event) { return }
                    usleep(10000)
                }
                return
            }
            // This process now plays audio. A parent started with `taskpolicy -b` or
            // similar leaves it throttled, and a throttled render thread misses its
            // deadlines: the output drops to silence in bursts, heard as crackling.
            // (A launchd Background role cannot be shed this way; see WatchAgent.)
            Self.leaveBackground()
            mixer = SessionRouter()
            lastSession = uptime
            lastRead = -.infinity
            pump = Task { [weak self] in
                // The 10 Hz control clock bounds UI/event traffic independently of render blocks.
                while !Task.isCancelled {
                    guard let keepGoing = await self?.tick(), keepGoing else { break }
                    do { try await Task.sleep(for: .milliseconds(100)) } catch { break }
                }
            }
        }
        accept(event)
    }

    private func accept(_ event: SonicEvent) {
        if event.kind == .reload {
            lastRead = -.infinity
            lastModification = nil
        }
        if mixer.count == 0 && [.start, .thinking, .prompt, .tool, .reading, .writing, .planning, .active, .waiting].contains(event.kind) {
            needsSeed = true
        }
        mixer.accept(event, at: uptime, store: store)
    }

    private func tick() -> Bool {
        let now = uptime
        for _ in 0..<64 {
            let count = packet.withUnsafeMutableBytes { buffer in
                cl_receive(fd, buffer.baseAddress?.assumingMemoryBound(to: CChar.self), Int32(buffer.count))
            }
            guard count > 0 else { break }
            if count < packet.count,
                let event = try? JSONDecoder().decode(SonicEvent.self, from: Data(packet.prefix(Int(count))))
            {
                accept(event)
            }
        }
        if now - lastRead >= 1 {
            lastRead = now
            // The desktop editor writes this flag when it closes; it is not the user's mute.
            paused = FileManager.default.fileExists(atPath: store.root.appendingPathComponent("paused").path)
            saving = Power.saving
            mixer.saving = saving
            mixer.reload(store)
            let url = store.root.appendingPathComponent("config.json")
            let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            if modified != lastModification || config == nil || modified == nil {
                do {
                    config = try store.load()
                    lastModification = modified
                } catch {
                    // Preserve the last valid transport state. Invalid first reads stay silent.
                    if config == nil { NSLog("Claura configuration unavailable") }
                }
            }
        }
        if needsSeed, var value = config, mixer.count > 0 {
            needsSeed = false
            if value.engine == "generative", value.seedPinned == false {
                value.seed = UInt64.random(in: 1...4_294_967_295)
                do {
                    try store.save(value)
                    config = value
                } catch { NSLog("Claura could not persist the new seed") }
            }
        }
        guard var config else {
            shutdown()
            return false
        }
        if paused { config.muted = true }
        config = config.adjustedForPower(saving)
        let frames = mixer.mix(config, at: now, alive: { kill($0, 0) == 0 })
        let rows = mixer.rows.map { row in
            var entry = row
            let frame = mixer.isIndividual(row.id) ? frames[row.id] : frames[""]
            if let frame, frame.config.volume > 0 {
                entry.level = (frame.config.volume * 100).rounded() / 10000
                entry.tone = frame.config.harmonics.sorted().map { ($0 * frame.config.frequency * 100).rounded() / 100 }
                entry.ambience = (frame.config.ambience ?? [:]).filter { $0.value > 0 }.map(\.key).sorted()
            }
            entry.solo = mixer.solo == row.id
            return entry
        }
        if rows != lastRows {
            do {
                try SessionDirectory.publish(rows)
                lastRows = rows
            } catch { NSLog("Claura session inventory unavailable") }
        }
        let trackConfig = frames[""]?.config
        track.apply(trackConfig ?? config, root: store.root, active: trackConfig?.engine == "mp3", at: now)
        ambience.apply(frames.mapValues { frame in
            guard frame.config.enabled, !frame.config.muted else { return [:] }
            return (frame.config.ambience ?? [:]).mapValues { Float(frame.config.volume / 100 * $0 / 100) }
        }, at: now)
        if !mixer.isEmpty { lastSession = now }
        if Trace.enabled {
            Trace.write(frames.sorted { $0.key < $1.key }.map { key, frame in
                String(format: "%@=%@:%.1f/%x", key.isEmpty ? "shared" : String(key.suffix(12)), frame.config.engine, frame.config.volume, frame.mask)
            }.joined(separator: " ") + " paused=\(paused) graph=\(graph != nil) amb=\(ambience.running)")
        }
        if let graph, !graph.running {
            Trace.write("graph stopped: engine not running or device rate changed")
            self.graph = nil
        }
        if now - failureTime >= 2 {
            do {
                let synth = frames.filter { $0.value.config.engine == "generative" }
                if graph == nil && !synth.isEmpty {
                    graph = try AudioGraph()
                    Trace.write("graph created")
                }
                try graph?.apply(synth, at: now)
                if graph?.isEmpty == true { graph = nil }
                // Silence must cost nothing: stop the synthesizer and close the output device.
                if synth.isEmpty {
                    let since = quietSince ?? now
                    quietSince = since
                    if graph != nil && now - since > config.fadeOutSeconds + 1 { graph = nil }
                } else {
                    quietSince = nil
                }
            } catch {
                failureTime = now
                graph = nil
                NSLog("Claura audio unavailable: %@", String(describing: error))
            }
        }
        if !track.running && !ambience.running && graph == nil && (mixer.stopped || (mixer.isEmpty && now - lastSession > 2)) {
            shutdown()
            return false
        }
        return true
    }

    private func shutdown() {
        graph = nil
        if fd >= 0 {
            try? FileManager.default.removeItem(at: SessionDirectory.file)
            lastRows = nil
            cl_close(fd)
            fd = -1
        }
        pump = nil
    }

    /// Keep a standalone CLI owner alive until all leases and release tails close.
    public func wait() async { await pump?.value }

    /// Leaves the Darwin background band and its CPU and I/O throttling.
    static func leaveBackground() {
        setpriority(PRIO_DARWIN_PROCESS, 0, 0)
        setiopolicy_np(IOPOL_TYPE_DISK, IOPOL_SCOPE_PROCESS, IOPOL_DEFAULT)
    }

    /// Whether the kernel still applies the background policy to this process.
    static var inBackground: Bool { getpriority(PRIO_DARWIN_PROCESS, 0) != 0 }
}
