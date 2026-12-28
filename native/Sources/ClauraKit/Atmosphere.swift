import Foundation
import ClauraTransport

/// Validated transport shared by the offline renderer, host and editor.
public struct Atmosphere: Codable, Equatable, Sendable {
    /// Four instrument families followed by rain, surf and wind.
    public var channels: [MixChannel]
    /// Completion timbre and relative level. A zero level disables the cue.
    public var stopVoice: String
    /// Completion fader in percent of the internal cue level.
    public var stopLevel: Double
    /// Sound for an explicit question and its level from zero to 100.
    public var inputVoice: String
    /// Independent question fader. Zero silences questions.
    public var inputLevel: Double
    /// Sound for requests to authorize an action.
    public var permissionVoice: String
    /// Independent approval fader. Zero silences permission requests.
    public var permissionLevel: Double
    /// Stable timbre identifiers shared by the mixer and DSP.
    public static let stopVoices = ["bloom", "chime", "harp", "halo", "bells", "droplets", "bronze", "wood"]
    /// The supported file and synthesis backends.
    public var engine: String
    /// The element that supplies the timbre defaults.
    public var preset: String
    /// Adaptive, continuous or reactive gating.
    public var mode: String
    /// Reproducible starting state. Restricted to JSON-safe integer precision.
    public var seed: UInt64
    /// A manually selected or saved seed survives the next independent session.
    public var seedPinned: Bool?
    /// Fundamental in hertz and relative partials.
    public var frequency: Double
    /// Ordered, unique harmonic ratios.
    public var harmonics: [Double]
    /// Maximum number of simultaneous field voices.
    public var maxVoices: Int
    /// Layer levels and macro controls in percent.
    public var volume, warmth, depth, movement, space, complexity, particles: Double
    /// Noise coloration, breath and independent source levels in percent.
    public var pinkNoise, brownNoise, breath, foundation, field, width, brightness, subbass: Double
    /// Envelope times in seconds.
    public var breathPeriodSeconds, evolutionSeconds, fadeInSeconds, fadeOutSeconds: Double
    /// Idle level as a fraction of active gain.
    public var adaptiveIdleGain: Double
    /// Optional modulation, safety and transport switches.
    public var schumannModulation, limiterEnabled, enabled, muted: Bool
    /// Legacy track and activity watcher settings.
    public var sound: String
    /// Legacy watcher thresholds preserved across edits.
    public var threshold, hysteresis, max_stale: Double
    /// Recorded nature loops layered over the soundscape, by name, in percent.
    public var ambience: [String: Double]?
    /// Switch to reactive mode on battery or in Low Power Mode. Absent means on.
    public var batterySaver: Bool?

    /// Bundled recorded loops, in display order.
    public static let ambiences = ["birds", "rain", "surf", "fire", "wind"]

    /// Identifiers of the bundled environments.
    public static let elements = ["earth", "water", "air", "fire", "space"]
    /// Creative octave references, independent of the element palette.
    public static let cosmic: [(String, Double)] = [
        ("Sun", 126.22), ("Mercury", 141.27), ("Venus", 221.23), ("Earth", 136.10),
        ("Moon", 210.42), ("Mars", 144.72), ("Jupiter", 183.58), ("Saturn", 147.85),
        ("Uranus", 207.36), ("Neptune", 211.44), ("Pluto", 140.25),
    ]

    /// Transpose a positive period by whole octaves into the requested range.
    public static func transpose(seconds: Double, into range: ClosedRange<Double>) -> Double? {
        guard seconds.isFinite, seconds > 0, range.lowerBound > 0,
            range.upperBound.isFinite
        else { return nil }
        let n = ceil(log2(seconds) + log2(range.lowerBound))
        let result = exp2(n - log2(seconds))
        return range.contains(result) ? result : nil
    }

    /// Report invalid inputs without silently overwriting a previous setting.
    public enum Failure: Error { case invalid, missingResource, unavailable, invalidName }

