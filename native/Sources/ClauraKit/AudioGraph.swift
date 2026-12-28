import AVFoundation
import AudioToolbox

/// All source nodes feed one mixer and one device. No collection mutation occurs on a render thread.
final class AudioGraph {
    private final class Source {
        let core: RenderCore
        let node: AVAudioSourceNode
        var last: Atmosphere?
        var signature: UInt32 = 0
        var releaseAt: Double?

        init(format: AVAudioFormat) throws {
            let renderer = try RenderCore(rate: format.sampleRate)
            core = renderer
            node = AVAudioSourceNode(format: format) { [renderer] _, _, frames, buffers in
                let list = UnsafeMutableAudioBufferListPointer(buffers)
                guard list.count == 2, let l = list[0].mData, let r = list[1].mData else {
                    return kAudio_ParamError
                }
                renderer.render(l.assumingMemoryBound(to: Float.self), r.assumingMemoryBound(to: Float.self), Int(frames))
                return noErr
            }
        }

        func apply(_ config: Atmosphere, mask: UInt32) throws {
            guard config != last || mask != signature else { return }
            if try core.update(config, mask: mask) {
                last = config
                signature = mask
            }
        }
    }

    private let engine: AVAudioEngine
    private let format: AVAudioFormat
    private var sources: [String: Source] = [:]

    init(engine: AVAudioEngine = AVAudioEngine()) throws {
        self.engine = engine
        let rate = engine.isInManualRenderingMode
            ? engine.manualRenderingFormat.sampleRate
            : engine.outputNode.inputFormat(forBus: 0).sampleRate
        guard let stereo = AVAudioFormat(standardFormatWithSampleRate: (16000...192000).contains(rate) ? rate : 48000, channels: 2)
        else { throw Atmosphere.Failure.unavailable }
        format = stereo
        if Trace.enabled && !engine.isInManualRenderingMode {
            // Output level per buffer, to spot dropouts.
            let capture = Trace.path.flatMap { path in
                try? AVAudioFile(forWriting: URL(fileURLWithPath: path + ".wav"),
                                 settings: engine.mainMixerNode.outputFormat(forBus: 0).settings)
            }
            engine.mainMixerNode.installTap(onBus: 0, bufferSize: 2048, format: nil) { buffer, _ in
                // At most ten minutes of audio, so a forgotten trace cannot fill the disk.
                if let capture, capture.length < Int64(capture.processingFormat.sampleRate * 600) {
                    try? capture.write(from: buffer)
                }
                guard let data = buffer.floatChannelData else { return }
                let n = Int(buffer.frameLength)
                var sum: Float = 0
                for i in 0..<n { sum += data[0][i] * data[0][i] }
                Trace.write(String(format: "out rms=%.5f", n > 0 ? (sum / Float(n)).squareRoot() : 0))
            }
        }
    }

    var running: Bool {
        engine.isRunning && engine.outputNode.inputFormat(forBus: 0).sampleRate == format.sampleRate
    }

    var isEmpty: Bool { sources.isEmpty }

    func apply(_ frames: [String: SessionRouter.Output], at now: Double) throws {
        for id in Array(sources.keys) where frames[id] == nil {
            guard let source = sources[id] else { continue }
            // A source that never received parameters has nothing to fade: release it now.
            guard var last = source.last else {
                engine.detach(source.node)
                sources[id] = nil
                continue
            }
            if let deadline = source.releaseAt {
                if now >= deadline {
                    engine.detach(source.node)
                    sources[id] = nil
                }
            } else {
                last.volume = 0
                try source.apply(last, mask: 0)
                if source.last?.volume == 0 { source.releaseAt = now + last.fadeOutSeconds + 0.4 }
            }
        }
        for (id, frame) in frames {
            if sources[id] == nil {
                let source = try Source(format: format)
                engine.attach(source.node)
                engine.connect(source.node, to: engine.mainMixerNode, format: format)
                sources[id] = source
            }
            sources[id]?.releaseAt = nil
            try sources[id]?.apply(frame.config, mask: frame.mask)
        }
        if !sources.isEmpty && !engine.isRunning {
            engine.prepare()
            try engine.start()
        }
    }

    deinit { engine.stop() }
}
