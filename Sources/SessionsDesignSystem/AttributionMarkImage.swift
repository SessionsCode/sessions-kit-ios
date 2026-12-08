import SwiftUI

/// A traffic source's mark — the API's `AttributionMark`, worked out by the
/// server so every client draws the same one. Brand marks are the networks'
/// own logos in one colour (Simple Icons, CC0, in `AttributionMarks.xcassets`);
/// the rest are the platform's own symbols. Always drawn beside a label, so it
/// is hidden from assistive technologies: the label carries the meaning.
///
/// Takes the raw enum value so a mark a newer server adds still draws (as a
/// link); nil is the "Not tracked" row.
public struct AttributionMarkImage: View {
    private let mark: String?
    private let size: CGFloat

    public init(mark: String?, size: CGFloat = 18) {
        self.mark = mark
        self.size = size
    }

    /// The brand marks drawn from the asset catalog.
    public static let brandMarks: Set<String> = [
        "google", "facebook", "instagram", "tiktok", "pinterest",
        "snapchat", "x", "reddit", "youtube", "threads",
    ]

    public var body: some View {
        content
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var content: some View {
        if let mark, Self.brandMarks.contains(mark) {
            // Each logo carries its own optical scale and margin on its 24
            // grid (`attributionMarks.ts`), so it fills the box as drawn.
            Image("mark-\(mark)", bundle: .module)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
        } else if mark == "sessions" {
            SessionsMonochromeMark()
                .scaleEffect(1.3)
        } else {
            // A symbol drawn at a point size, not stretched to the box: at
            // ~80% of the box its ink matches a brand logo's at the same
            // nominal size. The thin link glyph gets a little more so a
            // flyer or link never reads smaller than a social logo.
            let symbol = Self.symbol(for: mark)
            Image(systemName: symbol)
                .font(.system(size: size * Self.symbolScale(symbol), weight: .medium))
                .imageScale(.medium)
        }
    }

    /// The symbol's point size, as a share of the box.
    static func symbolScale(_ symbol: String) -> CGFloat {
        switch symbol {
        case "link": 0.86
        case "envelope", "message": 0.78
        default: 0.8
        }
    }

    /// The mark as a plain `Image`, for places that only draw images — a
    /// menu item's icon. Template-rendered, so it takes the item's colour.
    public static func image(for mark: String?) -> Image {
        if let mark, brandMarks.contains(mark) {
            return Image("mark-\(mark)", bundle: .module).renderingMode(.template)
        }
        return Image(systemName: mark == "sessions" ? "s.circle" : symbol(for: mark))
    }

    /// The SF Symbol for a generic mark.
    static func symbol(for mark: String?) -> String {
        switch mark {
        case "search": "magnifyingglass"
        case "email": "envelope"
        case "sms": "message"
        case "globe": "globe"
        case "flyer": "qrcode"
        case "direct": "cursorarrow"
        case nil: "circle.dashed"
        default: "link"
        }
    }
}

/// The Sessions S in one colour: its three lanes, filled with the
/// foreground style.
private struct SessionsMonochromeMark: View {
    var body: some View {
        ZStack {
            ForEach(SessionsMarkArt.lanes.indices, id: \.self) { index in
                MarkLane(points: SessionsMarkArt.lanes[index])
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

private struct MarkLane: Shape {
    let points: [CGPoint]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: CGPoint(x: rect.minX + first.x * rect.width, y: rect.minY + first.y * rect.height))
        for point in points.dropFirst() {
            path.addLine(to: CGPoint(x: rect.minX + point.x * rect.width, y: rect.minY + point.y * rect.height))
        }
        path.closeSubpath()
        return path
    }
}
