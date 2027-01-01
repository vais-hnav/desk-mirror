import AppKit
import MirrorCore
import SwiftUI

/// Own the two presentations of the same share. Keep the standard window
/// alive in its Space, even when Android ends a share or replaces its encoder.
@MainActor
final class MirrorWindows: NSObject, NSWindowDelegate {
    let standard: NSWindow
    let handset: HandsetWindow
    let mode = WindowMode()
    let embedded: EmbeddedPhone
    private let mirror: Mirror
    private let connection: NSHostingView<DeskView>
    private var movingToFullScreen = false
    private var floatAfterExit = false
    private var shuttingDown = false

    init(host: MirrorHost, mirror: Mirror, defaults: UserDefaults = .standard) {
        self.mirror = mirror
        embedded = EmbeddedPhone(defaults: defaults)
        handset = HandsetWindow(mirror: mirror, defaults: defaults)
        standard = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 494),
                            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                            backing: .buffered, defer: false)
        connection = NSHostingView(rootView: DeskView(host: host, mirror: mirror, mode: mode))
        super.init()
        standard.title = "DeskMirror"
        standard.titleVisibility = .hidden
        standard.titlebarAppearsTransparent = true
        standard.collectionBehavior = [.fullScreenPrimary, .fullScreenAllowsTiling]
        standard.contentMinSize = NSSize(width: 320, height: 360)
        standard.minFullScreenContentSize = standard.contentMinSize
        standard.isReleasedWhenClosed = false
        standard.tabbingMode = .disallowed
        standard.delegate = self
        connection.sizingOptions = []
        standard.contentView = connection
        standard.center()
        handset.useSplitWindow = { [weak self] in self?.chooseWindow() }
        embedded.floatPhone = { [weak self] in self?.chooseFloating() }
        mirror.displayChanged = { [weak self] info in self?.show(info) }
    }

    var active: NSWindow {
        mirror.info != nil && !mode.windowed ? handset : standard
    }

    func open() {
        if active.isMiniaturized { active.deminiaturize(nil) }
        active.makeKeyAndOrderFront(nil)
    }

    func shutDown() {
        shuttingDown = true
        handset.dismiss()
        embedded.clear()
    }

    @objc func toggleMode(_ sender: Any?) {
        if mode.windowed { chooseFloating() }
        else { chooseWindow() }
    }

    private func chooseWindow() {
        mode.windowed = true
        if let info = mirror.info { show(info) }
    }

    private func chooseFloating() {
        if movingToFullScreen || standard.styleMask.contains(.fullScreen) {
            floatAfterExit = true
            if !movingToFullScreen { standard.toggleFullScreen(nil) }
            return
        }
        mode.windowed = false
        if let info = mirror.info { show(info, explicitFloat: true) }
    }

    private func show(_ info: DisplayInfo?, explicitFloat: Bool = false) {
        guard !shuttingDown else { return }
        guard let info, let layer = mirror.layer else {
            handset.dismiss()
            embedded.clear()
            let wasEmbedded = standard.contentView === embedded
            standard.contentView = connection
            if !wasEmbedded { standard.makeKeyAndOrderFront(nil) }
            return
        }
        if !explicitFloat && standard.isVisible &&
            (movingToFullScreen || standard.styleMask.contains(.fullScreen) || fillsDesktopTile) {
            mode.windowed = true
        }
        if mode.windowed {
            handset.dismiss()
            let opening = standard.contentView !== embedded
            if opening { standard.contentView = embedded }
            embedded.show(layer, info: info, mirror: mirror)
            if opening { standard.makeKeyAndOrderFront(nil) }
            standard.makeFirstResponder(info.control ? embedded.face.screen : embedded)
        } else {
            embedded.clear()
            if standard.contentView !== connection { standard.contentView = connection }
            handset.present(near: standard.frame)
            standard.orderOut(nil)
        }
    }

    // Desktop tiling (Move & Resize) is distinct from full-screen Split View.
    // Preserve a tall edge-aligned pane if the user tiled before connecting.
    private var fillsDesktopTile: Bool {
        guard let space = standard.screen?.visibleFrame else { return false }
        let rect = standard.frame
        return rect.height >= space.height - 44 && rect.width < space.width * 0.8
            && (abs(rect.minX - space.minX) <= 22 || abs(rect.maxX - space.maxX) <= 22)
    }

    func windowWillEnterFullScreen(_ notification: Notification) {
        movingToFullScreen = true
        mode.windowed = true
    }

    func windowDidChangeScreen(_ notification: Notification) { embedded.needsLayout = true }

    func windowDidEnterFullScreen(_ notification: Notification) {
        movingToFullScreen = false
        if floatAfterExit { standard.toggleFullScreen(nil) }
    }

    func windowDidFailToEnterFullScreen(_ window: NSWindow) {
        movingToFullScreen = false
        floatAfterExit = false
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        movingToFullScreen = false
        if floatAfterExit {
            floatAfterExit = false
            chooseFloating()
        }
    }

    func windowDidFailToExitFullScreen(_ window: NSWindow) { floatAfterExit = false }
    func windowWillClose(_ notification: Notification) { NSApp.terminate(nil) }
}
