import AVFoundation
import Foundation
import Testing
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
