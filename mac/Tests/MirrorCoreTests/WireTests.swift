import Foundation
import Testing
@testable import MirrorCore

private func vectors() throws -> [(Bool, Data)] {
    let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../../fixtures/wire.txt")
    return try String(contentsOf: path, encoding: .utf8).split(separator: "\n")
        .filter { !$0.hasPrefix("#") }.map { row in
            let parts = row.split(separator: " ")
            var hex = parts[1]
            var data = Data()
            while !hex.isEmpty {
                data.append(try #require(UInt8(hex.prefix(2), radix: 16)))
                hex.removeFirst(2)
            }
            return (parts[0] == "ok", data)
        }
}

@Test func sharedExamplesAndFragmentation() throws {
    let rows = try vectors()
    #expect(rows.count >= 30)
    for (good, bytes) in rows {
        for cut in 0...bytes.count {
            var reader = FrameReader()
            do {
                let packets = try reader.feed(bytes.prefix(cut)) + reader.feed(bytes.dropFirst(cut))
                try reader.finish()
                #expect(good && packets.count == 1, "unexpected acceptance \(bytes.hex)")
                if let packet = packets.first { #expect(try packet.encoded() == bytes) }
            } catch {
                #expect(!good, "unexpected rejection \(bytes.hex) at \(cut)")
            }
        }
    }
}

@Test func coalescedFramesAndLimits() throws {
    var reader = FrameReader()
    let expected = [Packet(.ping), Packet(.end), Packet(.close)]
    let bytes = try expected.reduce(into: Data()) { $0.append(try $1.encoded()) }
    #expect(try reader.feed(bytes) == expected)
    #expect(throws: ProtocolError.self) {
        try Packet(.video, Data(count: Packet.limit)).encoded()
    }
    #expect(throws: ProtocolError.self) { try reader.feed(Data(count: 65537)) }
    let largest = Packet(.video, Data(repeating: 1, count: Packet.limit - 1))
    let encoded = try largest.encoded()
    var frames = [Packet]()
    for offset in stride(from: 0, to: encoded.count, by: 65536) {
        frames += try reader.feed(encoded.dropFirst(offset).prefix(65536))
    }
    #expect(frames == [largest])
    try reader.finish()
}
