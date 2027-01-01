import MirrorCore
import SwiftUI

struct WindowHeader: View {
    @ObservedObject var mirror: Mirror
    let info: DisplayInfo
    let float: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Circle().fill(.mint).frame(width: 7, height: 7)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    Text(info.isUltra ? "Galaxy S24 Ultra" : "Android").fontWeight(.semibold)
                    Text("·  " + (info.control ? "Control" : "View only")).foregroundStyle(.secondary)
                }.fixedSize()
                Text(info.control ? "Control" : "View only").fontWeight(.medium).fixedSize()
                Image(systemName: info.control ? "hand.tap" : "eye")
                    .accessibilityLabel(info.control ? "Control" : "View only")
            }
            Spacer(minLength: 4)
            if let message = mirror.notice {
                Button {
                    let alert = NSAlert()
                    alert.messageText = "DeskMirror"
                    alert.informativeText = message
                    alert.runModal()
                } label: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                    .help(message).accessibilityLabel(message)
            }
            if info.audio {
                Button { mirror.toggleSound() } label: {
                    Image(systemName: mirror.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .frame(width: 19)
                }
                .help(mirror.muted ? "Unmute playback" : "Mute playback")
                .accessibilityLabel(mirror.muted ? "Unmute playback" : "Mute playback")
            }
            Button(action: float) { Image(systemName: "rectangle.on.rectangle") }
                .help("Float phone above other apps").accessibilityLabel("Float phone")
            Button("Stop") { mirror.stop() }.help("Stop screen sharing")
        }
        .controlSize(.small).lineLimit(1).padding(.horizontal, 12).frame(maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

struct WindowNavigation: View {
    let mirror: Mirror
    let info: DisplayInfo

    var body: some View {
        HStack(spacing: 26) {
            navigate("Back", "chevron.left", .back)
            navigate("Home", "circle", .home)
            navigate("Recents", "square.on.square", .recents)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))
    }

    private func navigate(_ name: String, _ symbol: String, _ key: PhoneKey) -> some View {
        Button {
            mirror.input(.key(key), generation: info.generation)
        } label: {
            Image(systemName: symbol).frame(width: 42, height: 30).contentShape(Rectangle())
        }.buttonStyle(.plain).font(.system(size: 16)).accessibilityLabel(name).help(name)
    }
}
