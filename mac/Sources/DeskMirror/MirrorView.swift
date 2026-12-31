import AVFoundation
import MirrorCore
import SwiftUI

struct DeskView: View {
    @ObservedObject var host: MirrorHost
    @ObservedObject var mirror: Mirror
    let resize: (DisplayInfo?) -> Void

    var body: some View {
        Group {
            if let info = mirror.info, let layer = mirror.layer {
                VStack(spacing: 0) {
                    HStack(spacing: 11) {
                        Spacer(minLength: 80)
                        Circle().fill(.mint).frame(width: 7, height: 7)
                        Text(info.control ? "Control" : "View only").fontWeight(.medium)
                        Spacer()
                        if info.audio {
                            Button { mirror.toggleSound() } label: {
                                Image(systemName: mirror.muted ? "speaker.slash" : "speaker.wave.2")
                            }.help(mirror.muted ? "Unmute playback" : "Mute playback")
                        }
                        Button("Stop") { mirror.stop() }.help("Stop screen sharing")
                    }.padding(.horizontal, 12).frame(height: 40)
                    ScreenSurface(display: layer, info: info, mirror: mirror)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.black)
                        .accessibilityLabel("Shared Android display")
                    if info.control {
                        HStack(spacing: 30) {
                            navigation("Back", "chevron.left", .back, info)
                            navigation("Home", "circle", .home, info)
                            navigation("Recents", "square.on.square", .recents, info)
                        }.frame(height: 42)
                    }
                    if let notice = mirror.notice {
                        Text(notice).font(.caption).foregroundStyle(.secondary)
                            .padding(8).multilineTextAlignment(.center)
                    }
                }
                .background(Color(nsColor: .windowBackgroundColor)).ignoresSafeArea()
            } else {
                ConnectionView(host: host, notice: mirror.notice)
            }
        }
        .onChange(of: mirror.info) { _, value in resize(value) }
    }

    private func navigation(_ title: String, _ symbol: String, _ key: PhoneKey, _ info: DisplayInfo) -> some View {
        Button { mirror.input(.key(key), generation: info.generation) } label: {
            Image(systemName: symbol).frame(width: 40, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain).font(.system(size: 16)).help(title).accessibilityLabel(title)
    }
}

struct ScreenSurface: NSViewRepresentable {
    let display: AVSampleBufferDisplayLayer
    let info: DisplayInfo
    let mirror: Mirror
    func makeNSView(context: Context) -> ScreenView { ScreenView() }
    func updateNSView(_ view: ScreenView, context: Context) {
        view.show(display, info: info, mirror: mirror)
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
