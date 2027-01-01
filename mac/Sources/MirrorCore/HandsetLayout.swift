import Foundation

/// All frames are in AppKit points. The media layer has its own aspect fit and
/// hit testing. Neither the edge nor the accessory panel belongs to its bounds.
package struct HandsetLayout {
    package let body: CGSize
    package let picture: CGRect
    package let actualScale: CGFloat
    package let estimated: Bool
    package static let toolWidth: CGFloat = 46
    package static let gap: CGFloat = 10

    package init(info: DisplayInfo, points: CGSize, millimeters: CGSize, visible: CGSize,
                 zoom: CGFloat = 1, calibration: CGFloat = 1, sideTools: Bool = true) {
        let w = points.width / millimeters.width
        let h = points.height / millimeters.height
        // Some remote or virtual screens report zero or implausible EDID sizes.
        estimated = !((0.6...16).contains(w) && (0.6...16).contains(h) && (0.9...1.1).contains(w / h))
        let perMM = estimated ? 110 / 25.4 : (w + h) * 0.5
        let target: CGSize
        let content: CGSize
        if info.isUltra {
            let unit = perMM * min(2, max(0.5, calibration))
            // Samsung specifies the outer body separately from the active
            // 172.5 mm diagonal (1440 by 3120, or 6:13) display.
            let pixel = unit * 172.5 / hypot(6, 13)
            let portrait = info.height >= info.width
            target = CGSize(width: portrait ? 79 : 162.3, height: portrait ? 162.3 : 79) * unit
            content = CGSize(width: portrait ? 6 : 13, height: portrait ? 13 : 6) * pixel
        } else {
            let logical = CGSize(width: info.width, height: info.height)
            content = logical * (750 / max(logical.width, logical.height))
            target = CGSize(width: content.width + 18, height: content.height + 18)
        }
        let maxWidth = max(1, visible.width - (sideTools ? Self.toolWidth + Self.gap : 0))
        actualScale = min(max(0.4, zoom), maxWidth / target.width, max(1, visible.height) / target.height)
        body = target * actualScale
        let size = content * actualScale
        picture = CGRect(x: (body.width - size.width) / 2, y: (body.height - size.height) / 2,
                         width: size.width, height: size.height)
    }

    package func frame(center: CGPoint, in region: CGRect) -> CGRect {
        let allowance = Self.toolWidth + Self.gap
        let fitsLeft = center.x - body.width / 2 >= region.minX + allowance
        let leaveRight = center.x + body.width / 2 + allowance <= region.maxX || !fitsLeft
        let minX = region.minX + (leaveRight ? 0 : allowance)
        let maxX = region.maxX - body.width - (leaveRight ? allowance : 0)
        let x = max(minX, min(maxX, center.x - body.width / 2))
        let y = max(region.minY, min(region.maxY - body.height, center.y - body.height / 2))
        return CGRect(origin: CGPoint(x: x, y: y), size: body)
    }

    package static func tools(beside phone: CGRect, height: CGFloat, in region: CGRect) -> CGRect {
        let right = phone.maxX + gap
        let x = right + toolWidth <= region.maxX ? right : phone.minX - gap - toolWidth
        let top = min(region.maxY, max(region.minY + height, phone.maxY))
        return CGRect(x: x, y: top - height, width: toolWidth, height: height)
    }
}

private extension CGSize {
    static func * (size: CGSize, scale: CGFloat) -> CGSize {
        CGSize(width: size.width * scale, height: size.height * scale)
    }
}
