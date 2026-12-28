import AVFoundation
import Accelerate

/// Render through the same frame kernel without opening an audio device.
public struct OfflineRenderer {
    /// Create a stateless exporter.
    public init() {}

    /// Write a 24-bit stereo WAV and return the maximum absolute sample.
    public func write(_ config: Atmosphere, seconds: Double, to url: URL, rate: Double = 48000) throws -> Float {
        try render(config, seconds: seconds, to: url, rate: rate, mask: 0)
    }

    /// Export a single tuned notification through the live synthesis kernel.
    public func writeCue(_ voice: String, frequency: Double, to url: URL) throws -> Float {
        var p = try Atmosphere.element("earth")
        p.stopVoice = voice
        p.frequency = frequency
        p.volume = 45
        p.stopLevel = 65
        p.foundation = 0
        p.depth = 0
        p.field = 0
        p.pinkNoise = 0
        p.brownNoise = 0
        p.particles = 0
        p.fadeInSeconds = 0.1
        p.fadeOutSeconds = 0.35
        for index in p.channels.indices { p.channels[index].muted = true }
        return try render(p, seconds: 3.6, to: url, rate: 48000, mask: 1 << 16)
    }

    private func render(_ config: Atmosphere, seconds: Double, to url: URL, rate: Double, mask: UInt32) throws -> Float {
        guard seconds.isFinite, (0.4...7200).contains(seconds), url.pathExtension.lowercased() == "wav",
            !FileManager.default.fileExists(atPath: url.path)
        else { throw Atmosphere.Failure.invalid }
        let core = try RenderCore(rate: rate)
        var options = config
        options.fadeInSeconds = min(config.fadeInSeconds, seconds / 3)
        options.fadeOutSeconds = min(config.fadeOutSeconds, seconds / 3)
        options.fadeInSeconds = max(0.1, options.fadeInSeconds)
        options.fadeOutSeconds = max(0.1, options.fadeOutSeconds)
        _ = try core.update(options, mask: mask)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 24, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
        ]
        let file = try AVAudioFile(forWriting: url, settings: settings)
        guard let block = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 1024),
            let channels = block.floatChannelData
        else { throw Atmosphere.Failure.unavailable }
        var remaining = Int((seconds * rate).rounded())
        let tail = Int(options.fadeOutSeconds * rate) + 128
        var peak: Float = 0
        while remaining > 0 {
            if remaining <= tail && options.volume != 0 {
                options.volume = 0
                _ = try core.update(options, mask: mask)
            }
            let n = min(1024, remaining > tail ? remaining - tail : remaining)
            block.frameLength = AVAudioFrameCount(n)
            core.render(channels[0], channels[1], n)
            for i in 0..<2 {
                var level: Float = 0
                vDSP_maxmgv(channels[i], 1, &level, vDSP_Length(n))
                peak = max(peak, level)
            }
            try file.write(from: block)
            remaining -= n
        }
        return peak
    }
}
