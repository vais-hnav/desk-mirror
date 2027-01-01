import AppKit
import Combine
import MirrorCore
import SwiftUI

/// Floating and tiled views use the same physical size and local calibration.
@MainActor
struct DisplayMetrics {
    let points: CGSize
    let millimeters: CGSize
    let key: String
    let correction: CGFloat

    init(_ monitor: NSScreen?, defaults: UserDefaults) {
        let number = monitor?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        let mm = number.map { CGDisplayScreenSize($0.uint32Value) } ?? .zero
        points = monitor?.frame.size ?? .zero
        millimeters = mm
        key = "HandsetScale.\(Int(mm.width.rounded())).\(Int(mm.height.rounded()))"
        let saved = defaults.double(forKey: key)
        correction = (0.5...2).contains(saved) ? saved : 1
    }
}

@MainActor
final class HandsetWindow: NSWindow, NSWindowDelegate {
    let face = HandsetView(frame: .zero)
    let tools = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
    private let mirror: Mirror
    var useSplitWindow: (() -> Void)?
    private let defaults: UserDefaults
    private var noticeWatch: AnyCancellable?
    private var resizing = false
    private var shown = false
    private(set) var zoom: CGFloat = 1
    private(set) var layout: HandsetLayout?
    private var metrics: DisplayMetrics?
    private let centerKey = "HandsetCenter"

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func performClose(_ sender: Any?) { close() }

    init(mirror: Mirror, defaults: UserDefaults = .standard) {
        self.mirror = mirror
        self.defaults = defaults
        super.init(contentRect: NSRect(x: 0, y: 0, width: 360, height: 760),
                   styleMask: [.borderless, .miniaturizable, .closable], backing: .buffered, defer: false)
        for surface in [self as NSWindow, tools] {
            surface.backgroundColor = .clear
            surface.isOpaque = false
            surface.hasShadow = true
            surface.isReleasedWhenClosed = false
            surface.hidesOnDeactivate = false
            surface.isMovableByWindowBackground = false
            surface.isRestorable = false
        }
        tools.isFloatingPanel = false
        tools.becomesKeyOnlyIfNeeded = true
        tools.isExcludedFromWindowsMenu = true
        contentView = face
        face.toolTip = "Drag the frame to move. Option-drag anywhere on the display."
        delegate = self
        setPinned(true)
        noticeWatch = mirror.$notice.dropFirst().sink { [weak self] _ in
            Task { @MainActor in
                guard let self, self.shown else { return }
                self.refreshTools()
            }
        }
    }

    private func setPinned(_ pinned: Bool) {
        for surface in [self as NSWindow, tools] {
            surface.level = pinned ? .floating : .normal
            surface.collectionBehavior = pinned
                ? [.canJoinAllSpaces, .fullScreenAuxiliary, .canJoinAllApplications]
                : [.fullScreenAuxiliary]
        }
    }

    func present(near origin: CGRect) {
        guard let info = mirror.info, let layer = mirror.layer else { return }
        let opening = !shown
        let last = defaults.string(forKey: centerKey).map(NSPointFromString)
        let anchor = shown ? frame.center : last ?? origin.center
        let monitor = NSScreen.screens.first { $0.frame.contains(anchor) }
            ?? NSScreen.screens.first { $0.frame.contains(origin.center) } ?? NSScreen.main
        guard let monitor else { return }
        title = info.isUltra ? "DeskMirror — Galaxy S24 Ultra" : "DeskMirror — Android"
        face.screen.show(layer, info: info, mirror: mirror)
        resize(on: monitor, around: monitor.frame.contains(anchor) ? anchor : monitor.visibleFrame.center)
        shown = true
        refreshTools()
        if tools.parent == nil { addChildWindow(tools, ordered: .above) }
        if opening {
            makeKeyAndOrderFront(nil)
            tools.orderFront(nil)
        }
        if info.control { makeFirstResponder(face.screen) }
        alignTools()
    }

    func dismiss() {
        guard shown else { return }
        shown = false
        rememberPosition()
        face.screen.clear()
        if tools.parent === self { removeChildWindow(tools) }
        tools.orderOut(nil)
        tools.contentView = nil
        orderOut(nil)
        zoom = 1
    }

    private func rememberPosition() {
        defaults.set(NSStringFromPoint(frame.center), forKey: centerKey)
    }

    private func resize(on monitor: NSScreen, around center: CGPoint) {
        guard !resizing, let info = mirror.info else { return }
        resizing = true
        defer { resizing = false }
        let metrics = DisplayMetrics(monitor, defaults: defaults)
        self.metrics = metrics
        let region = monitor.visibleFrame.insetBy(dx: 8, dy: 8)
        let size = HandsetLayout(info: info, points: metrics.points, millimeters: metrics.millimeters,
                                 visible: region.size, zoom: zoom, calibration: metrics.correction)
        layout = size
        // AppKit otherwise rounds both edges out, adding up to two points.
        let target = size.frame(center: center, in: region)
        setFrame(NSRect(x: target.minX.rounded(), y: target.minY.rounded(),
                        width: target.width.rounded(), height: target.height.rounded()), display: false)
        face.apply(size, ultra: info.isUltra)
        invalidateShadow()
        invalidateCursorRects(for: face)
        face.layoutSubtreeIfNeeded()
        alignTools()
    }

