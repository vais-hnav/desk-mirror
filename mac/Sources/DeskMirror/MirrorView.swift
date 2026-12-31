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
                        Text("Live").fontWeight(.medium)
                        Spacer()
                        if info.audio {
                            Button { mirror.toggleSound() } label: {
                                Image(systemName: mirror.muted ? "speaker.slash" : "speaker.wave.2")
                            }.help(mirror.muted ? "Unmute playback" : "Mute playback")
                        }
                        Button("Stop") { mirror.stop() }.help("Stop screen sharing")
                    }.padding(.horizontal, 12).frame(height: 40)
                    ScreenSurface(display: layer)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.black)
                        .accessibilityLabel("Shared Android display")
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
}

struct ScreenSurface: NSViewRepresentable {
    let display: AVSampleBufferDisplayLayer
    func makeNSView(context: Context) -> ScreenView { ScreenView() }
    func updateNSView(_ view: ScreenView, context: Context) { view.show(display) }
}

final class ScreenView: NSView {
    private var display: AVSampleBufferDisplayLayer?

    func show(_ next: AVSampleBufferDisplayLayer) {
        guard next !== display else { return }
        wantsLayer = true
        display?.removeFromSuperlayer()
        layer?.addSublayer(next)
        display = next
        needsLayout = true
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        display?.frame = bounds
        CATransaction.commit()
    }
}
