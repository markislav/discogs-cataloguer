import SwiftUI
import UIKit

/// Christine's Crate palette, taken from her music corner: warm near-black and neon at night,
/// record-sleeve cream by day. Every colour adapts to light and dark mode.
enum Theme {
    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }

    static let background = dynamic(light: 0xFBF6EE, dark: 0x141114)
    static let card = dynamic(light: 0xFFFFFF, dark: 0x221C22)
    static let raised = dynamic(light: 0xF3ECE2, dark: 0x2C242C)   // small buttons, fields
    static let ink = dynamic(light: 0x241B22, dark: 0xF6EFE6)

    /// Neon pink: the app's accent, and "picks for you".
    static let accent = dynamic(light: 0xE0357F, dark: 0xFF4FA3)
    /// Pikachu yellow: wantlist finds.
    static let wanted = dynamic(light: 0xC99700, dark: 0xFFD23F)
    /// Mint: already in the collection.
    static let owned = dynamic(light: 0x2FA57A, dark: 0x7EE0B5)
    /// Cyan: same album, another pressing.
    static let otherPressing = dynamic(light: 0x1C9AA3, dark: 0x3FE0E8)
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension View {
    /// Warm background behind lists and forms, with cream/plum cards.
    func crateBackground() -> some View {
        scrollContentBackground(.hidden).background(Theme.background.ignoresSafeArea())
    }

    /// Small monospaced capitals for formats, years and catalogue numbers, like a cassette J-card.
    func jCard() -> some View {
        font(.caption2.monospaced().weight(.medium)).textCase(.uppercase).foregroundStyle(.secondary)
    }
}

/// A soft gold glow and slow shimmer for wantlist finds. Still when Reduce Motion is on.
struct WantedGlow: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = -1

    func body(content: Content) -> some View {
        content
            .overlay {
                if !reduceMotion {
                    GeometryReader { geo in
                        LinearGradient(colors: [.clear, Theme.wanted.opacity(0.35), .clear],
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(width: geo.size.width * 0.5)
                            .offset(x: phase * geo.size.width * 1.5)
                            .blendMode(.plusLighter)
                    }
                    .allowsHitTesting(false)
                    .clipped()
                }
            }
            .listRowBackground(
                RoundedRectangle(cornerRadius: 12)
                    .fill(Theme.wanted.opacity(0.12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.wanted.opacity(0.6), lineWidth: 1))
                    .shadow(color: Theme.wanted.opacity(0.35), radius: 8)
            )
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: false).delay(0.4)) { phase = 1.2 }
            }
    }
}
