import AppKit
import AVFoundation
import CoreImage
import Foundation
import Testing
import VideoToolbox
@testable import MirrorCore

@Test func annexBDelimitersAndInvalidInput() throws {
    let stream = Data([0,0,0,1, 0x67,10,2,3, 0,0,1, 0x68,4,0,0,3,1])
    #expect(try H264.units(in: stream) == [Data([0x67,10,2,3]), Data([0x68,4,0,0,3,1])])
    for malformed in [Data(), Data([1,2,3]), Data([0,0,1]), Data([3,0,0,1,4]),
                      Data([0,0,1,0,0,1,9]), Data(repeating: 0, count: 65536)] {
        #expect(throws: VideoFailure.self) { try H264.units(in: malformed) }
    }
    var parser = H264()
    #expect(try parser.sample(from: Data([0,0,1,0x41,0x11])) == nil)
    #expect(throws: VideoFailure.self) { try parser.sample(from: Data([0,0,1,0x65,0x11])) }
}

@Test func stereoPCMReference() throws {
    // Left channel minimum and zero. Right channel maximum and half scale.
    let bytes = Data([0x00,0x80,0xff,0x7f, 0,0,0,0x40])
    let pcm = try #require(PCM.decode(bytes))
    let channels = try #require(pcm.floatChannelData)
    #expect(pcm.frameLength == 2)
    #expect(channels[0][0] == -1)
    #expect(channels[0][1] == 0)
    #expect(channels[1][0] == 32767.0 / 32768.0)
    #expect(channels[1][1] == 0.5)
    #expect(PCM.decode(Data([0,1,2])) == nil)
    #expect(PCM.decode(Data(count: 8196)) == nil)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["DESKMIRROR_MEDIA"] == "1"))
@MainActor func offlineAudioSignal() throws {
    let engine = AVAudioEngine(), playback = Playback(engine: engine)
    let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2))
    try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 960)
    defer { playback.close() }
    let pcm = Data(Array(repeating: [UInt8(0),64,0,192], count: 960).joined())
    try playback.play(pcm)
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 960))
    let result = try engine.renderOffline(960, to: buffer)
    let samples = try #require(buffer.floatChannelData)
    #expect(result == .success)
    try #require(buffer.frameLength == 960)
    #expect(abs(samples[0][480] - 0.5) < 0.001)
    #expect(abs(samples[1][480] + 0.5) < 0.001)
}

@MainActor @Test func teardownDropsLateFramesAndSound() {
    let host = MirrorHost(), data = Data([0,0,0,1, 0,0,2,208, 0,0,6,24, 3])
    let mirror = Mirror(host: host)
    mirror.receive(Packet(.start, data))
    #expect(mirror.info?.width == 720)
    #expect(mirror.info?.height == 1560)
    #expect(mirror.info?.control == true)
    #expect(mirror.info?.audio == true)
    mirror.receive(Packet(.end))
    mirror.receive(Packet(.video, Data([1,2,3])))
    mirror.receive(Packet(.audio, Data([1,2,3,4])))
    #expect(mirror.layer == nil)
    #expect(mirror.notice == nil)
    mirror.receive(Packet(.start, data))
    mirror.receive(Packet(.video, Data([1,2,3])))
    #expect(mirror.layer == nil)
    mirror.receive(Packet(.start, data))
    host.shutdown()
    #expect(mirror.info == nil)
}

private struct CodecError: Error { let result: OSStatus }
private func check(_ result: OSStatus) throws {
    guard result == noErr else { throw CodecError(result: result) }
}

// VideoToolbox invokes the encoder on a background queue. Only the result
// crosses the callback boundary, after CompleteFrames returns.
private final class EncodedFrame: @unchecked Sendable {
    private let lock = NSLock()
    private var frame: CMSampleBuffer?
    func store(_ sample: CMSampleBuffer?) { lock.withLock { frame = sample } }
    func load() -> CMSampleBuffer? { lock.withLock { frame } }
}

