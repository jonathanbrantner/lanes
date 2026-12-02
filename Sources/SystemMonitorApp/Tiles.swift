import SwiftUI

/// What one tile on the main panel shows. Built by PanelView from the live data.
struct TileData: Identifiable {
    let id: MonitorItem
    let symbol: String
    let name: String
    let color: Color
    let big: String
    let small: String
    /// For drives: read and write speeds, drawn with the menu bar's blue down and orange up arrows.
    var rates: (read: String, write: String)?
    /// Top right corner: a temperature, or a warning such as memory pressure.
    var corner: String?
    var cornerColor: Color = .red
    /// Right of the drive speeds when there is room, e.g. "412 GB free".
    var footnote: String?
    /// 0...1 values for the little graph.
    let history: [Double]
    /// 0...1 fill for the bar shown when there is no history (Batteries).
    var fraction: Double?
    /// One line per entry (name, value), for tiles that list several things (Batteries).
    var lines: [(String, String)] = []
}

/// One tile: name and corner text, a big number, a small caption and a little graph.
/// Clicking it opens that item's full section.
struct Tile: View {
    let data: TileData
    /// Nil for tiles that have nothing more to show.
    var action: (() -> Void)?

    var body: some View {
        if let action {
            Button(action: action) { content }.buttonStyle(CardButtonStyle(radius: Theme.cardRadius))
        } else {
            content
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Image(systemName: data.symbol).font(.system(size: 11)).foregroundStyle(data.color)
                Text(data.name).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 2)
                if let corner = data.corner {
                    Text(corner).font(Theme.captionMono).foregroundStyle(data.cornerColor).lineLimit(1).fixedSize()
                }
                if action != nil {
                    Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary)
                }
            }
            Text(data.big).font(.system(size: 20, weight: .semibold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
            if let rates = data.rates {
                let speeds = HStack(spacing: 8) {
                    HStack(spacing: 2) {
                        Text("↓").foregroundStyle(Color(nsColor: .systemBlue))
                        Text(rates.read).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 2) {
                        Text("↑").foregroundStyle(Color(nsColor: .systemOrange))
                        Text(rates.write).foregroundStyle(.secondary)
                    }
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        speeds
                        if let footnote = data.footnote { Spacer(minLength: 2); Text(footnote).foregroundStyle(.secondary) }
                    }
                    speeds
                }
                .font(.system(size: 11, weight: .medium)).lineLimit(1)
            } else if !data.lines.isEmpty {
                VStack(spacing: 1) {
                    ForEach(data.lines.indices.prefix(4), id: \.self) { i in
                        HStack(spacing: 4) {
                            Text(data.lines[i].0).lineLimit(1).truncationMode(.tail)
                            Spacer(minLength: 2)
                            Text(data.lines[i].1).monospacedDigit()
                        }
                    }
                }
                .font(Theme.caption).foregroundStyle(.secondary)
            } else {
                Text(data.small).font(Theme.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            if data.history.count < 2, let fraction = data.fraction {
                // Items without a history (Batteries) show how full they are.
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: Theme.innerRadius).fill(Color.primary.opacity(0.12))
                        RoundedRectangle(cornerRadius: Theme.innerRadius).fill(fraction <= 0.2 ? Color.red : Color.green)
                            .frame(width: max(4, geo.size.width * CGFloat(min(max(fraction, 0), 1))))
                    }
                }
                .frame(height: 10).frame(height: 28)
            } else {
                HistoryChart(values: data.history, color: data.color).frame(height: 28)
            }
        }
        .padding(Theme.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
        .contentShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
    }
}

/// The same data as one compact row (Settings > Panel > Rows): icon, name, number, and an arrow if it opens.
struct ListRow: View {
    let data: TileData
    var action: (() -> Void)?

    var body: some View {
        if let action { Button(action: action) { content }.buttonStyle(CardButtonStyle(radius: Theme.cardRadius)) } else { content }
    }

    private var content: some View {
        HStack(spacing: 8) {
            Image(systemName: data.symbol).font(.system(size: 12)).foregroundStyle(data.color).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(data.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                if let rates = data.rates {
                    Text("↓ \(rates.read)  ↑ \(rates.write)").font(Theme.caption).foregroundStyle(.secondary).lineLimit(1)
                } else if !data.small.isEmpty {
                    Text(data.small).font(Theme.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            if let corner = data.corner, corner.contains("°") {
                Text(corner).font(Theme.captionMono).foregroundStyle(data.cornerColor)
            }
            Text(data.big).font(.system(size: 14, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            if action != nil {
                Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary)
            } else {
                Color.clear.frame(width: 8)
            }
        }
        .padding(.horizontal, Theme.cardPadding).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
        .contentShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
    }
}

/// A small box for one core or one sensor: its name, its value and its own little graph.
struct MiniBox: View {
    let title: String
    let value: String
    let history: [Double]
    let color: Color
    /// Hover readout; set for boxes on an expanded page.
    var scrub: ScrubReadout?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 2) {
                Text(title).font(Theme.captionMono).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 2)
                Text(value).font(.system(size: 11, weight: .semibold, design: .monospaced)).lineLimit(1)
            }
            HistoryChart(values: history, color: color, scrub: scrub).frame(height: 22)
        }
        .padding(6)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: Theme.boxRadius))
    }
}

/// Hover, pressed and keyboard focus feedback for tiles and rows that open a page.
struct CardButtonStyle: ButtonStyle {
    let radius: CGFloat
    @State private var hovering = false
    @Environment(\.isFocused) private var focused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay {
                RoundedRectangle(cornerRadius: radius)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.10 : (hovering ? 0.06 : 0)))
                    .allowsHitTesting(false)
            }
            .overlay {
                RoundedRectangle(cornerRadius: radius)
                    .strokeBorder(Color.accentColor, lineWidth: 2)
                    .opacity(focused ? 1 : 0)
                    .allowsHitTesting(false)
            }
            .onHover { hovering = $0 }
    }
}
