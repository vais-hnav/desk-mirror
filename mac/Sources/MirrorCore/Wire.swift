import Foundation

/// A frame's unsigned length includes its type byte, but not the length itself.
package enum Kind: UInt8, Sendable {
    case qr = 1, match, resume, confirm, paired, ready, refused, ping, pong, forget, close
    case start = 16, video, audio, end, stop, notice
    case gesture = 32, key, text
}

package enum ProtocolError: Error { case invalidFrame }

package struct Packet: Equatable, Sendable {
    package static let limit = 4 * 1024 * 1024
    package let kind: Kind
    package let body: Data

    package init(_ kind: Kind, _ body: Data = Data()) {
        self.kind = kind
        self.body = body
    }

    package func encoded() throws -> Data {
        try validate()
        var bytes = Data()
        bytes.put(UInt32(body.count + 1))
        bytes.append(kind.rawValue)
        bytes.append(body)
        return bytes
    }

    fileprivate func validate() throws {
        let n = body.count
        let valid: Bool
        switch kind {
        case .qr, .paired:
            valid = n == 32
        case .resume:
            valid = n == 48
        case .ready:
            valid = n == 16
        case .match, .confirm, .refused, .ping, .pong, .forget, .close, .end, .stop:
            valid = n == 0
        case .start:
            valid = n == 13 && body.u32(0) > 0 && (1...8192).contains(body.u32(4))
                && (1...8192).contains(body.u32(8)) && body.byte(12) <= 3
        case .video:
            valid = (1..<Self.limit).contains(n)
        case .audio:
            valid = (4...8192).contains(n) && n.isMultiple(of: 4)
        case .notice:
            valid = n == 1 && (1...4).contains(body.byte(0))
        case .gesture:
            valid = n == 14 && body.u32(0) > 0 && (1...1500).contains(body.u16(12))
        case .key:
            valid = n == 5 && body.u32(0) > 0 && (1...9).contains(body.byte(4))
        case .text:
            valid = (5...4100).contains(n) && body.u32(0) > 0
                && String(data: body.dropFirst(4), encoding: .utf8) != nil
        }
        guard valid else { throw ProtocolError.invalidFrame }
    }
}

package struct FrameReader {
    private var buffer = Data()
    package init() {}

    /// Callers cap each network read at 64 KiB. An incomplete frame may span many reads.
    package mutating func feed(_ chunk: Data) throws -> [Packet] {
        guard chunk.count <= 65536 else { throw ProtocolError.invalidFrame }
        buffer.append(chunk)
        var output: [Packet] = []
        while buffer.count >= 4 {
            let count = Int(buffer.u32(0))
            guard (1...Packet.limit).contains(count) else { throw ProtocolError.invalidFrame }
            guard buffer.count >= count + 4 else { break }
            guard let kind = Kind(rawValue: buffer.byte(4)) else { throw ProtocolError.invalidFrame }
            let packet = Packet(kind, Data(buffer.dropFirst(5).prefix(count - 1)))
            try packet.validate()
            output.append(packet)
            buffer.removeFirst(count + 4)
        }
        return output
    }

    package func finish() throws {
        guard buffer.isEmpty else { throw ProtocolError.invalidFrame }
    }
}

extension Data {
    package func byte(_ offset: Int) -> UInt8 { self[startIndex + offset] }
    package func u16(_ offset: Int) -> UInt16 {
        UInt16(byte(offset)) << 8 | UInt16(byte(offset + 1))
    }
    package func u32(_ offset: Int) -> UInt32 {
        UInt32(u16(offset)) << 16 | UInt32(u16(offset + 2))
    }
    package mutating func put<N: FixedWidthInteger>(_ number: N) {
        Swift.withUnsafeBytes(of: number.bigEndian) { append(contentsOf: $0) }
    }
    package var hex: String { map { String(format: "%02x", $0) }.joined() }
}
