import Darwin
import AVFoundation
import Foundation
import Testing

@testable import ClauraKit
import ClauraScan

@Suite("Session routing and discovery")
struct SessionRouterTests {
    @Test("Terminal identifiers are stable, lowercase and valid profile keys")
    func terminalIdentity() throws {
        let id = TerminalScan.identifier(device: "ttys004", leader: 4321)
        #expect(id == "tty-ttys004-4321")
        let store = AtmosphereStore(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: store.root) }
        #expect(try store.profile(id) == SessionProfile())
        #expect(AtmosphereStore.groupProfileID("com.googlecode.iTerm2") == "app:com.googlecode.iterm2")
        // This test runs under some process tree; the scan must not crash and must list valid IDs.
        for terminal in TerminalScan.terminals() { #expect(terminal.id.hasPrefix("tty-")) }
    }

    @Test("The scan never reads inside privacy-guarded folders unless allowed")
    func protectedFolders() throws {
        #expect(TerminalScan.isProtected("/Users/a/Documents/repo/src", home: "/Users/a"))
        #expect(TerminalScan.isProtected("/Users/a/Desktop", home: "/Users/a"))
        #expect(TerminalScan.isProtected("/Users/a/Library/Mobile Documents/x", home: "/Users/a"))
        #expect(TerminalScan.isProtected("/Volumes/USB/repo", home: "/Users/a"))
        #expect(!TerminalScan.isProtected("/Users/a/dev/repo", home: "/Users/a"))
        #expect(!TerminalScan.isProtected("/Users/a/DocumentsArchive", home: "/Users/a"))
        let repo = FileManager.default.temporaryDirectory.appendingPathComponent("claura-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: repo) }
        try FileManager.default.createDirectory(at: repo.appendingPathComponent(".git"), withIntermediateDirectories: true)
        try "ref: refs/heads/feature/x\n".write(to: repo.appendingPathComponent(".git/HEAD"), atomically: true, encoding: .utf8)
        let (name, branch) = TerminalScan.project(at: repo.path, reading: .all)
        #expect(name == repo.lastPathComponent && branch == "feature/x")
        // Skipping touches no file: the folder name comes from the path alone.
        let (skipped, none) = TerminalScan.project(at: repo.path, reading: .skip)
        #expect(skipped == repo.lastPathComponent && none == nil)
    }

    @Test("Solo silences every other source and overrides the session's mute")
    func solo() throws {
        let store = AtmosphereStore(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: store.root) }
        var router = SessionRouter()
        let base = try Atmosphere.element("earth")
        for id in ["a", "b", "c"] { router.accept(SonicEvent(.active, id: id), at: 0, store: store) }
        var muted = SessionProfile()
        muted.muted = true
        try store.saveProfile(muted, id: "b")
        try store.setSolo("b")
        router.reload(store)
        let soloed = router.mix(base, at: 0.1, alive: { _ in true })
        #expect(Array(soloed.keys) == ["b"])
        #expect(soloed["b"]?.config.muted == false)
        try store.setSolo(nil)
        router.reload(store)
        let back = router.mix(base, at: 0.2, alive: { _ in true })
        #expect(back.keys.contains(""))
        #expect(back["b"] == nil)
    }

    @Test("Terminals inherit their application's profile until they get their own")
    func applicationProfile() throws {
        let store = AtmosphereStore(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: store.root) }
        let base = try Atmosphere.element("earth")
        var app = SessionProfile()
        app.mix = try app.editor(base).selecting("water")
        try store.saveProfile(app, id: try #require(AtmosphereStore.groupProfileID("com.apple.terminal")))
        var router = SessionRouter()
        router.accept(SonicEvent(.active, id: "tty-ttys001-10", group: "com.apple.Terminal"), at: 0, store: store)
        router.accept(SonicEvent(.active, id: "tty-ttys002-20", group: "com.mitchellh.ghostty"), at: 0, store: store)
        let frames = router.mix(base, at: 0.1, alive: { _ in true })
        #expect(frames["tty-ttys001-10"]?.config.preset == "water")
        #expect(frames[""]?.config.preset == "earth")
        var rules = TerminalRules()
        rules.apps["com.apple.terminal"] = "off"
        try store.saveRules(rules)
        #expect(store.rules().mode(for: "com.apple.Terminal") == "off")
        #expect(store.rules().mode(for: "com.mitchellh.ghostty") == "agents")
    }

