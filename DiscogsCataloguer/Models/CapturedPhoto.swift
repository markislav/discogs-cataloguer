import UIKit

/// Suggested shots, in the order a discographer would want them.
enum ShotKind: String, CaseIterable, Identifiable {
    case front = "Front cover"
    case back = "Back cover"
    case labelA = "Label / disc – side A"
    case labelB = "Label / disc – side B"
    case runout = "Runout / matrix / disc hub"
    case barcode = "Barcode close-up"
    case extra = "Other (spine, obi, J-card, insert)"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .front: return "photo"
        case .back: return "photo.on.rectangle"
        case .labelA, .labelB: return "record.circle"
        case .runout: return "circle.dashed"
        case .barcode: return "barcode"
        case .extra: return "plus.rectangle.on.rectangle"
        }
    }

    var tip: String {
        switch self {
        case .front: return "Whole cover, flat and square-on."
        case .back: return "Make sure the catalogue number and small print are sharp."
        case .labelA, .labelB: return "Fill the frame with the centre label or the printed side of the disc."
        case .runout: return "Vinyl: the dead wax between label and grooves, angled to catch the light. CD: the clear inner ring."
        case .barcode: return "Close and sharp; the app also reads it on-device."
        case .extra: return "Anything with extra text: spine, obi strip, J-card, hype sticker, inner sleeve."
        }
    }
}

struct CapturedPhoto: Identifiable {
    let id = UUID()
    let label: String
    let image: UIImage
}
