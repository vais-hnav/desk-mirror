import AppKit
import AVFoundation
import CoreImage
import Foundation
import Testing
import VideoToolbox
@testable import MirrorCore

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

func twoColors(width: Int = 320, height: Int = 240) throws -> Data {
    var pixel: CVPixelBuffer?
    try check(CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &pixel))
    let buffer = try #require(pixel)
    try check(CVPixelBufferLockBaseAddress(buffer, []))
    let base = try #require(CVPixelBufferGetBaseAddress(buffer))
    for y in 0..<height {
        let row = base.advanced(by: CVPixelBufferGetBytesPerRow(buffer) * y).assumingMemoryBound(to: UInt32.self)
        for x in 0..<width { row[x] = x < width / 2 ? 0xffff0000 : 0xff0000ff }
    }
    CVPixelBufferUnlockBaseAddress(buffer, [])
    var session: VTCompressionSession?
    try check(VTCompressionSessionCreate(allocator: nil, width: Int32(width), height: Int32(height),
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
