/// One persistent strip in the acoustic, electronic and weather mix.
public struct MixChannel: Codable, Equatable, Sendable {
    /// Instrument or texture selected within this channel's family.
    public var voice: String
    /// Fader position, spectral colour, articulation and response to agent gestures, from 0 to 100.
    public var level, color, swell, response: Double
    /// Stereo position from -100 (left) to 100 (right).
    public var pan: Double
    /// Octave offset relative to the family's natural register, from -1 to 1.
    public var octave: Int
    /// Silence this channel without losing the fader value.
    public var muted: Bool
    /// Stable channel order shared with the render kernel.
    public static let families = [
        ["cello", "violin"], ["flute", "clarinet"], ["horn", "flugelhorn"], ["pad", "glass"],
        ["rain"], ["ocean"], ["wind"],
    ]

    func valid(at index: Int) -> Bool {
        Self.families[index].contains(voice) && (-100...100).contains(pan)
            && (-1...1).contains(octave) && (index < 4 || octave == 0)
            && [level, color, swell, response].allSatisfy { (0...100).contains($0) }
    }
}
