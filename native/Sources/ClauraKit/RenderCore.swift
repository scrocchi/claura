import ClauraDSP
import Foundation

/// Immutable ownership of one C state. The single producer publishes snapshots
/// through a bounded SPSC queue. Only one consumer ever mutates DSP history.
final class RenderCore: @unchecked Sendable {
    private let handle: OpaquePointer

    init(rate: Double) throws {
        guard let handle = cl_create(rate) else { throw Atmosphere.Failure.unavailable }
        self.handle = handle
    }

    deinit { cl_destroy(handle) }

    func update(_ input: Atmosphere, mask: UInt32) throws -> Bool {
        let c = try input.validated()
        var p = ClauraParams()
        p.hz = c.frequency
        p.volume = c.volume / 100
        p.seed = c.seed
        p.scene = Int32(Atmosphere.elements.firstIndex(of: c.preset) ?? 0)
        p.voices = Int32(c.maxVoices)
        p.ratioCount = Int32(c.harmonics.count)
        withUnsafeMutableBytes(of: &p.ratios) { target in
            c.harmonics.withUnsafeBytes { target.copyBytes(from: $0) }
        }
        let strips: [Double] = c.channels.enumerated().flatMap { index, channel -> [Double] in
            let voice = MixChannel.families[index].firstIndex(of: channel.voice) ?? 0
            return [
                channel.muted ? 0 : channel.level / 100, channel.color / 100, channel.swell / 100,
                channel.pan / 100, channel.response / 100, Double(channel.octave), Double(voice),
            ]
        }
        withUnsafeMutableBytes(of: &p.strips) { target in
            strips.withUnsafeBytes { target.copyBytes(from: $0) }
        }
        let cue = (AgentCue(rawValue: (mask >> 11) & 3) ?? .complete).settings(c)
        p.cueLevel = cue.level / 100
        p.cueVoice = Int32(Atmosphere.stopVoices.firstIndex(of: cue.voice) ?? 0)
        p.signature = mask
        p.warmth = c.warmth / 100
        p.depth = c.harmonics.contains(0.5) ? c.depth / 100 : 0
        p.bass = c.harmonics.contains(0.25) ? c.subbass / 100 : 0
        p.motion = c.movement / 100
        p.width = c.width / 100
        p.wet = c.space / 100
        p.field = c.field / 100
        p.foundation = c.foundation / 100
        p.brightness = c.brightness / 100
        p.density = c.complexity / 100
        p.grains = c.particles / 100
        p.pink = c.pinkNoise / 100
        p.brown = c.brownNoise / 100
        p.breath = c.breath / 100
        p.period = c.breathPeriodSeconds
        p.evolution = c.evolutionSeconds
        p.attack = c.fadeInSeconds
        p.release = c.fadeOutSeconds
        p.experimental = c.schumannModulation
        p.limiter = c.limiterEnabled
        return cl_submit(handle, &p)
    }

    func render(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ frames: Int) {
        cl_render(handle, left, right, Int32(frames))
    }
}
