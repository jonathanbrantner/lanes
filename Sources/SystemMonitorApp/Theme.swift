import SwiftUI

/// Shared spacing, corner radii and text sizes, so every card looks like part of one family.
/// Radii are concentric: a card (10) holds boxes (6) that hold charts (4, the smallest we use).
enum Theme {
    /// Padding inside every card, tile and row group.
    static let cardPadding: CGFloat = 10
    /// Outer corner radius of cards, tiles and rows.
    static let cardRadius: CGFloat = 10
    /// Boxes and small controls inside or beside cards (cores, sensors, icon toggles).
    static let boxRadius: CGFloat = 6
    /// Charts and bars, the innermost shapes.
    static let innerRadius: CGFloat = 4
    /// Background of a card on the popover.
    static let cardFill = Color.primary.opacity(0.06)

    /// Smallest text in the app (Mac captions are 10 pt, so this is one point above).
    static let caption = Font.system(size: 11)
    static let captionBold = Font.system(size: 11, weight: .semibold)
    static let captionMono = Font.system(size: 11, design: .monospaced)
}

/// Small group titles ("Display", "Busiest apps"): sentence case, not all caps.
struct GroupTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(Theme.captionBold).foregroundStyle(.secondary)
    }
}
