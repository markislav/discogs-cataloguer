import XCTest
@testable import CatalogCore

final class LetterBoxTests: XCTestCase {
    private func grid(_ w: Int, _ h: Int, picture: (x: Int, y: Int, w: Int, h: Int)) -> [UInt8] {
        var g = [UInt8](repeating: 5, count: w * h)
        for y in picture.y..<(picture.y + picture.h) { for x in picture.x..<(picture.x + picture.w) { g[y * w + x] = UInt8(60 + (x * 7 + y * 3) % 190) } }
        return g
    }

    /// A haul screenshot: the photo in the middle, black above and below.
    func testFindsThePictureInsideBlackBars() {
        let r = LetterBox.content(luma: grid(100, 200, picture: (0, 60, 100, 80)), width: 100, height: 200)
        XCTAssertEqual(r?.y, 60)
        XCTAssertEqual(r?.height, 80)
        XCTAssertEqual(r?.width, 100)
    }

    func testNoBarsMeansNoCrop() {
        XCTAssertNil(LetterBox.content(luma: grid(100, 100, picture: (0, 0, 100, 100)), width: 100, height: 100))
    }

    func testThinBorderIsLeftAlone() {
        XCTAssertNil(LetterBox.content(luma: grid(100, 100, picture: (2, 2, 96, 96)), width: 100, height: 100))
    }

    func testAllDarkPhotoIsLeftAlone() {
        XCTAssertNil(LetterBox.content(luma: [UInt8](repeating: 3, count: 400), width: 20, height: 20))
    }
}
