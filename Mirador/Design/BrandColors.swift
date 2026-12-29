import SwiftUI

// The brand's colours, in Mirador's own theme or in the one picked (`ThemeColors`), as the
// Mac's `primary()` and `primary_button()`: each one flat colour.

nonisolated extension UIColor {
    /// The brand's colour, for what carries it without words (a ring, a progress bar).
    static let brand = branded(mirador: 0x8B7CFF) { $0.brand }
    /// The kit's primary Button (iOS/Button, Kind=Primary), Send and Compose: deeper, for its
    /// white words.
    static let brandButton = branded(mirador: 0x6E5CF6) { $0.button }
    /// What turns or slides while Mirador works (the first-sync card's bar, pull to refresh's
    /// ring): the brand's colour, or in Mono, where that is dark grey, the text colour, as the
    /// Mac's `bar_fill`.
    static let working = UIColor { traits in
        (traits.themeColors == .mono ? textPrimary : brand).resolvedColor(with: traits)
    }
}

extension ShapeStyle where Self == Color {
    static var brandButton: Color { Color(uiColor: .brandButton) }
    static var working: Color { Color(uiColor: .working) }
}
