import AppKit
import Foundation
import Testing
@testable import DeskMirror
@testable import MirrorCore

private let desktop = ProcessInfo.processInfo.environment["DESKMIRROR_MEDIA"] == "1"

@MainActor private func start(_ mirror: Mirror, width: UInt32, height: UInt32, generation: UInt32) {
    var data = Data()
    for value in [generation, width, height] { data.put(value) }
    data.append(7)
    mirror.receive(Packet(.start, data))
}

@MainActor @Test(.enabled(if: desktop)) func nativeSplitWindowDoesNotReplaceTheShare() throws {
    _ = NSApplication.shared
    let display = try #require(NSScreen.main)
    let id = "DeskMirror.TileTests." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: id))
    defer { defaults.removePersistentDomain(forName: id) }
    let host = MirrorHost(), mirror = Mirror(host: host)
    let windows = MirrorWindows(host: host, mirror: mirror, defaults: defaults)
    let standard = windows.standard, handset = windows.handset, embedded = windows.embedded
    for window in [standard, handset, handset.tools] {
        window.alphaValue = 0
        window.ignoresMouseEvents = true
    }
    defer { windows.shutDown(); standard.orderOut(nil) }
    windows.open()
    #expect(standard.styleMask.contains([.titled, .resizable]))
    #expect(standard.collectionBehavior.contains([.fullScreenPrimary, .fullScreenAllowsTiling]))
    #expect(standard.minFullScreenContentSize.width <= 320)
    #expect(standard.standardWindowButton(.zoomButton)?.isEnabled == true)
    start(mirror, width: 1440, height: 3120, generation: 1)
    #expect(windows.active === handset)
    let initial = try #require(mirror.layer)
    handset.performTool(.split)
    #expect(windows.active === standard && standard.isVisible)
    #expect(!handset.isVisible && handset.tools.parent == nil)
    #expect(mirror.layer === initial && embedded.face.screen.layer === initial.superlayer)
    let center = NotificationCenter.default
    center.post(name: NSWindow.willEnterFullScreenNotification, object: standard)
    let tile = NSRect(x: display.frame.minX, y: display.frame.minY,
                      width: display.frame.width / 2, height: display.frame.height)
    standard.setFrame(tile, display: false)
    center.post(name: NSWindow.didEnterFullScreenNotification, object: standard)
    for width in [CGFloat(320), 425, tile.width] {
        standard.setContentSize(NSSize(width: width, height: 670))
        embedded.layoutSubtreeIfNeeded()
        #expect(embedded.face.frame.width > 0 && embedded.face.frame.height > 0)
        #expect(embedded.bounds.contains(embedded.face.frame))
        #expect(!embedded.headerFrame.intersects(embedded.face.frame))
        #expect(!embedded.navigationFrame.intersects(embedded.face.frame))
        #expect(embedded.navigationFrame.height > 30 && embedded.headerFrame.height > 30)
        #expect(embedded.face.screen.frame.height > embedded.face.screen.frame.width)
        #expect(mirror.layer === initial)
    }
    let frame = standard.frame
    let beforeZoom = embedded.face.frame.height
    #expect(embedded.face.screen.tryToPerform(#selector(HandsetWindow.smaller(_:)), with: nil))
    embedded.layoutSubtreeIfNeeded()
    #expect(embedded.face.frame.height < beforeZoom)
    #expect(embedded.face.screen.tryToPerform(#selector(HandsetWindow.originalSize(_:)), with: nil))
    embedded.layoutSubtreeIfNeeded()
    #expect(abs(embedded.face.frame.height - beforeZoom) < 0.01)
    #expect(standard.frame == frame)
    // Rotation is an update to an existing pane. It must not order a hidden
    // window back in front of the app the user is currently working in.
    standard.orderOut(nil)
    start(mirror, width: 3120, height: 1440, generation: 2)
    #expect(!standard.isVisible)
    windows.open()
    embedded.layoutSubtreeIfNeeded()
    #expect(standard.frame == frame)
    #expect(embedded.face.screen.frame.height < embedded.face.screen.frame.width)
    #expect(embedded.face.screen.layer === mirror.layer?.superlayer)
    let rotated = try #require(mirror.layer)
    center.post(name: NSWindow.didExitFullScreenNotification, object: standard)
    embedded.floatPhone?()
    #expect(windows.active === handset)
    #expect(mirror.layer === rotated && handset.face.screen.layer === rotated.superlayer)
    #expect(!standard.isVisible)
    windows.toggleMode(nil)
    mirror.receive(Packet(.end))
    #expect(windows.active === standard && standard.isVisible && !handset.isVisible)
    #expect(standard.frame == frame && standard.contentView !== embedded)
    #expect(rotated.superlayer == nil)
}

