import UIKit
import Vision
import CatalogCore

/// Free, on-device reading: barcodes and printed text via Apple's Vision framework.
enum ImageTools {
    /// Redraws the image upright and no larger than `maxDimension` on its long edge.
    static func normalized(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let size = image.size
        let scale = min(1, maxDimension / max(size.width, size.height))
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    /// The picture without black bars around it (a screenshot of a photo, a photo of a screen).
    /// Returns the image unchanged when there are none.
    static func withoutBars(_ image: UIImage) -> UIImage {
        let upright = normalized(image, maxDimension: 4000)
        guard let cg = upright.cgImage else { return image }
        let w = 160, h = max(8, Int(160 * CGFloat(cg.height) / CGFloat(max(cg.width, 1))))
        var luma = [UInt8](repeating: 0, count: w * h)
        let drawn = luma.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.interpolationQuality = .low
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn, let r = LetterBox.content(luma: luma, width: w, height: h) else { return image }
        // The grid's rows run top to bottom, like the image's pixels.
        let sx = CGFloat(cg.width) / CGFloat(w), sy = CGFloat(cg.height) / CGFloat(h)
        let rect = CGRect(x: CGFloat(r.x) * sx, y: CGFloat(r.y) * sy, width: CGFloat(r.width) * sx, height: CGFloat(r.height) * sy).integral
        return cg.cropping(to: rect).map { UIImage(cgImage: $0) } ?? image
    }

    static func barcodes(in cg: CGImage) -> [String] {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.ean13, .ean8, .upce, .code128, .code39, .itf14]
        try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([request])
        return (request.results ?? []).compactMap(\.payloadStringValue)
    }

