import CoreImage.CIFilterBuiltins
import SwiftUI

struct Invitation: View {
    let code: String
    @Environment(\.displayScale) private var displayScale
    private static let context = CIContext()

    private var image: CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(code.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        return Self.context.createCGImage(output, from: output.extent)
    }

    var body: some View {
        if let image {
            let scale = displayScale
            Canvas { graphics, size in
                // The filter emits one pixel per module. Expand each module
                // to a whole number of backing pixels and keep a quiet zone.
                let modules = CGFloat(image.width)
                let step = floor(min(size.width, size.height) * scale / (modules + 8))
                guard step > 0 else { return }
                let side = step * modules / scale
                let left = floor((size.width - side) * scale / 2) / scale
                let top = floor((size.height - side) * scale / 2) / scale
                graphics.withCGContext { context in
                    context.interpolationQuality = .none
                    context.setShouldAntialias(false)
                    context.translateBy(x: left, y: top + side)
                    context.scaleBy(x: 1, y: -1)
                    context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
                }
            }
            .background(.white, in: RoundedRectangle(cornerRadius: 19))
            .accessibilityLabel("One-time pairing QR code")
        }
    }
}
