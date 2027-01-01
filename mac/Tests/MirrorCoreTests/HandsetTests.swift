import Foundation
import Testing
@testable import MirrorCore

private func device(_ width: UInt32, _ height: UInt32, _ flags: UInt8 = 4) -> DisplayInfo {
    var data = Data()
    for value in [1, width, height] { data.put(value) }
    data.append(flags)
    return DisplayInfo(data)
}

@Test func ultraPhysicalSizeIsIndependentOfPhoneResolution() {
    let mm = CGSize(width: 290.568, height: 188.968)
    let desktop = CGSize(width: 1470, height: 956)
    for (width, height) in [(720, 1560), (1080, 2340), (1440, 3120)] as [(UInt32, UInt32)] {
        for landscape in [false, true] {
            let info = landscape ? device(height, width) : device(width, height)
            let layout = HandsetLayout(info: info, points: desktop, millimeters: mm, visible: desktop)
            #expect(!layout.estimated)
            #expect(abs(layout.body.width * mm.width / desktop.width - (landscape ? 162.3 : 79)) < 0.02)
            #expect(abs(layout.body.height * mm.height / desktop.height - (landscape ? 79 : 162.3)) < 0.02)
            let active = layout.picture
            let diagonal = hypot(active.width * mm.width / desktop.width, active.height * mm.height / desktop.height)
            #expect(abs(diagonal - 172.5) < 0.02)
            #expect(abs(active.width / active.height - CGFloat(info.width) / CGFloat(info.height)) < 0.0001)
            #expect(layout.actualScale == 1)
            #expect(info.isUltra && !info.control && !info.audio)
        }
    }
}

@Test func tiledHandsetUsesTheSameCalibrationAndFitsWithoutASecondToolbar() {
    let screen = CGSize(width: 2000, height: 1600), mm = CGSize(width: 400, height: 320)
    for info in [device(1440, 3120), device(3120, 1440)] {
        let floating = HandsetLayout(info: info, points: screen, millimeters: mm, visible: screen, calibration: 1.1)
        let tiled = HandsetLayout(info: info, points: screen, millimeters: mm, visible: screen,
                                  calibration: 1.1, sideTools: false)
        #expect(floating.body == tiled.body)
        #expect(floating.picture == tiled.picture)
        let small = HandsetLayout(info: info, points: screen, millimeters: mm,
                                  visible: CGSize(width: 300, height: 1200), sideTools: false)
        #expect(abs(small.body.width - 300) < 0.001)
        #expect(abs(small.picture.width / small.picture.height - CGFloat(info.width) / CGFloat(info.height)) < 0.0001)
    }
}

@Test func handsetAndToolsStayVisibleWithoutCoveringThePicture() {
    for zoom in [0.4, 1, 1.5, 3.0] {
        for size in [CGSize(width: 640, height: 480), CGSize(width: 1920, height: 1050)] {
            let region = CGRect(origin: CGPoint(x: -size.width, y: -280), size: size)
            for info in [device(1440, 3120), device(3120, 1440), device(1024, 768, 3)] {
                let layout = HandsetLayout(info: info, points: size, millimeters: .zero, visible: size, zoom: zoom)
                #expect(layout.estimated)
                #expect(CGRect(origin: .zero, size: layout.body).contains(layout.picture))
                for x in stride(from: region.minX - 100, through: 100, by: 53.0) {
                    let body = layout.frame(center: CGPoint(x: x, y: x), in: region)
                    let tools = HandsetLayout.tools(beside: body, height: 300, in: region)
                    #expect(region.insetBy(dx: -0.01, dy: -0.01).contains(body))
                    #expect(region.insetBy(dx: -0.01, dy: -0.01).contains(tools))
                    #expect(!body.intersects(tools))
                }
            }
        }
    }
}

@Test func physicalCalibrationAndGenericAndroidScaling() {
    let screen = CGSize(width: 2000, height: 1600), mm = CGSize(width: 400, height: 320)
    let info = device(1440, 3120, 7)
    let layout = HandsetLayout(info: info, points: screen, millimeters: mm, visible: screen, calibration: 1.1)
    #expect(abs(layout.body.width - 434.5) < 0.001)
    #expect(info.control && info.audio)
    let tablet = device(2048, 1536, 0)
    #expect(!tablet.isUltra)
    let generic = HandsetLayout(info: tablet, points: screen, millimeters: mm, visible: screen)
    #expect(generic.picture.width == 750)
    #expect(generic.picture.height == 562.5)
}
