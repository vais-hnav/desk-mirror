import AVFoundation
import MirrorCore
import SwiftUI

@MainActor final class WindowMode: ObservableObject {
    @Published var windowed = false
}

struct DeskView: View {
    @ObservedObject var host: MirrorHost
    @ObservedObject var mirror: Mirror
    @ObservedObject var mode: WindowMode

    var body: some View {
        ConnectionView(host: host, notice: mirror.notice, windowed: $mode.windowed)
    }
}

/// A borderless body keeps Mac window decorations outside the phone's physical size.
final class HandsetView: NSView {
    let screen = ScreenView()
    private var ultra = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        addSubview(screen)
        screen.setAccessibilityLabel("Shared Android display")
    }

    required init?(coder: NSCoder) { nil }

    func apply(_ layout: HandsetLayout, ultra: Bool) {
        self.ultra = ultra
        let size = layout.picture.size
        screen.frame = NSRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2,
                              width: size.width, height: size.height)
        needsDisplay = true
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        guard window is HandsetWindow else { return }
        for region in [NSRect(x: 0, y: 0, width: bounds.width, height: screen.frame.minY),
                       NSRect(x: 0, y: screen.frame.maxY, width: bounds.width, height: screen.frame.minY),
                       NSRect(x: 0, y: 0, width: screen.frame.minX, height: bounds.height),
                       NSRect(x: screen.frame.maxX, y: 0, width: screen.frame.minX, height: bounds.height)] {
            addCursorRect(region, cursor: .openHand)
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        if window is HandsetWindow { window?.performDrag(with: event) }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        dirtyRect.fill(using: .copy)
        let short = min(bounds.width, bounds.height)
        let bevel = ultra ? max(2, short * 0.011) : 2
        let radius = ultra ? short * 0.027 : 8
        func rim(_ inset: CGFloat) -> NSBezierPath {
            let r = max(1, radius - inset)
            return NSBezierPath(roundedRect: bounds.insetBy(dx: inset, dy: inset), xRadius: r, yRadius: r)
        }
        let edge = rim(0.5)
        let graphite = NSColor(srgbRed: 0.28, green: 0.27, blue: 0.26, alpha: 1)
        let titanium = NSColor(srgbRed: 0.75, green: 0.73, blue: 0.69, alpha: 1)
        let silver = NSColor(srgbRed: 0.92, green: 0.91, blue: 0.88, alpha: 1)
        if ultra {
            NSGradient(colors: [graphite, titanium, silver, titanium, graphite, titanium, silver])?
                .draw(in: edge, angle: 18)
        } else {
            NSColor.darkGray.setFill()
            edge.fill()
        }
        graphite.setStroke()
        edge.stroke()
        NSColor.white.withAlphaComponent(0.5).setStroke()
        rim(1.3).stroke()
        NSColor(white: 0.035, alpha: 1).setFill()
        rim(bevel).fill()
        NSColor.black.setStroke()
        rim(bevel).stroke()
        NSColor.black.setFill()
        screen.frame.fill()
        NSColor.white.withAlphaComponent(0.08).setStroke()
        NSBezierPath(rect: screen.frame.insetBy(dx: -0.5, dy: -0.5)).stroke()
    }
}

final class ScreenView: NSView {
    private var display: AVSampleBufferDisplayLayer?
    private var info: DisplayInfo?
    private weak var mirror: Mirror?
    private var down: (CGPoint, TimeInterval, UInt32)?
    private var scrollTask: Task<Void, Never>?
    private var scrollAmount: CGFloat = 0

    override var acceptsFirstResponder: Bool { info?.control == true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func clear() {
        scrollTask?.cancel()
        scrollTask = nil
        scrollAmount = 0
        down = nil
        info = nil
        display?.removeFromSuperlayer()
        display = nil
    }

    private var map: PictureMap? {
        guard let info, info.control, let mirror, mirror.info == info else { return nil }
        return PictureMap(container: bounds.size, encoded: mirror.encodedSize,
                          screen: CGSize(width: info.width, height: info.height))
    }

    func show(_ next: AVSampleBufferDisplayLayer, info: DisplayInfo, mirror: Mirror) {
        self.mirror = mirror
        self.info = info
        guard next !== display else { return }
        down = nil
        scrollTask?.cancel()
        scrollTask = nil
        scrollAmount = 0
        wantsLayer = true
        display?.removeFromSuperlayer()
        layer?.addSublayer(next)
        display = next
        needsLayout = true
        if info.control { window?.makeFirstResponder(self) }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if acceptsFirstResponder { window?.makeFirstResponder(self) }
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.option) || info?.control == false {
            down = nil
            if window is HandsetWindow { window?.performDrag(with: event) }
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        guard let info, map?.position(point) != nil else { down = nil; return }
        window?.makeFirstResponder(self)
        down = (point, event.timestamp, info.generation)
    }

    override func mouseDragged(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        defer { down = nil }
        let point = convert(event.locationInWindow, from: nil)
        guard let (begin, time, generation) = down, let map,
              let a = map.position(begin), let b = map.position(point) else { return }
        let isTap = hypot(begin.x - point.x, begin.y - point.y) < 3
        let elapsed = Int(min(1.5, max(0, event.timestamp - time)) * 1000)
        mirror?.input(.stroke(a, isTap ? a : b, milliseconds: elapsed), generation: generation)
    }

    override func rightMouseUp(with event: NSEvent) {
        guard let info, map?.position(convert(event.locationInWindow, from: nil)) != nil else { return }
        mirror?.input(.key(.back), generation: info.generation)
    }

    override func scrollWheel(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let info, map?.position(point) != nil else { return }
        scrollAmount += event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 32)
        guard scrollTask == nil else { return }
        scrollTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(95))
            guard !Task.isCancelled, let self else { return }
            defer { self.scrollTask = nil; self.scrollAmount = 0 }
            guard self.window?.isKeyWindow == true,
                  let (a, b) = self.map?.scroll(from: point, delta: self.scrollAmount) else { return }
            self.mirror?.input(.stroke(a, b, milliseconds: 82), generation: info.generation)
        }
    }

    override func keyDown(with event: NSEvent) {
        guard let info, info.control, event.modifierFlags.intersection([.command, .control]).isEmpty
        else { super.keyDown(with: event); return }
        let key: PhoneKey? = switch event.keyCode {
        case 53: .back
        case 51: .delete
        case 36, 76: .enter
        case 123: .left
        case 124: .right
        case 125: .down
        case 126: .up
        default: nil
        }
        if let key { mirror?.input(.key(key), generation: info.generation) }
        else if let value = event.characters, !event.modifierFlags.contains(.function) {
            mirror?.input(.text(value), generation: info.generation)
        }
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        display?.frame = bounds
        CATransaction.commit()
    }
}
