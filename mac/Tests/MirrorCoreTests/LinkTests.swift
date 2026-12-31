import Foundation
import Testing
@testable import MirrorCore

@Test(.enabled(if: ProcessInfo.processInfo.environment["DESKMIRROR_PROBE"] != nil))
@MainActor func javaLink() async throws {
    let identity = try await Task.detached { try HostIdentity.generate() }.value
    let host = MirrorHost()
    try host.listen(with: identity, loopback: true)
    defer { host.shutdown() }
    let deadline = ContinuousClock.now + .seconds(5)
    while host.invitation == nil, ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(20))
    }
    let invite = try #require(host.invitation)
    let classes = try #require(ProcessInfo.processInfo.environment["DESKMIRROR_PROBE"])
    let task = Process(), pipe = Pipe()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    task.arguments = ["java", "-cp", classes, "io.github.vaishnav.deskmirror.TLSProbe"]
    task.standardInput = pipe
    try task.run()
    try pipe.fileHandleForWriting.write(contentsOf: Data((invite + "\n").utf8))
    try pipe.fileHandleForWriting.close()
    let end = ContinuousClock.now + .seconds(30)
    while task.isRunning, ContinuousClock.now < end {
        try await Task.sleep(for: .milliseconds(30))
    }
    guard !task.isRunning else { task.terminate(); Issue.record("Probe timed out"); return }
    #expect(task.terminationStatus == 0)
    #expect(host.state == .waiting)
    #expect(!host.paired)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["DESKMIRROR_PROBE"] != nil))
@MainActor func compareUsingSystemTLSClient() async throws {
    let identity = try await Task.detached { try HostIdentity.generate() }.value
    let host = MirrorHost()
    try host.listen(with: identity, loopback: true)
    defer { host.shutdown() }
    let deadline = ContinuousClock.now + .seconds(5)
    while host.port == nil, ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(20))
    }
    let port = try #require(host.port)
    let task = Process(), input = Pipe(), output = Pipe()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/openssl")
    task.arguments = ["s_client", "-connect", "127.0.0.1:\(port)", "-tls1_3",
                      "-keymatexport", "EXPORTER-DeskMirror-v1", "-keymatexportlen", "4"]
    task.standardInput = input
    task.standardOutput = output
    task.standardError = FileHandle.nullDevice
    try task.run()
    defer { if task.isRunning { task.terminate() } }
    try input.fileHandleForWriting.write(contentsOf: Data([0, 0, 0, 1, 2]))
    let end = ContinuousClock.now + .seconds(5)
    while host.state == .waiting, ContinuousClock.now < end {
        try await Task.sleep(for: .milliseconds(20))
    }
    guard case .comparing(let code) = host.state else {
        Issue.record("Mac did not offer to compare codes")
        return
    }
    host.decline()
    try input.fileHandleForWriting.close()
    while task.isRunning, ContinuousClock.now < end {
        try await Task.sleep(for: .milliseconds(20))
    }
    guard !task.isRunning else { Issue.record("TLS client did not exit"); return }
    let bytes = output.fileHandleForReading.readDataToEndOfFile()
    let transcript = String(decoding: bytes, as: UTF8.self)
    let match = transcript.uppercased().contains("KEYING MATERIAL: " + code.replacingOccurrences(of: " ", with: ""))
    #expect(match, "The TLS endpoints must independently derive the same code")
    #expect(!host.paired)
}
