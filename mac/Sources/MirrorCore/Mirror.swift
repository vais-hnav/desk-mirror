import AVFoundation
import Combine
import Foundation

package struct DisplayInfo: Equatable {
    package let generation: UInt32
    package let width: Int
    package let height: Int
    package let control: Bool
    package let audio: Bool
    package let isUltra: Bool

    init(_ body: Data) {
        generation = body.u32(0)
        width = Int(body.u32(4))
        height = Int(body.u32(8))
        control = body.byte(12) & 1 != 0
        audio = body.byte(12) & 2 != 0
        isUltra = body.byte(12) & 4 != 0
    }
}

@MainActor
package final class Mirror: ObservableObject {
    package var displayChanged: ((DisplayInfo?) -> Void)?
    @Published package private(set) var info: DisplayInfo? {
        didSet { if info != nil || oldValue != nil { displayChanged?(info) } }
    }
    @Published package private(set) var muted = false
    @Published package private(set) var encodedSize = CGSize.zero
    @Published package private(set) var notice: String?
    package private(set) var layer: AVSampleBufferDisplayLayer?
    private var parser = H264()
    private var sound: Playback?
    private var timer: Task<Void, Never>?
    private weak var host: MirrorHost?
    private var stopping = false
    private var receivedFrame = false

    package init(host: MirrorHost) {
        self.host = host
        host.onPacket = { [weak self] in self?.receive($0) }
        host.onDisconnect = { [weak self] in self?.reset(); self?.stopping = false; self?.notice = nil }
    }

    package func stop() {
        guard info != nil, !stopping else { return }
        stopping = true
        host?.send(Packet(.stop))
        reset()
    }

    package func toggleSound() {
        muted.toggle()
        if muted { sound?.close(); sound = nil }
    }

    package func input(_ action: InputAction, generation: UInt32) {
        guard let info, !stopping, layer?.isReadyForDisplay == true, host?.state == .connected,
              let packet = action.packet(for: info, generation: generation) else { return }
        host?.send(packet)
    }

    private func reset(replacing: Bool = false) {
        timer?.cancel()
        timer = nil
        layer?.sampleBufferRenderer.flush(removingDisplayedImage: true)
        layer = nil
        sound?.close()
        sound = nil
        parser = H264()
        receivedFrame = false
        encodedSize = .zero
        if !replacing { info = nil }
    }

    func receive(_ packet: Packet) {
        switch packet.kind {
        case .start:
            guard !stopping else { return }
            if info == nil { muted = false; notice = nil }
            reset(replacing: true)
            let display = AVSampleBufferDisplayLayer()
            display.videoGravity = .resizeAspect
            layer = display
            info = DisplayInfo(packet.body)
            timer = Task { [weak self] in
                try? await Task.sleep(for: .seconds(8))
                guard !Task.isCancelled, let self else { return }
                if !self.receivedFrame || !display.isReadyForDisplay || display.sampleBufferRenderer.status == .failed {
                    self.notice = "No video arrived. Start a new share on your phone."
                    self.stop()
                }
            }
        case .video:
            guard let layer, let info else { return }
            let renderer = layer.sampleBufferRenderer
            do {
                guard renderer.status != .failed else { throw VideoFailure.decoder }
                if !renderer.isReadyForMoreMediaData || renderer.requiresFlushToResumeDecoding {
                    renderer.flush()
                    parser.resync()
                }
                guard let frame = try parser.sample(from: packet.body) else { return }
                guard let format = CMSampleBufferGetFormatDescription(frame) else { throw VideoFailure.format }
                let size = CMVideoFormatDescriptionGetDimensions(format)
                let ratio = Double(size.width) / Double(size.height) * Double(info.height) / Double(info.width)
                guard abs(ratio - 1) < 0.035 else { throw VideoFailure.dimensions }
                let dimensions = CGSize(width: Int(size.width), height: Int(size.height))
                if encodedSize != dimensions { encodedSize = dimensions }
                renderer.enqueue(frame)
                receivedFrame = true
            } catch {
                notice = "This video couldn’t be displayed. Start a new share on your phone."
                stop()
            }
        case .audio:
            guard info?.audio == true, !muted else { return }
            if sound == nil { sound = Playback() }
            do { try sound?.play(packet.body) }
            catch { toggleSound(); notice = "Mac audio is unavailable. Video can continue." }
        case .notice:
            switch packet.body.byte(0) {
            case 1: notice = "Android couldn’t share playback audio."
            case 2: notice = "Android couldn’t apply that input. Check Accessibility and the selected field."
            case 3: notice = "Android stopped capture. Try sharing again."
            default: notice = "Choose the entire screen on your phone."
            }
        case .end: reset(); stopping = false
        default: break
        }
    }
}
