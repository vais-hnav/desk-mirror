import Darwin
import Foundation
import Network

enum LocalNetwork {
    static func availableAddresses() -> [String] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let head else { return [] }
        defer { freeifaddrs(head) }
        var entries: [(String, String)] = []
        var cursor: UnsafeMutablePointer<ifaddrs>? = head
        while let ptr = cursor {
            let interface = ptr.pointee
            cursor = interface.ifa_next
            guard let address = interface.ifa_addr, address.pointee.sa_family == AF_INET,
                  interface.ifa_flags & UInt32(IFF_UP) != 0 else { continue }
            let name = String(cString: interface.ifa_name)
            guard name.hasPrefix("en") || name.hasPrefix("bridge") else { continue }
            var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &buffer,
                              socklen_t(buffer.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let host = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            if let ip = IPv4Address(host), isPrivate(ip.rawValue) { entries.append((name, host)) }
        }
        return entries.sorted { $0.0 < $1.0 }.map(\.1)
    }

    static func isPrivate(_ ip: Data) -> Bool {
        guard ip.count == 4 else { return false }
        let a = ip.byte(0), b = ip.byte(1)
        return a == 10 || (a == 172 && (16...31).contains(b)) || (a == 192 && b == 168)
            || (a == 169 && b == 254)
    }

    static func accepts(_ endpoint: NWEndpoint) -> Bool {
        guard case let .hostPort(host, _) = endpoint else { return false }
        switch host {
        case .ipv4(let ip): return isPrivate(ip.rawValue)
        case .ipv6(let ip):
            let data = ip.rawValue
            return data.prefix(12) == Data(repeating: 0, count: 10) + Data([255, 255])
                && isPrivate(Data(data.suffix(4)))
        default: return false
        }
    }
}
