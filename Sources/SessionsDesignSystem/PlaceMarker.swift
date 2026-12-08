import SwiftUI

/// A location's marker colour: the dot that leads its name in the hero's
/// place line, the place sheet, the all-locations schedule and the About
/// page, so a studio is recognisable wherever it's listed. The web's
/// `locationMarkerColor`.
public struct PlaceMarker: Sendable, Hashable {
    /// Gamma-encoded sRGB channels, 0–255.
    public let red: Int
    public let green: Int
    public let blue: Int

    public init(red: Int, green: Int, blue: Int) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// The marker hues, in the order locations take them (the web's
    /// `LOCATION_MARKER_HUES`): red, green, blue, amber, violet, teal, olive,
    /// rose. Past eight they repeat.
    static let hues: [Double] = [25, 160, 265, 75, 320, 205, 120, 350]

    /// The marker for the location at `index` in the business's location
    /// list — `oklch(0.64 0.13 hues[index mod 8])`, clipped per channel to
    /// sRGB: 3:1 or better against white and near-black.
    public static func location(index: Int) -> PlaceMarker {
        let count = hues.count
        let hue = hues[((index % count) + count) % count]
        let rgb = MonogramColor.oklchToRgb(.init(lightness: 0.64, chroma: 0.13, hue: hue))
        return PlaceMarker(red: rgb.red, green: rgb.green, blue: rgb.blue)
    }

    public var color: Color {
        Color(.sRGB, red: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255)
    }
}

/// A location's marker dot (the web's `PlaceDot`): its colour with a hairline
/// ring, or a faint blank in the ink when it has none.
public struct PlaceDot: View {
    private let marker: PlaceMarker?
    private let ink: Color
    @ScaledMetric private var size: CGFloat

    /// `ink` is the text colour the dot sits among; its ring and the blank
    /// dot are drawn from it.
    public init(_ marker: PlaceMarker?, size: CGFloat = 10, ink: Color = .primary) {
        self.marker = marker
        self.ink = ink
        _size = ScaledMetric(wrappedValue: size, relativeTo: .caption)
    }

    public var body: some View {
        Circle()
            .fill(marker?.color ?? ink.opacity(0.3))
            .overlay(Circle().strokeBorder(ink.opacity(0.12), lineWidth: 1))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// "● Downtown": where a schedule row's session is on a page that spans
/// several locations — the location's colour dot and short name. The web's
/// `CalendarEntryDetail` `place`.
public struct PublicPlaceLabel: View {
    private let name: String
    private let marker: PlaceMarker?
    private let color: Color

    /// `color` is the name's ink: subdued, or the primary text on a tinted
    /// row (a booked row's wash), where subdued grey drops under 4.5:1.
    public init(name: String, marker: PlaceMarker?, color: Color = .sessionsSubduedText) {
        self.name = name
        self.marker = marker
        self.color = color
    }

    public var body: some View {
        HStack(spacing: SessionsSpacing.xs + 2) {
            PlaceDot(marker, size: 8)
            Text(name)
                .lineLimit(1)
        }
        .font(SessionsTypography.caption)
        .foregroundStyle(color)
    }
}
