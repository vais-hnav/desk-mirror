import CoreImage.CIFilterBuiltins
import MirrorCore
import SwiftUI

private let mint = Color(red: 0.39, green: 0.89, blue: 0.8)

private struct Invitation: View {
    let code: String
    private var image: CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(code.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        return CIContext().createCGImage(output, from: output.extent)
    }

    var body: some View {
        if let image {
            Image(decorative: image, scale: 1)
                .interpolation(.none).resizable().aspectRatio(contentMode: .fit)
                .padding(18).background(.white, in: RoundedRectangle(cornerRadius: 19))
                .accessibilityLabel("One-time pairing QR code")
        }
    }
}

struct ConnectionView: View {
    @ObservedObject var host: MirrorHost
    let notice: String?

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 18) {
                HStack(spacing: 8) {
                    Image(systemName: "display.and.arrow.down").foregroundStyle(mint)
                    Text("DeskMirror").fontWeight(.semibold)
                }.font(.system(size: 17))
                Spacer(minLength: 0)
                centerpiece
                Spacer(minLength: 0)
                Text(host.name)
                    .font(.system(size: 14, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.86))
            }
            .padding(.horizontal, 34).padding(.top, 52).padding(.bottom, 32)
            .frame(width: 304).frame(maxHeight: .infinity)
            .foregroundStyle(.white)
            .background {
                LinearGradient(colors: [Color(red: 0.07, green: 0.2, blue: 0.25),
                                        Color(red: 0.05, green: 0.08, blue: 0.14)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            VStack(alignment: .leading, spacing: 20) {
                Spacer(minLength: 0)
                details
                if let warning = host.warning {
                    Label(warning, systemImage: "exclamationmark.triangle")
                        .font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Divider()
                HStack {
                    Label("Local Wi-Fi", systemImage: "wifi")
                    Spacer()
                    if host.paired {
                        Button("Forget phone…") { confirmForget() }
                            .buttonStyle(.link)
                    } else {
                        Text("Android 13 or later")
                    }
                }.font(.callout).foregroundStyle(.secondary)
            }
            .frame(maxWidth: 420, maxHeight: .infinity, alignment: .leading)
            .padding(.horizontal, 36).padding(.vertical, 30)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .ignoresSafeArea()
    }

    private func confirmForget() {
        let alert = NSAlert()
        alert.messageText = "Forget this phone?"
        alert.informativeText = "This ends the connection. You’ll need to pair again."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Forget").hasDestructiveAction = true
        if alert.runModal() == .alertSecondButtonReturn { host.forget() }
    }

    @ViewBuilder private var centerpiece: some View {
        switch host.state {
        case .comparing(let code):
            Text(code).font(.system(size: 36, weight: .medium, design: .monospaced)).foregroundStyle(mint)
        case .waiting where !host.paired:
            if let value = host.invitation {
                Invitation(code: value).id(value).frame(width: 222, height: 222)
                HStack(spacing: 9) {
                    Text("Refreshes in \(host.expiresIn)s").monospacedDigit()
                    Button { host.refreshQR() } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.plain).help("Generate a new QR code")
                }.font(.callout).foregroundStyle(.white.opacity(0.8))
            } else {
                Image(systemName: "wifi.slash").font(.system(size: 54)).foregroundStyle(mint)
            }
        case .connected:
            Image(systemName: "checkmark.circle").font(.system(size: 80, weight: .light)).foregroundStyle(mint)
        case .starting: ProgressView().controlSize(.large).colorScheme(.dark)
        default:
            Image(systemName: "iphone.radiowaves.left.and.right")
                .font(.system(size: 60, weight: .light)).foregroundStyle(mint)
        }
    }

    @ViewBuilder private var details: some View {
        switch host.state {
        case .starting, .stopped:
            title("Getting ready")
        case .waiting where !host.paired:
            title("Pair your phone")
            step("1", "Open DeskMirror on Android", "Use the same Wi-Fi as this Mac.")
            step("2", "Scan the QR code", "Tap Scan Mac QR code in the phone app.")
            step("3", "Or pair without a camera", "Choose \(host.name) under Nearby Macs and compare the codes.")
            if host.invitation == nil {
                Text("Connect to a local network to display the QR code.").foregroundStyle(.secondary)
            }
        case .waiting:
            title("Waiting for your phone")
            step("1", "Open DeskMirror on your phone", "Your paired phone will look for this Mac on the same Wi-Fi.")
            step("2", "Approve screen sharing", "Unlock your phone to start sharing. Closing this window ends the connection.")
        case .comparing:
            title("Match the codes")
            Text("Make sure the code on the left matches your phone. Confirm on both devices to pair.")
                .lineSpacing(3)
            HStack {
                Button("Decline") { host.decline() }
                Button(host.approved ? "Waiting for phone…" : "Codes match") { host.approve() }
                    .buttonStyle(.borderedProminent).disabled(host.approved)
            }.controlSize(.large)
        case .connected:
            title("Phone connected")
            Text("Approve sharing on your unlocked phone. If there’s no prompt, open DeskMirror and tap Share screen.").lineSpacing(3)
            if let notice { Text(notice).foregroundStyle(.orange) }
            Button("Disconnect") { host.disconnect() }.controlSize(.large)
        case .failed(let explanation):
            title("Connection unavailable")
            Text(explanation)
            Button("Try again") { Task { await host.start() } }.controlSize(.large)
        }
    }

    private func title(_ text: String) -> some View {
        Text(text).font(.system(size: 27, weight: .semibold)).tracking(-0.65)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func step(_ number: String, _ heading: String, _ body: String) -> some View {
        HStack(alignment: .top, spacing: 13) {
            Text(number).font(.system(size: 13, weight: .semibold, design: .rounded))
                .frame(width: 25, height: 25).background(.quaternary, in: Circle())
            VStack(alignment: .leading, spacing: 5) {
                Text(heading).font(.system(size: 15, weight: .semibold))
                Text(body).font(.system(size: 14)).foregroundStyle(.secondary).lineSpacing(2)
            }.fixedSize(horizontal: false, vertical: true)
        }
    }
}
