import AppKit
import MirrorCore
import SwiftUI

@main
@MainActor
final class Application: NSObject, NSApplicationDelegate {
    private let host = MirrorHost()
    private lazy var mirror = Mirror(host: host)
    private lazy var windows = MirrorWindows(host: host, mirror: mirror)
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
        let switcher = windowMenu.addItem(withTitle: "Switch Floating / Split View",
                                          action: #selector(MirrorWindows.toggleMode(_:)), keyEquivalent: "s")
        switcher.keyEquivalentModifierMask = [.command, .shift]
        switcher.target = windows
        HandsetWindow.addSizeCommands(to: windowMenu)
        windowMenu.addItem(.separator())
        let fullscreen = windowMenu.addItem(withTitle: "Enter Full Screen",
                                            action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        fullscreen.keyEquivalentModifierMask = [.command, .control]
        NSApp.windowsMenu = windowMenu
        NSApp.mainMenu = menu

        windows.open()
        NSApp.activate(ignoringOtherApps: true)
        Task { await host.start() }
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        if mirror.info != nil {
            windows.handset.refit()
            windows.embedded.needsLayout = true
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        windows.open()
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if quitting { return .terminateLater }
        quitting = true
        windows.shutDown()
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
