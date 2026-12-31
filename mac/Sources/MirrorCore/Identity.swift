import CryptoKit
import Foundation
import Security

enum IdentityFailure: Error { case keychain(OSStatus), generation, invalid }

struct HostIdentity: Codable, Sendable {
    let certificate: Data
    private let privateKey: Data
    var credentialHash: Data?
    var pin: Data { Data(SHA256.hash(data: certificate)) }

    // The system tool creates a self-signed leaf. All key material travels
    // through pipes, never through an argument, a temporary file or stderr.
    static func generate() throws -> Self {
        let pem = try openssl(["genrsa", "2048"])
        let der = try openssl(["rsa", "-outform", "DER"], input: pem)
        let cert = try openssl(["req", "-new", "-x509", "-sha256", "-key", "/dev/stdin",
                                "-subj", "/CN=DeskMirror", "-days", "3650", "-outform", "DER"], input: pem)
        let result = HostIdentity(certificate: cert, privateKey: der)
        _ = try result.identity()
        return result
    }

    private static func openssl(_ args: [String], input: Data = Data()) throws -> Data {
        let process = Process(), source = Pipe(), sink = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/openssl")
        process.arguments = args
        process.environment = ["PATH": "/usr/bin:/bin"]
        process.standardInput = source
        process.standardOutput = sink
        process.standardError = FileHandle.nullDevice
        try process.run()
        try source.fileHandleForWriting.write(contentsOf: input)
        try source.fileHandleForWriting.close()
        let bytes = sink.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0, !bytes.isEmpty else { throw IdentityFailure.generation }
        return bytes
    }

    func identity() throws -> sec_identity_t {
        let attributes: [CFString: Any] = [kSecAttrKeyType: kSecAttrKeyTypeRSA,
                                            kSecAttrKeyClass: kSecAttrKeyClassPrivate]
        guard let cert = SecCertificateCreateWithData(nil, certificate as CFData),
              let key = SecKeyCreateWithData(privateKey as CFData, attributes as CFDictionary, nil),
              let pair = SecIdentityCreate(nil, cert, key), let identity = sec_identity_create(pair)
        else { throw IdentityFailure.invalid }
        return identity
    }

    private static var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "io.github.vaishnav.deskmirror",
         kSecAttrAccount: "Local Mac identity v1"]
    }

    static func loadOrCreate() throws -> Self {
        var request = query
        request[kSecReturnData] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound {
            let new = try generate()
            var fields = query
            fields[kSecValueData] = try JSONEncoder().encode(new)
            fields[kSecAttrLabel] = "DeskMirror local pairing"
            let result = SecItemAdd(fields as CFDictionary, nil)
            guard result == errSecSuccess else { throw IdentityFailure.keychain(result) }
            return new
        }
        guard status == errSecSuccess, let bytes = item as? Data else {
            throw IdentityFailure.keychain(status)
        }
        return try JSONDecoder().decode(Self.self, from: bytes)
    }

    func save() throws {
        let update = [kSecValueData: try JSONEncoder().encode(self)] as CFDictionary
        let result = SecItemUpdate(Self.query as CFDictionary, update)
        guard result == errSecSuccess else { throw IdentityFailure.keychain(result) }
    }
}

func randomBytes(_ length: Int) -> Data {
    var rng = SystemRandomNumberGenerator()
    return Data((0..<length).map { _ in UInt8.random(in: .min ... .max, using: &rng) })
}
