import UIKit
import Vision
import CatalogCore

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

    /// Decodes product barcodes (EAN/UPC) in the image using Vision.
    static func barcodes(in image: UIImage) -> [String] {
        guard let cg = image.cgImage else { return [] }
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.ean13, .ean8, .upce, .code128, .code39, .itf14]
        do {
            try VNImageRequestHandler(cgImage: cg, options: [:]).perform([request])
        } catch { return [] }
        let payloads = (request.results ?? []).compactMap(\.payloadStringValue)
        return Array(Set(payloads)).sorted()
    }

    /// Prepares a captured photo for Claude: upright, ≤1568 px (Claude's useful maximum), JPEG,
    /// plus any barcodes decoded from a higher-resolution copy.
    static func photoInput(_ photo: CapturedPhoto) -> PhotoInput {
        let forBarcode = normalized(photo.image, maxDimension: 2600)
        let forClaude = normalized(photo.image, maxDimension: 1568)
        let jpeg = forClaude.jpegData(compressionQuality: 0.82) ?? Data()
        return PhotoInput(label: photo.label, jpeg: jpeg, barcodes: barcodes(in: forBarcode))
    }

    static func photoInputs(_ photos: [CapturedPhoto]) async -> [PhotoInput] {
        await Task.detached(priority: .userInitiated) { photos.map(photoInput) }.value
    }
}
