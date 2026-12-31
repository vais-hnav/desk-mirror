import CoreMedia
import Foundation

enum VideoFailure: Error { case malformed, dimensions, format, sample, decoder }

/// One MediaCodec buffer contains codec configuration or one complete access
/// unit. Core Media expects lengths instead of Annex B start codes.
struct H264 {
    private var sequence: Data?
    private var picture: Data?
    private var format: CMVideoFormatDescription?
    private(set) var waitingForKey = true

    static func units(in data: Data) throws -> [Data] {
        try data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> [Data] in
            var ranges = [Range<Int>]()
            var zeros = 0
            var start: Int?
            for i in bytes.indices {
                let b = bytes[i]
                if b == 0 { zeros += 1; continue }
                if b == 1, zeros >= 2 {
                    if let start {
                        guard start < i - zeros, ranges.count < 128 else { throw VideoFailure.malformed }
                        ranges.append(start..<(i - zeros))
                    } else if i != zeros { throw VideoFailure.malformed }
                    start = i + 1
                }
                zeros = 0
            }
            guard let start, start < bytes.count - zeros, ranges.count < 128 else {
                throw VideoFailure.malformed
            }
            ranges.append(start..<(bytes.count - zeros))
            return ranges.map { Data(bytes[$0]) }
        }
    }

    mutating func resync() { waitingForKey = true }

    mutating func sample(from data: Data) throws -> CMSampleBuffer? {
        var accessUnit = Data()
        var sync = false, slices = false
        for unit in try Self.units(in: data) {
            let header = unit.byte(0)
            guard header & 0x80 == 0 else { throw VideoFailure.malformed }
            switch header & 0x1f {
            case 7:
                guard (4...65535).contains(unit.count) else { throw VideoFailure.malformed }
                if sequence != unit { sequence = unit; format = nil; resync() }
            case 8:
                guard (2...65535).contains(unit.count) else { throw VideoFailure.malformed }
                if picture != unit { picture = unit; format = nil; resync() }
            case 1, 5, 6:
                if header & 0x1f == 5 { sync = true }
                if header & 0x1f != 6 { slices = true }
                accessUnit.put(UInt32(unit.count))
                accessUnit.append(unit)
            case 9...12: continue // delimiters, end markers, or filler
            default: throw VideoFailure.malformed
            }
        }
        guard slices, sync || !waitingForKey else { return nil }
        if format == nil {
            guard let sequence, let picture else { throw VideoFailure.format }
            format = try Self.description(sequence: sequence, picture: picture)
        }
        guard let format else { throw VideoFailure.format }
        let result = try Self.wrap(accessUnit, format: format)
        waitingForKey = false
        return result
    }

    private static func description(sequence: Data, picture: Data) throws -> CMVideoFormatDescription {
        var value: CMFormatDescription?
        let status = sequence.withUnsafeBytes { sps in
            picture.withUnsafeBytes { pps in
                let pointers = [sps.bindMemory(to: UInt8.self).baseAddress!,
                                pps.bindMemory(to: UInt8.self).baseAddress!]
                return CMVideoFormatDescriptionCreateFromH264ParameterSets(
                    allocator: kCFAllocatorDefault, parameterSetCount: 2, parameterSetPointers: pointers,
                    parameterSetSizes: [sps.count, pps.count], nalUnitHeaderLength: 4, formatDescriptionOut: &value)
            }
        }
        guard status == noErr, let value else { throw VideoFailure.format }
        let size = CMVideoFormatDescriptionGetDimensions(value)
        guard (1...2048).contains(size.width), (1...2048).contains(size.height) else {
            throw VideoFailure.dimensions
        }
        return value
    }

    private static func wrap(_ data: Data, format: CMFormatDescription) throws -> CMSampleBuffer {
        var block: CMBlockBuffer?
        let n = data.count
        guard CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil,
                blockLength: n, blockAllocator: kCFAllocatorDefault, customBlockSource: nil,
                offsetToData: 0, dataLength: n, flags: 0, blockBufferOut: &block) == noErr, let block
        else { throw VideoFailure.sample }
        let status = data.withUnsafeBytes {
            CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block,
                                          offsetIntoDestination: 0, dataLength: n)
        }
        guard status == noErr else { throw VideoFailure.sample }
        var timing = CMSampleTimingInfo(duration: .invalid,
            presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        guard CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: format,
            sampleCount: 1, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 1,
            sampleSizeArray: [n], sampleBufferOut: &sample) == noErr, let sample,
            let array = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true)
        else { throw VideoFailure.sample }
        let attributes = unsafeBitCast(CFArrayGetValueAtIndex(array, 0), to: CFMutableDictionary.self)
        CFDictionarySetValue(attributes, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                             Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        return sample
    }
}
