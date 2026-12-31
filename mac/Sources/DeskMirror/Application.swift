import AppKit
import MirrorCore
import SwiftUI

@main
@MainActor
final class Application: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let host = MirrorHost()
    private lazy var mirror = Mirror(host: host)
    private lazy var handset = HandsetWindow(mirror: mirror)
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
        windowMenu.addItem(.separator())
        HandsetWindow.addSizeCommands(to: windowMenu)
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
        let view = NSHostingView(rootView: DeskView(host: host, mirror: mirror))
        mirror.displayChanged = { [weak self] info in self?.showDisplay(info) }
        view.sizingOptions = []
        scene.contentView = view
        scene.center()
        scene.makeKeyAndOrderFront(nil)
        window = scene
        NSApp.activate(ignoringOtherApps: true)
        Task { await host.start() }
    }

    private func showDisplay(_ info: DisplayInfo?) {
        guard let window else { return }
        if info != nil && !quitting {
            handset.present(near: window.frame)
            window.orderOut(nil)
        } else {
            handset.dismiss()
            if !quitting { window.makeKeyAndOrderFront(nil) }
        }
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        if mirror.info != nil { handset.refit() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if mirror.info != nil { handset.makeKeyAndOrderFront(nil) }
        else { window?.makeKeyAndOrderFront(nil) }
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