    /// Read a complete preset from the package bundle.
    public static func element(_ name: String) throws -> Self {
        guard elements.contains(name) else { throw Failure.invalid }
        let portable = ClauraPaths.resources?.appendingPathComponent("Presets/\(name).json")
        if let portable, FileManager.default.fileExists(atPath: portable.path) {
            return try JSONDecoder().decode(Self.self,from: Data(contentsOf: portable)).validated()
        }
        guard let url = Bundle.module.url(forResource: name, withExtension: "json") else {
            throw Failure.missingResource
        }
        return try JSONDecoder().decode(Self.self, from: Data(contentsOf: url)).validated()
    }

    /// Replace timbre while keeping the transport, seed and existing track.
    public func selecting(_ name: String) throws -> Self {
        var p = try Self.element(name)
        p.stopVoice = stopVoice
        p.stopLevel = stopLevel
        p.inputVoice = inputVoice
        p.inputLevel = inputLevel
        p.permissionVoice = permissionVoice
        p.permissionLevel = permissionLevel
        p.mode = mode
        p.engine = engine
        p.volume = volume
        p.seed = seed
        p.seedPinned = seedPinned
        p.sound = sound
        p.enabled = enabled
        p.muted = muted
        p.threshold = threshold
        p.hysteresis = hysteresis
        p.max_stale = max_stale
        p.ambience = ambience
        p.batterySaver = batterySaver
        return p
    }

    /// Bound the sampler and reject malformed or non-finite settings.
    public func validated() throws -> Self {
        let levels = [
            volume, warmth, depth, movement, space, complexity, particles, pinkNoise, brownNoise,
            breath, foundation, field, width, brightness, subbass,
        ]
        guard channels.count == MixChannel.families.count,
            channels.indices.allSatisfy({ channels[$0].valid(at: $0) }),
            AgentCue.allCases.allSatisfy({ kind in
                let cue = kind.settings(self)
                return Self.stopVoices.contains(cue.voice) && (0...100).contains(cue.level)
            }),
            Self.elements.contains(preset), ["mp3", "generative"].contains(engine),
            ["adaptive", "continuous", "reactive"].contains(mode),
            seed <= 9_007_199_254_740_991, (34...600).contains(frequency),
            levels.allSatisfy({ $0.isFinite && (0...100).contains($0) }),
            (2...6).contains(maxVoices), (8...16).contains(breathPeriodSeconds),
            (120...300).contains(evolutionSeconds), (0...1).contains(adaptiveIdleGain),
            (0.1...60).contains(fadeInSeconds), (0.1...60).contains(fadeOutSeconds),
            harmonics.count <= 10, harmonics.contains(1), Set(harmonics).count == harmonics.count,
            harmonics.filter({ $0 > 1 }).count >= 2,
            harmonics.allSatisfy({ [0.25, 0.5, 1, 1.5, 2, 2.5, 3, 4, 6, 8].contains($0) }),
            !sound.isEmpty, !sound.contains("/"), !sound.contains("\0"),
            (0...1000).contains(threshold), (1...600).contains(hysteresis),
            (1...86400).contains(max_stale),
            (ambience ?? [:]).allSatisfy({ Self.ambiences.contains($0.key) && $0.value.isFinite && (0...100).contains($0.value) })
        else { throw Failure.invalid }
        return self
    }

    /// Fill missing fields in old Claura files, preserving MP3 as the legacy default.
    public static func decode(_ data: Data) throws -> Self {
        guard var object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Failure.invalid
        }
        let base = try element(object["preset"] as? String ?? "earth")
        if object["engine"] == nil { object["engine"] = "mp3" }
        let encoded = try JSONEncoder().encode(base)
        guard var merged = try JSONSerialization.jsonObject(with: encoded) as? [String: Any] else {
            throw Failure.invalid
        }
        merged.merge(object) { _, b in b }
        return try JSONDecoder().decode(Self.self, from: JSONSerialization.data(withJSONObject: merged)).validated()
    }
}
