import UIKit

/// Takes a photo from another of the owner's apps, when it spots a crate of records.
/// That app puts the photo on the clipboard and opens `christinescrate://check-photo`; the link
/// itself carries nothing. iOS asks before letting Crate paste.
@MainActor
enum PhotoHandoff {
    static func accepts(_ url: URL) -> Bool { url.scheme == "christinescrate" && url.host() == "check-photo" }

    static func take() -> CapturedPhoto? {
        guard UIPasteboard.general.hasImages, let image = UIPasteboard.general.image else { return nil }
        return CapturedPhoto(label: "Shelf", image: image)
    }
}
