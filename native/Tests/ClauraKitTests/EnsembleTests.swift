import Foundation
import Testing

@testable import ClauraKit

@Suite("Ensemble and completion cues")
struct EnsembleTests {
    @Test("Agent gestures and a single completion edge across simultaneous sessions")
    func gestures() throws {
        let config = try Atmosphere.element("earth")
        var mixer = SessionMixer()
        mixer.accept(SonicEvent(.planning, id: "one"), at: 0)
        mixer.accept(SonicEvent(.tool, id: "two"), at: 0)
        let initial = mixer.mix(config, at: 0.2, alive: { _ in true }).1
        #expect(initial & 64 != 0 && initial & 512 != 0)
        mixer.accept(SonicEvent(.complete, id: "one"), at: 3)
        let first = mixer.mix(config, at: 3, alive: { _ in true }).1
        #expect(first >> 16 == 1)
        mixer.accept(SonicEvent(.complete, id: "two"), at: 3.15)
        let second = mixer.mix(config, at: 3.16, alive: { _ in true }).1
        #expect(second >> 16 == 1)
        mixer.accept(SonicEvent(.end, id: "two"), at: 4)
        let released = mixer.mix(config, at: 4, alive: { _ in true }).1
        #expect(released >> 16 == 0)
    }

    @Test("A brief wait, a muted panel and a disabled cue stay silent")
    func transient() throws {
        var mixer = SessionMixer()
        var p = try Atmosphere.element("water")
        mixer.accept(SonicEvent(.active, id: "one"), at: 0)
        mixer.accept(SonicEvent(.waiting, id: "one"), at: 2)
        mixer.accept(SonicEvent(.active, id: "one"), at: 2.3)
        mixer.accept(SonicEvent(.silence, id: "two"), at: 2)
        mixer.accept(SonicEvent(.writing, id: "two"), at: 2.1)
        mixer.accept(SonicEvent(.complete, id: "two"), at: 2.4)
        mixer.accept(SonicEvent(.active, id: "three"), at: 2.4)
        mixer.accept(SonicEvent(.paused, id: "three"), at: 2.5)
        mixer.accept(SonicEvent(.waiting, id: "three"), at: 2.6)
        let silent = mixer.mix(p, at: 3, alive: { _ in true }).1
        #expect(silent >> 16 == 0)
        mixer.accept(SonicEvent(.waiting, id: "one"), at: 5)
        let settled = mixer.mix(p, at: 5.7, alive: { _ in true }).1
        #expect(settled >> 16 == 1)
        p.stopLevel = 0
        let disabled = mixer.mix(p, at: 5.8, alive: { _ in true }).1
        #expect(disabled >> 16 == 0)
    }

    @Test("Preset migration, malformed strips and stored timbres")
    func model() throws {
        var p = try Atmosphere.decode(Data(#"{"preset":"air","engine":"generative"}"#.utf8))
        #expect(p.channels.count == 7)
        p.channels[0].voice = "violin"
        p.channels[2].pan = -72
        p.stopVoice = "harp"
        let saved = try Atmosphere.decode(JSONEncoder().encode(p))
        #expect(saved == p)
        p.channels[1].voice = "violin"
        #expect(throws: Atmosphere.Failure.self) { try p.validated() }
        p.channels.removeAll()
        #expect(throws: Atmosphere.Failure.self) { try p.validated() }
    }

    @Test("Each instrument, weather channel and stop cue produces bounded audio")
    func stems() throws {
        var p = try Atmosphere.element("earth")
        p.foundation = 0
        p.depth = 0
        p.field = 0
        p.particles = 0
        p.pinkNoise = 0
        p.brownNoise = 0
        p.fadeInSeconds = 0.1
        for i in p.channels.indices { p.channels[i].muted = true }
        func peak(_ settings: Atmosphere, _ mask: UInt32) throws -> Float {
            let core = try RenderCore(rate: 48000)
            _ = try core.update(settings, mask: mask)
            var l = [Float](repeating: 0, count: 96000)
            var r = l
            core.render(&l, &r, 96000)
            return l.map { abs($0) }.max() ?? 0
        }
        let silence = try peak(p, 0)
        #expect(silence == 0)
        for i in p.channels.indices {
            for voice in MixChannel.families[i] {
                var single = p
                single.channels[i].voice = voice
                single.channels[i].muted = false
                single.channels[i].level = 65
                let maximum = try peak(single, 512)
                #expect(maximum > 0 && maximum < 0.96)
            }
        }
        for voice in Atmosphere.stopVoices {
            p.stopVoice = voice
            let maximum = try peak(p, 65536)
            #expect(maximum > 0 && maximum < 0.96)
        }
    }
}
