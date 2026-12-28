import Foundation
import Testing
@testable import ClauraKit

@Suite("Independent agent alerts")
struct AgentCueTests {
    @Test("Old scenes keep their completion sound and receive separate input and permission controls")
    func migration() throws {
        var p = try Atmosphere.decode(Data(#"{"engine":"generative","stopVoice":"halo","stopLevel":7}"#.utf8))
        #expect(p.stopVoice == "halo" && p.inputVoice == "droplets" && p.permissionVoice == "bronze")
        p.inputVoice = "wood"
        p.inputLevel = 0
        p.permissionVoice = "chime"
        p.permissionLevel = 54
        let restored = try Atmosphere.decode(JSONEncoder().encode(p.selecting("water")))
        for cue in AgentCue.allCases {
            #expect(cue.settings(p).voice == cue.settings(restored).voice)
            #expect(cue.settings(p).level == cue.settings(restored).level)
        }
        p.permissionLevel = -1
        #expect(throws: Atmosphere.Failure.self) { try p.validated() }
        p.permissionLevel = 10
        p.inputVoice = "unknown"
        #expect(throws: Atmosphere.Failure.self) { try p.validated() }
    }

    @Test("A waiting heartbeat or an idle notification cannot turn a question into completion")
    func attention() throws {
        var mix = SessionMixer()
        let p = try Atmosphere.element("air")
        mix.accept(SonicEvent(.active, id:"a"),at:0)
        mix.accept(SonicEvent(.waiting, id:"a"),at:1)
        mix.accept(SonicEvent(.input, id:"a"),at:1.1)
        #expect(mix.mix(p,at:1.1,alive:{_ in true}).1 >> 11 == 33)
        mix.accept(SonicEvent(.paused, id:"a"),at:1.3)
        mix.accept(SonicEvent(.waiting, id:"a"),at:1.4)
        #expect(mix.mix(p,at:2.2,alive:{_ in true}).1 >> 16 == 0)
        mix.accept(SonicEvent(.input, id:"a"),at:6)
        #expect(mix.mix(p,at:6,alive:{_ in true}).1 >> 16 == 0)
        mix.accept(SonicEvent(.prompt, id:"a"),at:7)
        mix.accept(SonicEvent(.complete, id:"a"),at:8)
        #expect(mix.mix(p,at:8,alive:{_ in true}).1 >> 11 == 64)
    }

    @Test("Adjacent categories are spaced and repeated permission events coalesce")
    func adjacent() throws {
        var mix = SessionMixer()
        let p = try Atmosphere.element("space")
        mix.accept(SonicEvent(.input,id:"a"),at:0)
        mix.accept(SonicEvent(.permission,id:"b"),at:0.01)
        mix.accept(SonicEvent(.permission,id:"c"),at:0.02)
        #expect(mix.mix(p,at:0.05,alive:{_ in true}).1 >> 11 == 33)
        #expect(mix.mix(p,at:0.6,alive:{_ in true}).1 >> 16 == 0)
        #expect(mix.mix(p,at:1.1,alive:{_ in true}).1 >> 11 == 66)
        #expect(mix.mix(p,at:2.5,alive:{_ in true}).1 >> 16 == 0)
    }

    @Test("Individual zero levels, muted panels and a muted master suppress attention cues")
    func silence() throws {
        var p = try Atmosphere.element("earth")
        var mixer = SessionMixer()
        p.inputLevel = 0
        p.stopLevel = 0
        mixer.accept(SonicEvent(.input,id:"a"),at:1)
        mixer.accept(SonicEvent(.silence,id:"b"),at:1)
        mixer.accept(SonicEvent(.permission,id:"b"),at:1.1)
        #expect(mixer.mix(p,at:1.2,alive:{_ in true}).1 >> 16 == 0)
        mixer.accept(SonicEvent(.permission,id:"a"),at:1.3)
        #expect(mixer.mix(p,at:1.3,alive:{_ in true}).1 >> 11 == 34)
        p.muted = true
        #expect(mixer.mix(p,at:1.4,alive:{_ in true}).1 >> 16 == 0)
    }

    @Test("Audition routes through the selected category")
    func audition() throws {
        let p = try Atmosphere.element("fire")
        for (name, category) in [("complete",AgentCue.complete),("input",.input),("permission",.permission)] {
            var mixer = SessionMixer()
            mixer.accept(SonicEvent(.audition,id:name,options:p),at:0)
            let word = mixer.mix(p,at:0,alive:{_ in true}).1
            #expect(word >> 16 == 1)
            #expect(word & (3 << 11) == category.bits)
        }
    }
}