    static func text(in cg: CGImage) -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false      // catalogue numbers aren't words
        try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([request])
        // Biggest text first: on a cover that's usually the artist and title.
        return (request.results ?? [])
            .sorted { $0.boundingBox.height > $1.boundingBox.height }
            .compactMap { $0.topCandidates(1).first?.string }
    }

    /// A photo sized for Gemini: big enough to read spines, small enough to send quickly on mobile data.
    static func geminiJPEG(_ image: UIImage) async -> Data? {
        await Task.detached(priority: .userInitiated) {
            ImageTools.normalized(image, maxDimension: 2400).jpegData(compressionQuality: 0.8)
        }.value
    }

    /// Gemini lists the items in one photo. Nil when it couldn't (no key, no signal, limit reached),
    /// with the reason.
    static func seenItems(_ image: UIImage, reader: SeenItems, kind: SeenItems.Kind) async -> (items: [SeenItem]?, error: String?) {
        guard let jpeg = await geminiJPEG(image) else { return (nil, nil) }
        do { return (try await reader.read(jpeg, kind: kind), nil) }
        catch is CancellationError { return (nil, "Gemini didn't finish reading · tap Read again") }
        catch let error as URLError where error.code == .cancelled || error.code == .timedOut {
            return (nil, "Gemini didn't finish reading · tap Read again")
        }
        catch { return (nil, error.localizedDescription) }
    }

    /// A flat-lay haul photo split into items, each with its own cropped image. With `seen` (Gemini's
    /// list of the items and where they are), its boxes are used; otherwise rectangles are detected.
    static func haulRead(_ image: UIImage, seen: [SeenItem]? = nil) async -> [(region: HaulRegion, crop: UIImage, seen: SeenItem?)] {
        await Task.detached(priority: .userInitiated) {
            let upright = ImageTools.normalized(image, maxDimension: 4000)
            guard let cg = upright.cgImage else { return [] }

            let rects = VNDetectRectanglesRequest()
            rects.maximumObservations = 40
            rects.minimumSize = 0.08                 // of the shorter side
            rects.minimumAspectRatio = 0.5           // cassettes (~0.63) up to square sleeves
            rects.maximumAspectRatio = 1.0
            rects.quadratureTolerance = 25           // photos aren't taken perfectly overhead
            rects.minimumConfidence = 0.5
            let codes = VNDetectBarcodesRequest()
            codes.symbologies = [.ean13, .ean8, .upce, .code128, .itf14]
            let text = VNRecognizeTextRequest()
            text.recognitionLevel = .accurate
            text.usesLanguageCorrection = false
            try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([rects, codes, text])

            func box(_ r: CGRect) -> Box { Box(x: r.minX, y: r.minY, width: r.width, height: r.height) }
            let codeList = (codes.results ?? []).compactMap { o in
                o.payloadStringValue.map { HaulLayout.Code(value: $0, box: box(o.boundingBox)) }
            }
            let lines = (text.results ?? []).compactMap { o in
                o.topCandidates(1).first.map {
                    TextLine(text: $0.string, midX: o.boundingBox.midX, midY: o.boundingBox.midY, height: o.boundingBox.height)
                }
            }

            let w = Double(cg.width), h = Double(cg.height)
            func crop(_ b: Box) -> UIImage {
                // Vision's origin is bottom-left; image pixels start top-left.
                let rect = CGRect(x: b.x * w, y: (1 - b.y - b.height) * h, width: b.width * w, height: b.height * h).integral
                return cg.cropping(to: rect).map { UIImage(cgImage: $0) } ?? upright
            }

            if let seen, !seen.isEmpty {
                // Gemini's boxes; the phone's barcodes and text go to the item they sit on.
                return seen.map { item in
                    let b = item.box ?? Box(x: 0, y: 0, width: 1, height: 1)
                    let inside = lines.filter { b.contains(x: $0.midX, y: $0.midY) }.sorted { $0.height > $1.height }
                    let region = HaulRegion(box: b,
                                            barcodes: codeList.filter { b.contains(x: $0.box.midX, y: $0.box.midY) }.map(\.value),
                                            text: inside.map(\.text).joined(separator: "\n"))
                    return (region, crop(b.grown(1.05)), item)
                }
            }

            let regions = HaulLayout.regions(rects: (rects.results ?? []).map { box($0.boundingBox) }, codes: codeList, lines: lines)
            return regions.map { r in (r, crop(r.box), nil) }
        }.value
    }

    /// A whole-photo read, to tell a single cover from a shelf.
    struct CoverRead: Sendable {
        let barcodes: [String]
        /// Biggest text first.
        let text: String
        /// Height of the biggest line, as a fraction of the photo's height.
        let biggestText: Double

        /// A barcode, or big lettering filling a good part of the frame (a shelf of spines is
        /// all small print).
        var looksLikeOneItem: Bool { !barcodes.isEmpty || biggestText >= 0.04 }
    }

    static func coverRead(_ image: UIImage) async -> CoverRead {
        await Task.detached(priority: .userInitiated) {
            guard let cg = ImageTools.normalized(image, maxDimension: 3000).cgImage else {
                return CoverRead(barcodes: [], text: "", biggestText: 0)
            }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([request])
            let results = (request.results ?? []).sorted { $0.boundingBox.height > $1.boundingBox.height }
            return CoverRead(barcodes: ImageTools.barcodes(in: cg),
                             text: results.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n"),
                             biggestText: Double(results.first?.boundingBox.height ?? 0))
        }.value
    }

    /// Text with positions, read in three orientations (upright, and spines reading up or down).
    /// One array per orientation, for `LibraryIndex.checkSpines`.
    ///
    /// Shelf photos hold dozens of thin spines, so the photo is read at full resolution and in
    /// overlapping strips (each spine's text stays whole within a strip), with the three
    /// orientations in parallel. `progress` goes from 0 to 1.
    static func spineLines(_ image: UIImage, progress: @escaping @Sendable (Double) -> Void = { _ in }) async -> [[TextLine]] {
        guard let cg = await Task.detached(priority: .userInitiated, operation: {
            ImageTools.normalized(image, maxDimension: 6000).cgImage
        }).value else { return [] }

        let orientations: [CGImagePropertyOrientation] = [.up, .right, .left]
        let strips = 5
        let counter = ProgressCounter(total: orientations.count * strips, report: progress)
        return await withTaskGroup(of: (Int, [TextLine]).self) { group in
            for (i, orientation) in orientations.enumerated() {
                group.addTask(priority: .userInitiated) {
                    (i, readStrips(cg, orientation: orientation, strips: strips, counter: counter))
                }
            }
            var result = Array(repeating: [TextLine](), count: orientations.count)
            for await (i, lines) in group { result[i] = lines }
            return result
        }
    }

    private static func readStrips(_ cg: CGImage, orientation: CGImagePropertyOrientation, strips: Int,
                                   counter: ProgressCounter) -> [TextLine] {
        var lines: [TextLine] = []
        let step = 1.0 / Double(strips)
        let pad = step * 0.25
        for s in 0..<strips {
            // Vision's region of interest is normalised, origin bottom-left, in the oriented image.
            let start = max(0, Double(s) * step - pad)
            let end = min(1, Double(s + 1) * step + pad)
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            request.minimumTextHeight = 0
            request.regionOfInterest = CGRect(x: 0, y: start, width: 1, height: end - start)
            try? VNImageRequestHandler(cgImage: cg, orientation: orientation, options: [:]).perform([request])
            for obs in request.results ?? [] {
                guard let c = obs.topCandidates(1).first, c.confidence > 0.3 else { continue }
                let b = obs.boundingBox
                let midY = start + Double(b.midY) * (end - start)
                lines.append(TextLine(text: c.string, midX: Double(b.midX), midY: 1 - midY,
                                      height: Double(b.height) * (end - start)))
            }
            counter.tick()
        }
        return dedupe(lines)
    }

    /// Overlapping strips read the same text twice; keep one copy.
    private static func dedupe(_ lines: [TextLine]) -> [TextLine] {
        var kept: [TextLine] = []
        for line in lines {
            let key = line.text.lowercased().filter { $0.isLetter || $0.isNumber }
            let duplicate = kept.contains { k in
                k.text.lowercased().filter { $0.isLetter || $0.isNumber } == key
                    && abs(k.midY - line.midY) < max(k.height, line.height)
                    && abs(k.midX - line.midX) < 0.1
            }
            if !duplicate { kept.append(line) }
        }
        return kept
    }

    /// Barcodes and text from all photos, read on the phone (free).
    static func onDeviceEvidence(_ photos: [CapturedPhoto], format: MediaFormat) async -> Evidence {
        await Task.detached(priority: .userInitiated) {
            var codes: [String] = []
            var lines: [String] = []
            for p in photos {
                guard let cg = ImageTools.normalized(p.image, maxDimension: 3000).cgImage else { continue }
                codes += ImageTools.barcodes(in: cg)
                lines += ImageTools.text(in: cg)
            }
            return Evidence(format: format, barcodes: Array(Set(codes)), ocrText: lines.joined(separator: "\n"))
        }.value
    }

    /// Text read from extra photos (e.g. a runout close-up).
    static func onDeviceText(_ photos: [CapturedPhoto]) async -> String {
        await Task.detached(priority: .userInitiated) {
            photos.compactMap { ImageTools.normalized($0.image, maxDimension: 3000).cgImage }
                .flatMap { ImageTools.text(in: $0) + ImageTools.barcodes(in: $0) }
                .joined(separator: "\n")
        }.value
    }

    /// Small JPEGs for the optional Claude read: 1,280 px keeps each photo to roughly 1,600 tokens.
    static func photoInputs(_ photos: [CapturedPhoto]) async -> [PhotoInput] {
        await Task.detached(priority: .userInitiated) {
            photos.map { PhotoInput(label: $0.label, jpeg: ImageTools.normalized($0.image, maxDimension: 1280).jpegData(compressionQuality: 0.75) ?? Data()) }
        }.value
    }
}

/// Thread-safe progress tally for the parallel text reading.
final class ProgressCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var done = 0
    let total: Int
    let report: @Sendable (Double) -> Void
    init(total: Int, report: @escaping @Sendable (Double) -> Void) { self.total = total; self.report = report }
    func tick() {
        lock.lock(); done += 1; let value = Double(done) / Double(total); lock.unlock()
        report(value)
    }
}
