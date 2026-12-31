import AppKit
import AVFoundation
import CoreImage
import Foundation
import Testing
@testable import DeskMirror
@testable import MirrorCore

private let environment = ProcessInfo.processInfo.environment

@MainActor private func waitFor(_ label: String, _ predicate: () -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(6)
    while !predicate() && ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(16))
    }
    try #require(predicate(), "Timed out waiting for \(label)")
}

@MainActor private func checkPicture(_ mirror: Mirror, generation: UInt32) async throws {
    try await waitFor("display \(generation)") {
        mirror.info?.generation == generation && mirror.layer?.isReadyForDisplay == true
            && mirror.layer?.sampleBufferRenderer.displayedPixelBuffer() != nil
    }
    let buffer = try #require(mirror.layer?.sampleBufferRenderer.displayedPixelBuffer())
    let image = CIImage(cvPixelBuffer: buffer)
    let context = CIContext(options: [.useSoftwareRenderer: true])
    let landscape = generation == 103
    #expect(image.extent.size == (landscape ? CGSize(width: 1560, height: 720) : CGSize(width: 720, height: 1560)))
    for left in [true, false] {
        let x = image.extent.width * (left ? 0.25 : 0.75)
        var rgba = [UInt8](repeating: 0, count: 4)
        context.render(image, toBitmap: &rgba, rowBytes: 4,
                       bounds: CGRect(x: x, y: image.extent.midY, width: 1, height: 1),
                       format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        #expect(rgba[left ? 0 : 2] > 200 && rgba[left ? 2 : 0] < 60 && rgba[1] < 60)
    }
}

@MainActor @Test(.enabled(if: environment["DESKMIRROR_MEDIA"] == "1" && environment["DESKMIRROR_PROBE"] != nil))
func screenToSocketRoundTrip() async throws {
    _ = NSApplication.shared
    let desktop = try #require(NSScreen.main)
    let id = "DeskMirror.StreamTests." + UUID().uuidString
    let store = try #require(UserDefaults(suiteName: id))
    defer { store.removePersistentDomain(forName: id) }
    let host = MirrorHost(), mirror = Mirror(host: host)
    let phone = HandsetWindow(mirror: mirror, defaults: store)
    phone.alphaValue = 0
    phone.tools.alphaValue = 0
    phone.ignoresMouseEvents = true
    phone.tools.ignoresMouseEvents = true
    var seen = [UInt32]()
    mirror.displayChanged = { display in
        if let display {
            seen.append(display.generation)
            phone.present(near: desktop.visibleFrame)
        } else { phone.dismiss() }
    }
    defer { host.shutdown(); phone.dismiss() }

    let portrait = try twoColors(width: 720, height: 1560)
    let landscape = try twoColors(width: 1560, height: 720)
    let identity = try await Task.detached { try HostIdentity.generate() }.value
    try host.listen(with: identity, loopback: true)
    try await waitFor("listener") { host.invitation != nil }
    let invitation = try #require(host.invitation)
    let classes = try #require(environment["DESKMIRROR_PROBE"])
    let task = Process(), input = Pipe()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    task.arguments = ["java", "-cp", classes, "io.github.vaishnav.deskmirror.StreamProbe"]
    task.standardInput = input
    try task.run()
    defer { if task.isRunning { task.terminate() } }
    for line in [invitation, portrait.base64EncodedString(), landscape.base64EncodedString()] {
        try input.fileHandleForWriting.write(contentsOf: Data((line + "\n").utf8))
    }
    try input.fileHandleForWriting.close()

    let view = phone.face.screen
    func event(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, _ timestamp: Double) throws -> NSEvent {
        // Independent expected coordinates use fractions of the actual NSView.
        let point = CGPoint(x: x * view.bounds.width, y: (1 - y) * view.bounds.height)
        let location = view.convert(point, to: nil)
        return try #require(NSEvent.mouseEvent(with: type, location: location, modifierFlags: [],
                            timestamp: timestamp, windowNumber: phone.windowNumber, context: nil,
                            eventNumber: 1, clickCount: 1, pressure: 1))
    }

    try await checkPicture(mirror, generation: 101)
    mirror.input(.key(.back), generation: 101)
    mirror.input(.text("blocked"), generation: 101)
    mirror.stop()
    mirror.input(.key(.home), generation: 101)
    try await checkPicture(mirror, generation: 102)
    view.mouseDown(with: try event(.leftMouseDown, 0.25, 0.25, 1))
    view.mouseUp(with: try event(.leftMouseUp, 0.25, 0.25, 1.125))
    view.rightMouseUp(with: try event(.rightMouseUp, 0.5, 0.5, 1.5))
    mirror.input(.text("Wi-Fi ✓"), generation: 102)
    // This unfinished drag must never cross the rotation boundary.
    view.mouseDown(with: try event(.leftMouseDown, 0.25, 0.25, 2))
    mirror.input(.key(.home), generation: 102)
    try await checkPicture(mirror, generation: 103)
    view.mouseUp(with: try event(.leftMouseUp, 0.75, 0.75, 2.25))
    mirror.input(.text("stale"), generation: 102)
    view.mouseDown(with: try event(.leftMouseDown, 0.75, 0.25, 3))
    view.mouseUp(with: try event(.leftMouseUp, 0.25, 0.75, 3.25))
    mirror.stop()
    mirror.input(.key(.recents), generation: 103)
    try await waitFor("late frame barrier") { mirror.notice != nil }
    #expect(mirror.info == nil && mirror.layer == nil && !phone.isVisible)
    #expect(seen == [101, 102, 103])
    mirror.input(.text("ended"), generation: 103)
    host.shutdown()
    try await waitFor("client exit") { !task.isRunning }
    #expect(task.terminationStatus == 0)
}
