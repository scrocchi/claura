import AVFoundation
import ClauraTransport

/// Recorded nature loops layered on each audible source. One looping player
/// per source and loop; levels follow the source's gated volume.
final class AmbiencePlayer {
    private var voices: [String: AVAudioPlayer] = [:]
    private var fading: [String: (player: AVAudioPlayer, until: Double)] = [:]

    var running: Bool { !voices.isEmpty || !fading.isEmpty }

    static func url(_ name: String) -> URL? {
        guard Atmosphere.ambiences.contains(name) else { return nil }
        if let packaged = ClauraPaths.resources?.appendingPathComponent("Ambiences/\(name).wav"),
           FileManager.default.fileExists(atPath: packaged.path) { return packaged }
        return Bundle.module.url(forResource: name, withExtension: "wav", subdirectory: "Ambiences")
    }

    /// `levels` maps a source key to its loops and their linear gain.
    func apply(_ levels: [String: [String: Float]], at now: Double) {
        var wanted: [String: Float] = [:]
        for (source, loops) in levels {
            for (name, gain) in loops where gain > 0.0005 { wanted[source + "|" + name] = gain }
        }
        for (key, player) in voices where wanted[key] == nil {
            player.setVolume(0, fadeDuration: 0.6)
            fading[key + "#" + String(now)] = (player, now + 0.7)
            voices[key] = nil
        }
        for (key, entry) in fading where now >= entry.until {
            Trace.write("ambience stop \(key)")
            entry.player.stop()
            fading[key] = nil
        }
        for (key, gain) in wanted {
            if let player = voices[key] {
                if abs(player.volume - gain) > 0.002 { player.setVolume(gain, fadeDuration: 0.3) }
                continue
            }
            let name = String(key.split(separator: "|").last ?? "")
            guard let url = Self.url(name), let player = try? AVAudioPlayer(contentsOf: url) else { continue }
            player.numberOfLoops = -1
            player.volume = 0
            // Different sources start at different points so copies do not phase.
            let hash = key.utf8.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 }
            player.currentTime = player.duration * Double(hash % 1000) / 1000
            player.pan = (Float(hash % 200) / 200 - 0.5) * 0.6
            guard player.play() else { continue }
            Trace.write("ambience start \(key) at \(String(format: "%.2f", player.currentTime))s gain \(gain)")
            player.setVolume(gain, fadeDuration: 0.8)
            voices[key] = player
        }
    }
}
