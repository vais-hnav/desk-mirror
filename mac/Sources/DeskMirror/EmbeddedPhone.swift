import AVFoundation
import MirrorCore
import SwiftUI

/// The regular window owns both the display and its controls inside the tile.
/// Moving the macOS divider must never resize a peer application's window.
final class EmbeddedPhone: NSView {
    let face = HandsetView(frame: .zero)
    var floatPhone: (() -> Void)?
    private var header: NSHostingView<WindowHeader>?
    private var navigation: NSHostingView<WindowNavigation>?
    private var info: DisplayInfo?
    private let defaults: UserDefaults
    private var zoom: CGFloat = 1
    private var actualScale: CGFloat = 1

    var headerFrame: CGRect { header?.frame ?? .zero }
    var navigationFrame: CGRect { navigation?.frame ?? .zero }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        super.init(frame: .zero)
        addSubview(face)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { true }

    // Same menu selectors as the floating window. The responder chain
    // sends zoom commands here while the tiled phone has focus.
    @objc func larger(_ sender: Any?) { zoom = min(3, actualScale + 0.1); needsLayout = true }
    @objc func smaller(_ sender: Any?) { zoom = max(0.4, actualScale - 0.1); needsLayout = true }
    @objc func originalSize(_ sender: Any?) { zoom = 1; needsLayout = true }

    func show(_ layer: AVSampleBufferDisplayLayer, info: DisplayInfo, mirror: Mirror) {
        clear(replacing: true)
        self.info = info
        let header = NSHostingView(rootView: WindowHeader(mirror: mirror, info: info) { [weak self] in
            self?.floatPhone?()
        })
        header.sizingOptions = []
        self.header = header
        addSubview(header)
        if info.control {
            let navigation = NSHostingView(rootView: WindowNavigation(mirror: mirror, info: info))
            navigation.sizingOptions = []
            self.navigation = navigation
            addSubview(navigation)
        }
        face.screen.show(layer, info: info, mirror: mirror)
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    func clear(replacing: Bool = false) {
        if !replacing { zoom = 1 }
        face.screen.clear()
        header?.removeFromSuperview()
        navigation?.removeFromSuperview()
        header = nil
        navigation = nil
        info = nil
    }

    override func draw(_ dirtyRect: NSRect) {
        NSGradient(starting: NSColor(srgbRed: 0.045, green: 0.065, blue: 0.09, alpha: 1),
                   ending: NSColor(srgbRed: 0.12, green: 0.17, blue: 0.215, alpha: 1))?.draw(in: bounds, angle: 62)
    }

    override func layout() {
        super.layout()
        guard let info else { return }
        let top = min(bounds.maxY, window?.contentLayoutRect.maxY ?? bounds.maxY)
        let bottom = navigation == nil ? 0.0 : 42.0
        header?.frame = NSRect(x: 0, y: top - 44, width: bounds.width, height: 44)
        navigation?.frame = NSRect(x: 0, y: 0, width: bounds.width, height: bottom)
        let area = NSRect(x: 10, y: bottom + 10, width: bounds.width - 20, height: top - bottom - 64)
        guard area.width > 0, area.height > 0 else { return }
        let metrics = DisplayMetrics(window?.screen ?? NSScreen.main, defaults: defaults)
        let layout = HandsetLayout(info: info, points: metrics.points, millimeters: metrics.millimeters,
                                   visible: area.size, zoom: zoom, calibration: metrics.correction, sideTools: false)
        actualScale = layout.actualScale
        face.frame = CGRect(x: area.midX - layout.body.width / 2, y: area.midY - layout.body.height / 2,
                            width: layout.body.width, height: layout.body.height)
        face.apply(layout, ultra: info.isUltra)
    }
}