    @Test("Battery saving switches to reactive without touching the stored mode")
    func batterySaving() throws {
        var p = try Atmosphere.element("earth")
        p.mode = "adaptive"
        #expect(p.adjustedForPower(true).mode == "reactive")
        #expect(p.adjustedForPower(false).mode == "adaptive")
        p.batterySaver = false
        #expect(p.adjustedForPower(true).mode == "adaptive")
        p.batterySaver = nil
        #expect(try p.selecting("air").adjustedForPower(true).mode == "reactive")
        #expect(p.mode == "adaptive")
    }

    @Test("Recorded ambience levels are validated and survive a preset change")
    func ambience() throws {
        var p = try Atmosphere.element("earth")
        p.ambience = ["rain": 40, "birds": 0]
        #expect(throws: Never.self) { try p.validated() }
        #expect(try p.selecting("fire").ambience?["rain"] == 40)
        p.ambience = ["thunder": 10]
        #expect(throws: Atmosphere.Failure.self) { try p.validated() }
        for name in Atmosphere.ambiences { #expect(AmbiencePlayer.url(name) != nil) }
    }

    @Test("One shared mix until a panel gets its own preset, trim, voices or mute")
    func isolation() throws {
        let store = AtmosphereStore(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: store.root) }
        var router = SessionRouter()
        var base = try Atmosphere.element("earth")
        let alive: (Int32) -> Bool = { _ in true }
        for id in ["a","b","c"] { router.accept(SonicEvent(.active,id:id),at:0,store:store) }
        let before = router.mix(base,at:0.1,alive:alive)
        #expect(before.count == 1)
        #expect(before[""]?.config.volume == 15)
        var prefs = SessionProfile()
        var water = try prefs.editor(base).selecting("water")
        water.volume = 50
        water.channels[0].muted = true
        prefs.mix = water
        try store.saveProfile(prefs,id:"A")
        router.reload(store)
        let mixed = router.mix(base,at:0.2,alive:alive)
        #expect(mixed.count == 2)
        #expect(mixed["a"]?.config.preset == "water")
        #expect(mixed["a"]?.config.volume == 3.75)
        #expect(mixed["a"]?.config.channels[0].muted == true)
        #expect(mixed[""]?.config.preset == "earth")
        #expect(mixed[""]?.config.volume == 7.5)
        #expect(mixed[""]?.config.channels[0].muted == false)
        #expect((mixed[""]?.mask ?? 0) >> 16 == 0)
        prefs.muted = true
        try store.saveProfile(prefs,id:"a")
        router.accept(SonicEvent(.reload,id:"test"),at:1,store:store)
        router.reload(store)
        router.accept(SonicEvent(.permission,id:"a"),at:1.3,store:store)
        let result = router.mix(base,at:1.4,alive:alive)
        #expect(result["a"] == nil)
        #expect(result[""]?.config.volume == 15)
        #expect(router.rows.count == 3)
        base.muted = true
        #expect(router.mix(base,at:2,alive:alive).isEmpty)
        try store.saveProfile(SessionProfile(),id:"a")
        router.accept(SonicEvent(.reload,id:"test"),at:2,store:store)
        router.reload(store)
        base.muted = false
        #expect(router.mix(base,at:3,alive:alive).count == 1)
        #expect(router.rows.count == 3)
        _ = router.mix(base,at:13,alive:alive)
        #expect(router.rows.isEmpty)
        #expect(router.isEmpty)
    }

