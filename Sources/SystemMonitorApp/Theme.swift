import SwiftUI
import AppKit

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

/// The panel's width and tallest allowed height, worked out from the screen it opens on, so it
/// never reaches off a small display and does not look lost on a large one.
struct PanelMetrics {
    var width: CGFloat
    var maxHeight: CGFloat

    /// 320 pt wide, no height limit: used for README pictures.
    static let standard = PanelMetrics(width: 320, maxHeight: .infinity)

    /// About a fifth of the screen's visible width, between 300 and 380 pt, and never wider than the screen
    /// minus a margin. Height is the visible frame (below the menu bar and notch, above the Dock) minus room
    /// for the popover arrow and a margin.
    static func forScreen(_ screen: NSScreen?) -> PanelMetrics {
        guard let visible = (screen ?? NSScreen.main)?.visibleFrame else { return PanelMetrics(width: 320, maxHeight: 600) }
        let width = min(max(visible.width * 0.22, 300), 380, max(visible.width - 24, 240))
        let height = max(visible.height - 40, 240)
        return PanelMetrics(width: width.rounded(), maxHeight: height.rounded())
    }
}

/// Content that is as tall as it needs, up to `maxHeight`, and scrolls beyond that.
struct FitScroll<Content: View>: View {
    let maxHeight: CGFloat
    @ViewBuilder var content: Content
    @State private var height: CGFloat = 0

    var body: some View {
        if maxHeight == .infinity {
            content
        } else {
            ScrollView(.vertical) {
                content.background(GeometryReader { Color.clear.preference(key: ContentHeightKey.self, value: $0.size.height) })
            }
            .frame(height: height > 0 ? min(height, maxHeight) : min(320, maxHeight))
            .onPreferenceChange(ContentHeightKey.self) { height = $0 }
        }
    }
}

private struct ContentHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
