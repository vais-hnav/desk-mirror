import Foundation

package enum PhoneKey: UInt8 {
    case back = 1, home, recents, delete, enter, left, right, up, down
}

package struct Contact: Equatable, Sendable {
    package let x: UInt16
    package let y: UInt16
}

/// Both Android and the Mac aspect-fit the picture. Exclude padding added by
/// the encoder as well as the outer bars added when resizing the window.
package struct PictureMap {
    package let picture: CGRect
    private let center: CGPoint

    package init(container: CGSize, encoded: CGSize, screen: CGSize) {
        center = CGPoint(x: container.width / 2, y: container.height / 2)
        let surface = Self.fit(encoded, in: CGRect(origin: .zero, size: container))
        picture = Self.fit(screen, in: surface)
    }

    private static func fit(_ size: CGSize, in rect: CGRect) -> CGRect {
        guard size.width > 0, size.height > 0, rect.width > 0, rect.height > 0 else { return .zero }
        let scale = min(rect.width / size.width, rect.height / size.height)
        let w = size.width * scale, h = size.height * scale
        return CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h)
    }

    /// AppKit NSView coordinates have their origin in the bottom left.
    package func position(_ point: CGPoint) -> Contact? {
        guard point.x.isFinite, point.y.isFinite, !picture.isEmpty,
              point.x >= picture.minX, point.x <= picture.maxX,
              point.y >= picture.minY, point.y <= picture.maxY else { return nil }
        // Centering both fits preserves the exact half-way tie at 32767.5
        // even when fractional letterbox sizes cannot be represented exactly.
        let x = 0.5 + (point.x - center.x) / picture.width
        let y = 0.5 + (center.y - point.y) / picture.height
        return Contact(x: UInt16(clamping: Int((x * 65535).rounded())),
                       y: UInt16(clamping: Int((y * 65535).rounded())))
    }

    package func scroll(from point: CGPoint, delta: CGFloat) -> (Contact, Contact)? {
        guard position(point) != nil, abs(delta) >= 1, delta.isFinite else { return nil }
        let distance = min(picture.height * 0.42, max(picture.height * 0.08, abs(delta)))
        let y = min(picture.maxY - distance / 2, max(picture.minY + distance / 2, point.y))
        let step = (delta > 0 ? -distance : distance) / 2
        guard let start = position(CGPoint(x: point.x, y: y - step)),
              let end = position(CGPoint(x: point.x, y: y + step)) else { return nil }
        return (start, end)
    }
}

package enum InputAction {
    case key(PhoneKey)
    case text(String)
    case stroke(Contact, Contact, milliseconds: Int)

    func packet(for display: DisplayInfo, generation: UInt32) -> Packet? {
        guard display.control, display.generation == generation else { return nil }
        var body = Data()
        body.put(generation)
        switch self {
        case .key(let key):
            body.append(key.rawValue)
            return Packet(.key, body)
        case .text(let value):
            guard (1...4096).contains(value.utf8.count),
                  !value.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
            else { return nil }
            body.append(contentsOf: value.utf8)
            return Packet(.text, body)
        case let .stroke(a, b, milliseconds):
            body.put(a.x); body.put(a.y)
            body.put(b.x); body.put(b.y)
            body.put(UInt16(min(1500, max(35, milliseconds))))
            return Packet(.gesture, body)
        }
    }
}