@MainActor private func move(_ phone: HandsetWindow, by delta: CGPoint) throws {
    // Exercise AppKit's mouse path directly, without posting any system events.
    let handle = MoveHandle(frame: .init(x: 0, y: 0, width: 30, height: 23))
    phone.tools.contentView?.addSubview(handle)
    defer { handle.removeFromSuperview() }
    func mouse(_ type: NSEvent.EventType, _ location: CGPoint) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(with: type, location: location, modifierFlags: [],
                                       timestamp: 0, windowNumber: phone.tools.windowNumber,
                                       context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
    }
    handle.mouseDown(with: try mouse(.leftMouseDown, .zero))
    handle.mouseDragged(with: try mouse(.leftMouseDragged, delta))
    handle.mouseUp(with: try mouse(.leftMouseUp, .zero))
}

@MainActor @Test(.enabled(if: desktop)) func floatingWindowAndDrag() async throws {
    _ = NSApplication.shared
    let screen = try #require(NSScreen.main)
    let id = "DeskMirror.WindowTests." + UUID().uuidString
    let store = try #require(UserDefaults(suiteName: id))
    defer { store.removePersistentDomain(forName: id) }
    let host = MirrorHost(), mirror = Mirror(host: host)
    let phone = HandsetWindow(mirror: mirror, defaults: store)
    // Keep both test windows invisible on the user's desktop.
    phone.alphaValue = 0
    phone.tools.alphaValue = 0
    phone.ignoresMouseEvents = true
    phone.tools.ignoresMouseEvents = true
    var presentations = 0, dismissals = 0
    mirror.displayChanged = { display in
        if display != nil { presentations += 1; phone.present(near: screen.visibleFrame) }
        else { dismissals += 1; phone.dismiss() }
    }
    defer { mirror.displayChanged = nil; phone.dismiss() }
    start(mirror, width: 1440, height: 3120, generation: 1)
    try await Task.sleep(for: .milliseconds(100))
    let portrait = phone.frame, content = phone.face.screen.frame
    #expect(portrait.height > portrait.width)
    #expect(phone.level == .floating)
    #expect(phone.collectionBehavior.contains(.canJoinAllSpaces))
    #expect(phone.tools.parent === phone)
    #expect(phone.tools.frame.height > 260)
    #expect(!phone.tools.frame.intersects(portrait))
    #expect(phone.face.bounds.contains(content))
    #expect(abs(content.width / content.height - 6.0 / 13) < 0.001)
    #expect(phone.face.hitTest(CGPoint(x: 2, y: 25)) === phone.face)
    #expect(phone.face.hitTest(CGPoint(x: content.midX, y: content.midY)) === phone.face.screen)
    try move(phone, by: CGPoint(x: -48, y: 0))
    #expect(abs(phone.frame.minX - (portrait.minX - 48)) < 1)
    #expect(!phone.tools.frame.intersects(phone.frame))
    let movedX = phone.frame.midX
    phone.performTool(.pin)
    #expect(phone.level == .normal && phone.tools.level == .normal)
    phone.performTool(.pin)
    #expect(phone.level == .floating && phone.tools.level == .floating)
    phone.smaller()
    #expect(phone.frame.height < portrait.height)
    phone.originalSize()
    #expect(abs(phone.frame.height - portrait.height) < 1)
    phone.adjustCalibration(by: -1)
    #expect(phone.frame.height <= portrait.height)
    phone.adjustCalibration(by: 0)
    phone.orderOut(nil)
    start(mirror, width: 3120, height: 1440, generation: 2)
    #expect(!phone.isVisible)
    phone.orderFront(nil)
    #expect(phone.frame.width > phone.frame.height)
    #expect(!phone.tools.frame.intersects(phone.frame))
    #expect(presentations == 2 && dismissals == 0)
    if screen.visibleFrame.width > 1200 { #expect(abs(phone.frame.midX - movedX) < 2) }
    mirror.receive(Packet(.end))
    #expect(dismissals == 1)
    #expect(phone.tools.parent == nil)
    #expect(!phone.isVisible && !phone.tools.isVisible)
    #expect(phone.face.screen.layer?.sublayers?.isEmpty != false)
    start(mirror, width: 1080, height: 2340, generation: 3)
    #expect(phone.frame.height > phone.frame.width)
    #expect(phone.tools.parent === phone)
    host.shutdown()
    #expect(dismissals == 2 && !phone.isVisible)
}
