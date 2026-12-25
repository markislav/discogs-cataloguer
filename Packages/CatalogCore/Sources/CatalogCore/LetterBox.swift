import Foundation

/// Black bars around a photo of a screen or a screenshot of a photo: where the picture really is.
public enum LetterBox {
    /// `luma` is a small greyscale copy of the image, row by row (0 black … 255 white).
    /// Returns the picture's rectangle in that grid, or nil when there are no real bars.
    public static func content(luma: [UInt8], width: Int, height: Int, dark: UInt8 = 24) -> (x: Int, y: Int, width: Int, height: Int)? {
        guard width > 4, height > 4, luma.count >= width * height else { return nil }
        // A row or column is a bar when nearly all of it (98%) is darker than `dark`.
        func rowIsBar(_ y: Int) -> Bool {
            var lit = 0
            for x in 0..<width where luma[y * width + x] > dark { lit += 1 }
            return Double(lit) <= Double(width) * 0.02
        }
        func colIsBar(_ x: Int, _ top: Int, _ bottom: Int) -> Bool {
            var lit = 0
            for y in top..<bottom where luma[y * width + x] > dark { lit += 1 }
            return Double(lit) <= Double(bottom - top) * 0.02
        }
        var top = 0, bottom = height
        while top < bottom - 1, rowIsBar(top) { top += 1 }
        while bottom - 1 > top, rowIsBar(bottom - 1) { bottom -= 1 }
        var left = 0, right = width
        while left < right - 1, colIsBar(left, top, bottom) { left += 1 }
        while right - 1 > left, colIsBar(right - 1, top, bottom) { right -= 1 }
        let w = right - left, h = bottom - top
        // Worth it only when the bars take a real share of the image, and the rest isn't tiny
        // (an all-dark photo isn't a letterbox).
        guard w * h < width * height * 85 / 100, w >= width / 5, h >= height / 5 else { return nil }
        return (left, top, w, h)
    }
}