private func twoColors() throws -> Data {
    var pixel: CVPixelBuffer?
    try check(CVPixelBufferCreate(nil, 320, 240, kCVPixelFormatType_32BGRA, nil, &pixel))
    let buffer = try #require(pixel)
    try check(CVPixelBufferLockBaseAddress(buffer, []))
    let base = try #require(CVPixelBufferGetBaseAddress(buffer))
    for y in 0..<240 {
        let row = base.advanced(by: CVPixelBufferGetBytesPerRow(buffer) * y).assumingMemoryBound(to: UInt32.self)
        for x in 0..<320 { row[x] = x < 160 ? 0xffff0000 : 0xff0000ff }
    }
    CVPixelBufferUnlockBaseAddress(buffer, [])
    var session: VTCompressionSession?
    try check(VTCompressionSessionCreate(allocator: nil, width: 320, height: 240,
        codecType: kCMVideoCodecType_H264, encoderSpecification: nil, imageBufferAttributes: nil,
        compressedDataAllocator: nil, outputCallback: nil, refcon: nil, compressionSessionOut: &session))
    let encoder = try #require(session)
    defer { VTCompressionSessionInvalidate(encoder) }
    let encoded = EncodedFrame()
    try check(VTCompressionSessionEncodeFrame(encoder, imageBuffer: buffer, presentationTimeStamp: .zero,
        duration: CMTime(value: 1, timescale: 30), frameProperties: nil, infoFlagsOut: nil) { _, _, sample in
            encoded.store(sample)
        })
    try check(VTCompressionSessionCompleteFrames(encoder, untilPresentationTimeStamp: .invalid))
    let frame = try #require(encoded.load())
    let format = try #require(CMSampleBufferGetFormatDescription(frame))
    let block = try #require(CMSampleBufferGetDataBuffer(frame))
    var annex = Data()
    for i in 0...1 {
        var pointer: UnsafePointer<UInt8>?
        var length = 0
        try check(CMVideoFormatDescriptionGetH264ParameterSetAtIndex(format, parameterSetIndex: i,
            parameterSetPointerOut: &pointer, parameterSetSizeOut: &length, parameterSetCountOut: nil,
            nalUnitHeaderLengthOut: nil))
        annex.append(contentsOf: [0,0,0,1])
        annex.append(try #require(pointer), count: length)
    }
    var bytes = [UInt8](repeating: 0, count: CMBlockBufferGetDataLength(block))
    try check(CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: bytes.count, destination: &bytes))
    var i = 0
    while i + 4 <= bytes.count {
        let count = bytes[i..<(i+4)].reduce(0) { $0 * 256 + Int($1) }
        i += 4
        try #require(count > 0 && i + count <= bytes.count)
        annex.append(contentsOf: [0,0,1])
        annex.append(contentsOf: bytes[i..<(i+count)])
        i += count
    }
    return annex
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["DESKMIRROR_MEDIA"] == "1"))
@MainActor func colorRoundTrip() async throws {
    let annex = try twoColors()
    let host = MirrorHost(), mirror = Mirror(host: host)
    mirror.receive(Packet(.start, Data([0,0,0,1, 0,0,1,64, 0,0,0,240, 0])))
    let display = try #require(mirror.layer)
    _ = NSApplication.shared
    let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 320, height: 240),
                          styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let view = try #require(window.contentView)
    view.wantsLayer = true
    display.frame = view.bounds
    view.layer?.addSublayer(display)
    window.orderFrontRegardless()
    CATransaction.flush()
    mirror.receive(Packet(.video, annex))
    let renderer = try #require(mirror.layer?.sampleBufferRenderer)
    let deadline = ContinuousClock.now + .seconds(3)
    var pixel = renderer.displayedPixelBuffer()
    while pixel == nil && ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(20))
        pixel = renderer.displayedPixelBuffer()
    }
    if pixel == nil {
        print("Renderer status", renderer.status.rawValue, "ready", display.isReadyForDisplay,
              "format size", display.bounds, "error", renderer.error?.localizedDescription ?? "none")
    }
    let buffer = try #require(pixel, "No decoded picture")
    #expect(display.isReadyForDisplay)
    #expect(CVPixelBufferGetWidth(buffer) == 320)
    #expect(CVPixelBufferGetHeight(buffer) == 240)
    let image = CIImage(cvPixelBuffer: buffer)
    let context = CIContext(options: [.useSoftwareRenderer: true])
    for x in [80, 240] {
        var rgba = [UInt8](repeating: 0, count: 4)
        context.render(image, toBitmap: &rgba, rowBytes: 4,
                       bounds: CGRect(x: x, y: 120, width: 1, height: 1),
                       format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        #expect(rgba[x == 80 ? 0 : 2] > 200)
        #expect(rgba[x == 80 ? 2 : 0] < 60)
        #expect(rgba[1] < 60)
    }
    mirror.receive(Packet(.end))
    #expect(mirror.info == nil)
}