    func refit() {
        guard shown, let monitor = screen ?? NSScreen.main else { return }
        resize(on: monitor, around: frame.center)
    }

    private func refreshTools() {
        guard let info = mirror.info else { return }
        let actions = PhoneTools(mirror: mirror, info: info, pinned: level == .floating) { [weak self] operation in
            self?.performTool(operation)
        }
        let view = NSHostingView(rootView: actions)
        view.sizingOptions = [.intrinsicContentSize]
        let size = view.fittingSize
        tools.setContentSize(NSSize(width: HandsetLayout.toolWidth, height: ceil(size.height)))
        tools.contentView = view
        tools.invalidateShadow()
        alignTools()
    }

    private func alignTools() {
        guard shown, let visible = screen?.visibleFrame else { return }
        let target = HandsetLayout.tools(beside: frame, height: tools.frame.height, in: visible)
        if tools.frame != target { tools.setFrame(target, display: true) }
    }

    func windowDidMove(_ notification: Notification) {
        if shown && !resizing { alignTools() }
    }

    func windowDidChangeScreen(_ notification: Notification) {
        if shown && !resizing { refit() }
    }

    func windowWillClose(_ notification: Notification) {
        rememberPosition()
        NSApp.terminate(nil)
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        if shown { alignTools() }
    }

    func performTool(_ item: PhoneTool) {
        switch item {
        case .pin:
            setPinned(level != .floating)
            refreshTools()
        case .size: showSizeMenu()
        case .split: useSplitWindow?()
        case .close: close()
        case .notice:
            guard let notice = mirror.notice else { return }
            let alert = NSAlert()
            alert.messageText = "DeskMirror"
            alert.informativeText = notice
            alert.runModal()
        }
    }

    @objc func larger(_ sender: Any? = nil) { adjustZoom(by: 0.1) }
    @objc func smaller(_ sender: Any? = nil) { adjustZoom(by: -0.1) }
    @objc func originalSize(_ sender: Any? = nil) { zoom = 1; refit() }
    @objc func togglePin(_ sender: Any? = nil) { performTool(.pin) }

    private func adjustZoom(by step: CGFloat) {
        zoom = min(3, max(0.4, (layout?.actualScale ?? zoom) + step))
        refit()
    }

    @objc private func calibrate(_ sender: NSMenuItem) {
        adjustCalibration(by: sender.tag)
    }

    func adjustCalibration(by percent: Int) {
        guard mirror.info?.isUltra == true, let metrics else { return }
        let next = percent == 0 ? 1 : min(2, max(0.5, metrics.correction + CGFloat(percent) / 100))
        defaults.set(next, forKey: metrics.key)
        originalSize()
    }

    private func showSizeMenu() {
        guard let layout, let metrics, let info = mirror.info else { return }
        let menu = NSMenu()
        let percent = Int((layout.actualScale * 100).rounded())
        let title = info.isUltra ? "Galaxy S24 Ultra" : "Android"
        menu.addItem(withTitle: "\(title)  ·  \(percent)%", action: nil, keyEquivalent: "")
        menu.addItem(.separator())
        Self.appendSizeItems(to: menu, target: self)
        if info.isUltra {
            menu.addItem(.separator())
            let label = layout.estimated ? "Estimated size" : "Display calibration"
            menu.addItem(withTitle: "\(label)  ·  \(Int((metrics.correction * 100).rounded()))%", action: nil, keyEquivalent: "")
            for (name, value) in [("Widen by 1%", 1), ("Narrow by 1%", -1), ("Reset calibration", 0)] {
                let item = menu.addItem(withTitle: name, action: #selector(calibrate(_:)), keyEquivalent: "")
                item.target = self
                item.tag = value
            }
        }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    static func addSizeCommands(to menu: NSMenu) {
        appendSizeItems(to: menu, target: nil)
        menu.addItem(withTitle: "Toggle Always on Top", action: #selector(togglePin), keyEquivalent: "t")
    }

    private static func appendSizeItems(to menu: NSMenu, target: AnyObject?) {
        for (name, selector, shortcut) in [("Larger", #selector(larger), "="), ("Smaller", #selector(smaller), "-"),
                                             ("Actual Size", #selector(originalSize), "0")] {
            menu.addItem(withTitle: name, action: selector, keyEquivalent: shortcut).target = target
        }
    }
}

private extension CGRect {
    var center: CGPoint { CGPoint(x: midX, y: midY) }
}
