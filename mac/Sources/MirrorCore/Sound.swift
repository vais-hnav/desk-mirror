import AVFAudio
import Foundation

enum PCM {
    static func decode(_ data: Data) -> AVAudioPCMBuffer? {
        guard data.count > 0, data.count <= 8192, data.count.isMultiple(of: 4),
              let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2),
              let samples = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(data.count / 4)),
              let channels = samples.floatChannelData else { return nil }
        samples.frameLength = samples.frameCapacity
        data.withUnsafeBytes { bytes in
            for i in 0..<Int(samples.frameLength) {
                for channel in 0..<2 {
                    let sample = bytes.loadUnaligned(fromByteOffset: 4 * i + 2 * channel, as: Int16.self)
                    channels[channel][i] = Float(Int16(littleEndian: sample)) / 32768
                }
            }
        }
        return samples
    }
}

@MainActor
final class Playback {
    private let engine: AVAudioEngine
    private let player = AVAudioPlayerNode()
    private var queued = 0
    private var started = false

    init(engine: AVAudioEngine = AVAudioEngine()) { self.engine = engine }

    func play(_ data: Data) throws {
        guard let pcm = PCM.decode(data) else { throw ProtocolError.invalidFrame }
        if !started {
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: pcm.format)
            try engine.start()
            player.play()
            started = true
        }
        // Keep the Mac close to live playback. Never build seconds of latency.
        let frames = Int(pcm.frameLength)
        guard queued + frames <= 9600 else { return }
        queued += frames
        player.scheduleBuffer(pcm, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in
                if let self { self.queued = max(0, self.queued - frames) }
            }
        }
    }

    func close() {
        player.stop()
        engine.stop()
    }
}
