import Foundation
import Testing

@testable import ClauraKit

@Suite("Claura offline and control invariants")
struct ClauraTests {
    @Test("Exact ratios and octave transposition")
    func tuning() throws {
        let earth = try Atmosphere.element("earth")
        let expected = [34.025, 68.05, 136.10, 204.15, 272.20, 340.25, 408.30, 544.40, 816.60, 1088.80]
        for (r, hz) in zip(earth.harmonics, expected) { #expect(abs(earth.frequency * r - hz) < 1e-8) }
        let octave = try #require(Atmosphere.transpose(seconds: 31_557_600, into: 130...150))
        #expect(abs(octave - 136.1) < 0.01)
        #expect(Atmosphere.transpose(seconds: -1, into: 100...200) == nil)
    }

    @Test("Legacy migration, invalid ranges, named seed restore")
    func persistence() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AtmosphereStore(root: root)
        let old = try Atmosphere.decode(Data(#"{"sound":"custom","volume":22,"enabled":false}"#.utf8))
        #expect(old.engine == "mp3" && old.sound == "custom" && !old.enabled)
        var scene = try store.load()
        try store.save(scene, as: "snapshot")
        let loaded = try store.load("snapshot")
        #expect(scene == loaded)
        #expect(throws: Atmosphere.Failure.self) { try store.save(scene, as: "../bad") }
        scene.frequency = .infinity
        #expect(throws: Atmosphere.Failure.self) { try store.save(scene) }
        scene = loaded
        scene.harmonics = [0, 1, 1]
        #expect(throws: Atmosphere.Failure.self) { try store.save(scene) }
    }

    @Test("Multiple clients share gain and independent leases")
    func clients() throws {
        var mixer = SessionMixer()
        var p = try Atmosphere.element("water")
        mixer.accept(SonicEvent(.start, id: "1"), at: 0)
        #expect(mixer.mix(p, at: 0, alive: { _ in true }).0.volume == p.volume * p.adaptiveIdleGain)
        mixer.accept(SonicEvent(.reading, id: "1"), at: 1)
        mixer.accept(SonicEvent(.writing, id: "2"), at: 1)
        let active = mixer.mix(p, at: 2, alive: { _ in true }).0
        #expect(active.volume == p.volume && active.pinkNoise > p.pinkNoise && active.field > p.field)
        mixer.accept(SonicEvent(.end, id: "1"), at: 2)
        #expect(mixer.mix(p, at: 2, alive: { _ in true }).0.volume == p.volume)
        mixer.accept(SonicEvent(.idle, id: "2"), at: 3)
        p.mode = "reactive"
        #expect(mixer.mix(p, at: 4, alive: { _ in true }).0.volume == 0)
        p.mode = "continuous"
        #expect(mixer.mix(p, at: 4, alive: { _ in true }).0.volume == p.volume)
        mixer.accept(SonicEvent(.stop, id: "cli"), at: 5)
        #expect(mixer.mix(p, at: 5, alive: { _ in true }).0.volume == 0 && mixer.isEmpty)
    }

    @Test("Six distinct panel accents share gain, expire and release their slots")
    func accents() throws {
        var mixer = SessionMixer()
        let scene = try Atmosphere.element("earth")
        for i in 0..<6 {
            mixer.accept(SonicEvent(.active, id: "panel-\(i)"), at: 0)
        }
        let (mix, mask) = mixer.mix(scene, at: 1, alive: { _ in true })
        #expect(mask == 63)
        #expect(mix.volume == scene.volume)
        mixer.accept(SonicEvent(.end, id: "panel-2"), at: 2)
        mixer.accept(SonicEvent(.active, id: "replacement"), at: 3)
        #expect(mixer.mix(scene, at: 4, alive: { _ in true }).1 == 63)
        #expect(mixer.mix(scene, at: 13, alive: { _ in true }).0.volume == 0)
        #expect(mixer.isEmpty)
    }

    @Test("Seed and phase do not depend on the device buffer length")
    func repeatable() throws {
        func samples(_ block: Int, seed: UInt64) throws -> [Float] {
            let core = try RenderCore(rate: 48000)
            var p = try Atmosphere.element("earth")
            p.seed = seed
            _ = try core.update(p, mask: 0)
            var l = [Float](repeating: 0, count: block)
            var r = l
            var result = [Float]()
            for _ in 0..<(96000 / block) {
                core.render(&l, &r, block)
                result += l
            }
            return result
        }
        let a = try samples(64, seed: 47)
        let b = try samples(500, seed: 47)
        let c = try samples(500, seed: 48)
        #expect(a == b)
        #expect(a != c)
    }

    @Test("Strongest steady component matches the selected fundamental", arguments: Atmosphere.elements)
    func frequency(_ name: String) throws {
        var p = try Atmosphere.element(name)
        for i in p.channels.indices { p.channels[i].muted = true }
        p.field = 0
        p.depth = 0
        p.pinkNoise = 0
        p.brownNoise = 0
        p.particles = 0
        p.space = 0
        p.fadeInSeconds = 0.1
        let core = try RenderCore(rate: 48000)
        _ = try core.update(p, mask: 0)
        var l = [Float](repeating: 0, count: 480000)
        var r = l
        core.render(&l, &r, 480000)
        let crossings = (48000..<l.count).filter { l[$0 - 1] < 0 && l[$0] >= 0 }
        let elapsed = try #require(crossings.last) - (try #require(crossings.first))
        let frequency = Double(crossings.count - 1) * 48000 / Double(elapsed)
        #expect(abs(frequency - p.frequency) < 0.01)
    }

    @Test("Filter stability, limiter, release and changes of preset at 44.1 kHz")
    func stress() throws {
        let core = try RenderCore(rate: 44100)
        var l = [Float](repeating: 0, count: 1024)
        var r = l
        var last: Float = 0
        var maxStep: Float = 0
        let long = ProcessInfo.processInfo.environment["CLAURA_SOAK"] == "1"
        for block in 0..<(long ? 160000 : 1500) {
            if block % 280 == 0 {
                var p = try Atmosphere.element(Atmosphere.elements[(block / 280) % 5])
                p.volume = 100
                p.pinkNoise = 100
                p.space = 100
                p.complexity = 100
                _ = try core.update(p, mask: 31)
            }
            core.render(&l, &r, 1024)
            guard l.allSatisfy({ $0.isFinite && abs($0) <= 0.961 }),
                r.allSatisfy({ $0.isFinite && abs($0) <= 0.961 })
            else {
                Issue.record("Unbounded sample")
                return
            }
            maxStep = max(maxStep, abs(l[0] - last))
            last = l[1023]
        }
        #expect(maxStep < 0.7)
        var stop = try Atmosphere.element("space")
        stop.volume = 0
        stop.fadeOutSeconds = 0.25
        _ = try core.update(stop, mask: 0)
        for _ in 0..<18 { core.render(&l, &r, 1024) }
        #expect(l.allSatisfy { abs($0) < 0.000001 })
    }
}