    @Test("Two custom sessions preserve alert voices and respect master controls")
    func simultaneous() throws {
        let store = AtmosphereStore(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: store.root) }
        var router = SessionRouter()
        var master = try Atmosphere.element("earth")
        for (id, voice) in [("first","wood"),("second","halo")] {
            var profile = SessionProfile()
            profile.mix = profile.editor(master)
            profile.mix?.inputVoice = voice
            try store.saveProfile(profile,id:id)
            router.accept(SonicEvent(.input,id:id),at:0,store:store)
        }
        let result = router.mix(master,at:0.1,alive:{ _ in true })
        #expect(result.count == 2)
        #expect(result["first"]?.config.inputVoice == "wood")
        #expect(result["second"]?.config.inputVoice == "halo")
        #expect(result.values.reduce(0) { $0 + $1.config.volume } == master.volume)
        master.enabled = false
        #expect(router.mix(master,at:0.2,alive:{ _ in true }).isEmpty)
        #expect(throws: Atmosphere.Failure.self) { try store.profile("../bad") }
        router.accept(SonicEvent(.stop,id:"test"),at:0.3,store:store)
        #expect(router.isEmpty)
    }

    @Test("The audio owner leaves the background band a launch agent gave it")
    func audioLeavesBackground() {
        setpriority(PRIO_DARWIN_PROCESS, 0, PRIO_DARWIN_BG)
        #expect(AudioHub.inBackground)
        AudioHub.leaveBackground()
        #expect(!AudioHub.inBackground)
    }

    @Test("A quiet CPU sample does not end a turn the hooks report as running")
    func hooksOutrankActivity() {
        var mixer = SessionMixer()
        mixer.accept(SonicEvent(.prompt, id: "tty-ttys001-42"), at: 0)
        mixer.accept(SonicEvent(.thinking, id: "tty-ttys001-42"), at: 1)
        mixer.accept(SonicEvent(.waiting, id: "tty-ttys001-42", group: "com.apple.Terminal"), at: 3)
        mixer.accept(SonicEvent(.waiting, id: "tty-ttys001-42", group: "com.apple.Terminal"), at: 5)
        #expect(mixer.sessions["tty-ttys001-42"]?.phase == .thinking)
        #expect(mixer.pendingStops.isEmpty)
        // Without hooks, CPU activity alone still ends the turn.
        mixer.accept(SonicEvent(.active, id: "tty-ttys002-43", group: "com.apple.Terminal"), at: 0)
        mixer.accept(SonicEvent(.waiting, id: "tty-ttys002-43", group: "com.apple.Terminal"), at: 3)
        #expect(mixer.sessions["tty-ttys002-43"]?.phase == .waiting)
        // A lost Stop hook stops guarding after three minutes.
        mixer.accept(SonicEvent(.waiting, id: "tty-ttys001-42", group: "com.apple.Terminal"), at: 200)
        #expect(mixer.sessions["tty-ttys001-42"]?.phase == .waiting)
    }

    @Test("An audition uses the selected mix while an inherited session is active")
    func preview() throws {
        var mixer = SessionMixer()
        let base = try Atmosphere.element("earth")
        var custom = try Atmosphere.element("fire")
        custom.inputVoice = "wood"
        mixer.accept(SonicEvent(.active, id: "other"), at: 0)
        mixer.accept(SonicEvent(.audition, id: "input", options: custom), at: 1)
        let result = mixer.mix(base, at: 1.1, alive: { _ in true })
        #expect(result.0.inputVoice == "wood")
        #expect(result.1 >> 16 == 1)
        #expect(mixer.mix(base, at: 5, alive: { _ in true }).0.preset == "earth")
    }

    @Test("The offline graph mixes two fundamentals and detaches only the retired source")
    func audioGraph() throws {
        let engine = AVAudioEngine()
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024))
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 1024)
        try #require(engine.isInManualRenderingMode)
        let graph = try AudioGraph(engine: engine)
        func tone(_ frequency: Double) throws -> SessionRouter.Output {
            var p = try Atmosphere.element("earth")
            p.frequency = frequency
            p.fadeInSeconds = 0.1
            p.fadeOutSeconds = 0.1
            p.space = 0
            p.depth = 0
            p.subbass = 0
            p.field = 0
            p.brownNoise = 0
            p.pinkNoise = 0
            p.particles = 0
            for i in p.channels.indices { p.channels[i].muted = true }
            return SessionRouter.Output(config: p, mask: 1)
        }
        func measure() throws -> (Double,Double) {
            var samples = [Float]()
            for block in 0..<48 {
                let result = try engine.renderOffline(1024, to: buffer)
                try #require(result == .success)
                if block >= 24 {
                    let channel = try #require(buffer.floatChannelData?[0])
                    samples.append(contentsOf: UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
                }
            }
            func strength(_ hz: Double) -> Double {
                var x = 0.0, y = 0.0
                for (i, sample) in samples.enumerated() {
                    let phase = 2 * Double.pi * hz * Double(i) / format.sampleRate
                    x += Double(sample) * cos(phase)
                    y += Double(sample) * sin(phase)
                }
                return hypot(x,y) / Double(samples.count)
            }
            return (strength(136.1), strength(210.42))
        }
        let b = try tone(210.42)
        try graph.apply(["a": try tone(136.1), "b": b], at: 0)
        let both = try measure()
        #expect(both.0 > 0.0001 && both.1 > 0.0001)
        try graph.apply(["b": b], at: 1)
        _ = try measure()
        try graph.apply(["b": b], at: 2)
        let solo = try measure()
        #expect(solo.0 < both.0 * 0.05)
        #expect(solo.1 > both.1 * 0.5)
    }
}
