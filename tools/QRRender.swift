import AppKit
import SwiftUI

/// A fictional local endpoint with no listening server, certificate or real secret.
@main @MainActor
struct QRRender {
    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let text = ["DM1", "192.168.10.11", "53120", String(repeating: "9ab1", count: 16),
                    String(repeating: "7130", count: 8), String(repeating: "af38", count: 16)]
            .joined(separator: "|")
        let view = Invitation(code: text).frame(width: 222, height: 222).environment(\.displayScale, 2)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.cgImage,
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { throw CocoaError(.coderInvalidValue) }
        try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
    }
}
