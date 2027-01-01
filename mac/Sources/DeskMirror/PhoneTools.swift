import MirrorCore
import SwiftUI

enum PhoneTool {
    case pin, split, size, close, notice
}

/// This narrow panel is a separate child window. The desktop above and below
/// the controls remains clickable and no toolbar obscures the phone screen.
struct PhoneTools: View {
    @ObservedObject var mirror: Mirror
    let info: DisplayInfo
    let pinned: Bool
    let perform: (PhoneTool) -> Void
    private let mint = Color(red: 0.41, green: 0.9, blue: 0.82)

    var body: some View {
        VStack(spacing: 4) {
            Handle().frame(width: 32, height: 23)
            button(pinned ? "pin.fill" : "pin", pinned ? "Unpin" : "Keep on top", tint: pinned ? mint : .white) {
                perform(.pin)
            }
            button("ruler", "Size and calibration") { perform(.size) }
            button("rectangle.split.2x1", "Open Split View window") { perform(.split) }
            line
            if info.control {
                navigation("chevron.left", "Back", .back)
                navigation("circle", "Home", .home)
                navigation("square.on.square", "Recents", .recents)
            } else {
                Image(systemName: "eye").frame(width: 32, height: 32).foregroundStyle(mint)
                    .help("View only").accessibilityLabel("View only")
            }
            if info.audio {
                button(mirror.muted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                       mirror.muted ? "Unmute playback" : "Mute playback") { mirror.toggleSound() }
            }
            if let notice = mirror.notice {
                button("exclamationmark.triangle.fill", notice, tint: .orange) { perform(.notice) }
            }
            line
            button("stop.circle.fill", "Stop sharing", tint: Color(red: 1, green: 0.52, blue: 0.5)) {
                mirror.stop()
            }
            button("xmark", "Close DeskMirror") { perform(.close) }
        }
        .padding(.vertical, 7)
        .frame(width: HandsetLayout.toolWidth)
        .background {
            RoundedRectangle(cornerRadius: 19, style: .continuous)
                .fill(Color(red: 0.065, green: 0.09, blue: 0.135).opacity(0.98))
                .overlay {
                    RoundedRectangle(cornerRadius: 19, style: .continuous)
                        .strokeBorder(.white.opacity(0.15), lineWidth: 1)
                }
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }

    private var line: some View { Color.white.opacity(0.14).frame(width: 26, height: 1).padding(.vertical, 3) }

    private func navigation(_ symbol: String, _ label: String, _ key: PhoneKey) -> some View {
        button(symbol, label) { mirror.input(.key(key), generation: info.generation) }
    }

    private func button(_ icon: String, _ label: String, tint: Color = .white, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 32, height: 32).contentShape(Rectangle())
        }
        .buttonStyle(ToolStyle())
        .accessibilityLabel(label)
        .help(label)
    }
}

private struct ToolStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(.white.opacity(configuration.isPressed ? 0.2 : 0), in: Circle())
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
    }
}

private struct Handle: NSViewRepresentable {
    func makeNSView(context: Context) -> MoveHandle { MoveHandle(frame: .zero) }
    func updateNSView(_ view: MoveHandle, context: Context) {}
}

final class MoveHandle: NSView {
    private var origin: CGPoint?
    private var start: CGPoint?

    override func draw(_ dirtyRect: NSRect) {
        NSColor.white.withAlphaComponent(0.52).setFill()
        for x in [-6, 0, 6] {
            for y in [-3, 3] {
                NSBezierPath(ovalIn: NSRect(x: bounds.midX + CGFloat(x) - 1.3,
                                             y: bounds.midY + CGFloat(y) - 1.3,
                                             width: 2.6, height: 2.6)).fill()
            }
        }
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        toolTip = "Move phone • You can also Option-drag the screen"
        setAccessibilityLabel("Move phone")
    }

    override func mouseDown(with event: NSEvent) {
        origin = window?.parent?.frame.origin
        start = window?.convertPoint(toScreen: event.locationInWindow)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let origin, let start, let window, let parent = window.parent else { return }
        let point = window.convertPoint(toScreen: event.locationInWindow)
        parent.setFrameOrigin(CGPoint(x: origin.x + point.x - start.x, y: origin.y + point.y - start.y))
    }

    override func mouseUp(with event: NSEvent) {
        origin = nil
        start = nil
    }
}
