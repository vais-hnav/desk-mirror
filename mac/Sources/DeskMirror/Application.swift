import AppKit
import MirrorCore
import SwiftUI

@main
@MainActor
final class Application: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let host = MirrorHost()
    private lazy var mirror = Mirror(host: host)
    private var originalFrame: NSRect?
    private var window: NSWindow?
    private var quitting = false

    static func main() {
        let app = NSApplication.shared
        let delegate = Application()
        app.setActivationPolicy(.regular)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        let main = NSMenuItem()
        menu.addItem(main)
        let appMenu = NSMenu()
        main.submenu = appMenu
        appMenu.addItem(withTitle: "About DeskMirror", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
                        keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit DeskMirror", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let windowItem = NSMenuItem()
        menu.addItem(windowItem)
        let windowMenu = NSMenu(title: "Window")
        windowItem.submenu = windowMenu
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.windowsMenu = windowMenu
        NSApp.mainMenu = menu

        let scene = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 494),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
        scene.title = "DeskMirror"
        scene.titleVisibility = .hidden
        scene.titlebarAppearsTransparent = true
        scene.contentMinSize = NSSize(width: 710, height: 474)
        scene.isReleasedWhenClosed = false
        scene.delegate = self
        let view = NSHostingView(rootView: DeskView(host: host, mirror: mirror) { [weak self] info in
            self?.fit(info)
        })
        view.sizingOptions = []
        scene.contentView = view
        scene.center()
        scene.makeKeyAndOrderFront(nil)
        window = scene
        NSApp.activate(ignoringOtherApps: true)
        Task { await host.start() }
    }

    private func fit(_ info: DisplayInfo?) {
        guard let window, let screen = window.screen, !quitting else { return }
        let visible = screen.visibleFrame.insetBy(dx: 10, dy: 10)
        guard let info else {
            window.contentMinSize = NSSize(width: 710, height: 474)
            if let originalFrame, !window.styleMask.contains(.fullScreen) {
                window.setFrame(originalFrame, display: true, animate: true)
            }
            originalFrame = nil
            return
        }
        if originalFrame == nil { originalFrame = window.frame }
        window.contentMinSize = NSSize(width: 310, height: 280)
        guard !window.styleMask.contains(.fullScreen) else { return }
        let ratio = CGFloat(info.width) / CGFloat(info.height)
        let controls = info.control ? 82.0 : 40.0
        let contentHeight = min(visible.height - controls, min(visible.width, 1100) / ratio)
        let width = max(310, contentHeight * ratio)
        let height = max(280, contentHeight + controls)
        let x = min(max(visible.minX, window.frame.midX - width / 2), visible.maxX - width)
        let y = min(max(visible.minY, window.frame.midY - height / 2), visible.maxY - height)
        window.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true, animate: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        window?.makeKeyAndOrderFront(nil)
        return true
    }

    func windowWillClose(_ notification: Notification) { NSApp.terminate(nil) }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if quitting { return .terminateLater }
        quitting = true
        let connected = host.state == .connected
        host.shutdown()
        guard connected else { return .terminateNow }
        // Give the final close frame a chance to reach a healthy socket.
        // On loss, the phone still refuses a different launch identifier.
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(300)) {
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
