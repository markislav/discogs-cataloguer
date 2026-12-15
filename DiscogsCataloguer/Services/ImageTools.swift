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
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    }

    /// Text with positions, read in three orientations (upright, and spines reading up or down).
    /// One array per orientation, for `LibraryIndex.checkSpines`.
    static func spineLines(_ image: UIImage) async -> [[TextLine]] {
        await Task.detached(priority: .userInitiated) {
            guard let cg = ImageTools.normalized(image, maxDimension: 3000).cgImage else { return [] }
            return [CGImagePropertyOrientation.up, .right, .left].map { orientation in
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = false
                request.minimumTextHeight = 0.012
                try? VNImageRequestHandler(cgImage: cg, orientation: orientation, options: [:]).perform([request])
                return (request.results ?? []).compactMap { obs -> TextLine? in
                    guard let c = obs.topCandidates(1).first, c.confidence > 0.3 else { return nil }
                    let b = obs.boundingBox
                    return TextLine(text: c.string, midX: Double(b.midX), midY: Double(1 - b.midY), height: Double(b.height))
                }
            }
        }.value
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
