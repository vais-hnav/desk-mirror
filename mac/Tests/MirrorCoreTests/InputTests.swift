import Foundation
import Testing
@testable import MirrorCore

@Test func portraitAndPillarboxes() throws {
    let map = PictureMap(container: CGSize(width: 800, height: 780),
                         encoded: CGSize(width: 720, height: 1560), screen: CGSize(width: 1440, height: 3120))
    #expect(map.picture == CGRect(x: 220, y: 0, width: 360, height: 780))
    #expect(map.position(CGPoint(x: 219, y: 390)) == nil)
    #expect(map.position(CGPoint(x: 581, y: 390)) == nil)
    #expect(map.position(CGPoint(x: 220, y: 780)) == Contact(x: 0, y: 0))
    #expect(map.position(CGPoint(x: 580, y: 0)) == Contact(x: 65535, y: 65535))
    #expect(map.position(CGPoint(x: 400, y: 390)) == Contact(x: 32768, y: 32768))
    let down = try #require(map.scroll(from: CGPoint(x: 400, y: 0), delta: -160))
    #expect(down.1.y < down.0.y)
    #expect(map.scroll(from: CGPoint(x: 50, y: 60), delta: 80) == nil)
}

@Test func landscapeAndCodecPadding() {
    let map = PictureMap(container: CGSize(width: 1000, height: 1000),
                         encoded: CGSize(width: 1600, height: 800), screen: CGSize(width: 3120, height: 1440))
    #expect(map.position(CGPoint(x: 500, y: 249)) == nil)
    #expect(map.position(CGPoint(x: 500, y: 260)) == nil)
    #expect(map.position(CGPoint(x: 500, y: 500)) == Contact(x: 32768, y: 32768))
    #expect(map.position(CGPoint(x: CGFloat.nan, y: 500)) == nil)
}

@Test func resizingKeepsTheCenterStable() {
    for width in stride(from: 310, through: 1800, by: 13) {
        for height in stride(from: 250, through: 1200, by: 17) {
            let size = CGSize(width: width, height: height)
            let map = PictureMap(container: size, encoded: CGSize(width: 1560, height: 720),
                                 screen: CGSize(width: 3120, height: 1440))
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            #expect(map.position(center) == Contact(x: 32768, y: 32768))
        }
    }
}

@Test func inputMatchesTheWireAndGeneration() throws {
    let shared = DisplayInfo(Data([0,0,0,1, 0,0,5,160, 0,0,12,48, 1]))
    let privateScreen = DisplayInfo(Data([0,0,0,1, 0,0,5,160, 0,0,12,48, 0]))
    let stroke = InputAction.stroke(Contact(x: 0, y: 65535), Contact(x: 65535, y: 0), milliseconds: 100)
    let packet = try #require(stroke.packet(for: shared, generation: 1))
    #expect(try packet.encoded().hex == "0000000f20000000010000ffffffff00000064")
    for action in [stroke, .key(.back), .text("Hi✓")] {
        #expect(action.packet(for: shared, generation: 2) == nil)
        #expect(action.packet(for: privateScreen, generation: 1) == nil)
    }
    #expect(try InputAction.text("Hi✓").packet(for: shared, generation: 1)?.encoded().hex
            == "0000000a22000000014869e29c93")
    #expect(InputAction.text("\0").packet(for: shared, generation: 1) == nil)
}
