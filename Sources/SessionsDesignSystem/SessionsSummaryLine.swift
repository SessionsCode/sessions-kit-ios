import SwiftUI

/// What leads a line of a checkout's itemization, so no line is bare text —
/// the web `PaymentSummary` line's `image` or `method` slot.
public enum SessionsSummaryArt: Hashable, Sendable {
    /// The session's or activity's photo; with none, a calendar tile.
    case photo(URL?, thumbHash: String? = nil)
    /// A person: the instructor leading a class, or each place's guest.
    case person(name: String, url: URL? = nil, thumbHash: String? = nil)
    /// A card payment or refund, as its brand's own little card ("visa",
    /// "mastercard", "amex"); a plain card when the brand isn't known.
    case card(brand: String?)
    /// A pass or membership, bought or spent, as a mini copy of its wallet
    /// card: its artwork, else the brand's colour with the business's mark.
    case product(name: String, url: URL? = nil)
    /// A gift card paying or taking a refund.
    case giftCard
    /// Money handed over outside Sessions (cash, a terminal of the
    /// business's own): a refund staff give back in person.
    case cash
}

/// One person under a line — a guest a place is for — drawn as a small avatar
/// in a stack, with their names after it: the web's `detailPeople`.
public struct SessionsSummaryPerson: Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let url: URL?
    public let thumbHash: String?

    public init(id: String, name: String, url: URL? = nil, thumbHash: String? = nil) {
        self.id = id
        self.name = name
        self.url = url
        self.thumbHash = thumbHash
    }
}

/// One line of a checkout's itemization: its picture — the session's photo,
/// a person, a card's brand, a pass's mini card — then what it is and a quiet
/// detail ("2 × $28.00"), the people it is for, and its amount trailing. The
/// web `PaymentSummary` line with its `image` or `method`.
public struct SessionsSummaryLine: View {
    public enum Tone: Sendable {
        case normal
        /// Money coming back or off, in the positive colour.
        case credit
        /// Taken off by something else ("Covered"), subdued.
        case subdued
    }

    @Environment(\.brandTheme) private var brand

    private let label: String
    private let value: String?
    private let detail: String?
    private let detailTone: Color?
    private let art: SessionsSummaryArt
    private let people: [SessionsSummaryPerson]
    private let tone: Tone

    public init(
        _ label: String,
        value: String?,
        detail: String? = nil,
        detailColor: Color? = nil,
        art: SessionsSummaryArt,
        people: [SessionsSummaryPerson] = [],
        tone: Tone = .normal
    ) {
        self.label = label
        self.value = value
        self.detail = detail
        self.detailTone = detailColor
        self.art = art
        self.people = people
        self.tone = tone
    }

    public var body: some View {
        HStack(alignment: .top, spacing: SessionsSpacing.sm) {
            SessionsSummaryArtView(art: art)
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(SessionsTypography.rowTitle)
                    .foregroundStyle(brand.surfacePrimaryText)
                if let detail {
                    Text(detail)
                        .font(SessionsTypography.caption)
                        .foregroundStyle(detailTone ?? Color.sessionsSubduedText)
                }
                if !people.isEmpty {
                    HStack(spacing: 6) {
                        // Overlapping by a sixth, so each avatar's initials
                        // stay whole ("G2", not "G:").
                        HStack(spacing: -3) {
                            ForEach(people.prefix(3)) { person in
                                Avatar(name: person.name, url: person.url, thumbHash: person.thumbHash, size: 18)
                                    .overlay { Circle().stroke(brand.surfaceSecondaryBackground, lineWidth: 1.5) }
                            }
                        }
                        .accessibilityHidden(true)
                        Text(people.map(\.name).joined(separator: " · "))
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsSubduedText)
                            .lineLimit(2)
                    }
                    .padding(.top, 2)
                }
            }
            Spacer(minLength: SessionsSpacing.sm)
            if let value {
                Text(value)
                    .font(SessionsTypography.rowSubtitle)
                    .monospacedDigit()
                    .foregroundStyle(valueColor)
                    .contentTransition(.numericText())
                    .fixedSize()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var valueColor: Color {
        switch tone {
        case .normal: brand.surfacePrimaryText
        case .credit: brand.positiveColor
        case .subdued: Color.sessionsSubduedText
        }
    }
}

/// A summary line's picture, every kind in the same 40-point slot so the
/// labels line up down the list. Decorative: the line names what it is.
public struct SessionsSummaryArtView: View {
    let art: SessionsSummaryArt

    @Environment(\.brandTheme) private var brand

    public init(art: SessionsSummaryArt) {
        self.art = art
    }

    public var body: some View {
        Group {
            switch art {
            case .photo(let url, let thumbHash):
                if let url {
                    Avatar(name: nil, url: url, thumbHash: thumbHash, size: 40, rounded: true)
                } else {
                    RoundedRectangle(cornerRadius: Avatar.roundedCornerRadius(size: 40, radii: brand.radii), style: .continuous)
                        .fill(brand.accentColor.opacity(0.14))
                        .overlay {
                            Image(systemName: "calendar")
                                .font(.system(size: 17, weight: .medium))
                                .foregroundStyle(brand.accentTextColor)
                        }
                        .frame(width: 40, height: 40)
                }
            case .person(let name, let url, let thumbHash):
                Avatar(name: name, url: url, thumbHash: thumbHash, size: 40)
            case .card(let cardBrand):
                SessionsCardBrandTile(brand: cardBrand)
                    .frame(width: 40, height: 40)
            case .product(let name, let url):
                productTile(name: name, url: url)
                    .frame(width: 40, height: 40)
            case .giftCard:
                tile {
                    LinearGradient(colors: [brand.accentColor, brand.accentColor.opacity(0.65)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "gift.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(brand.accentOnColor)
                }
                .frame(width: 40, height: 40)
            case .cash:
                tile {
                    LinearGradient(colors: [brand.positiveColor, brand.positiveColor.opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "banknote.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 40, height: 40)
            }
        }
        .accessibilityHidden(true)
    }

    private func productTile(name: String, url: URL?) -> some View {
        tile {
            LinearGradient(colors: [brand.accentColor, brand.accentColor.opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing)
            if let url {
                Avatar(name: name, url: url, size: 40, rounded: true)
                    .frame(width: 40, height: 26)
                    .clipped()
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    Text(Avatar.initials(for: name))
                        .font(.system(size: 8, weight: .bold, design: .rounded))
                        .foregroundStyle(brand.accentOnColor)
                    Spacer(minLength: 0)
                    Capsule()
                        .fill(brand.accentOnColor.opacity(0.85))
                        .frame(width: 17, height: 2)
                }
                .padding(.leading, 5)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }

    /// A wallet card's shape, 40 × 26, as the web's payment tiles.
    private func tile<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: brand.radii.nested.xs, style: .continuous)
        return ZStack { content() }
            .frame(width: 40, height: 26)
            .clipShape(shape)
            .overlay { shape.strokeBorder(.white.opacity(0.18), lineWidth: 1) }
    }
}

/// A card as its brand's own little card: Visa's blue with its wordmark,
/// Mastercard's two circles on ink, Amex's blue; any other card in ink with a
/// card glyph. The web's `PaymentCardTile`.
public struct SessionsCardBrandTile: View {
    let brand: String?

    @Environment(\.brandTheme) private var theme

    public init(brand: String?) {
        self.brand = brand
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: theme.radii.nested.xs, style: .continuous)
        ZStack {
            switch brand?.lowercased() {
            case "visa":
                LinearGradient(colors: [Color(red: 0.10, green: 0.20, blue: 0.62), Color(red: 0.05, green: 0.11, blue: 0.40)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Text("VISA")
                    .font(.system(size: 9.5, weight: .heavy).italic())
                    .foregroundStyle(.white)
            case "mastercard":
                LinearGradient(colors: [Color(white: 0.22), Color(white: 0.08)], startPoint: .topLeading, endPoint: .bottomTrailing)
                HStack(spacing: -5) {
                    Circle().fill(Color(red: 0.92, green: 0.0, blue: 0.11))
                    Circle().fill(Color(red: 0.97, green: 0.62, blue: 0.11)).opacity(0.9)
                }
                .frame(height: 13)
            case "amex", "american_express", "american express":
                LinearGradient(colors: [Color(red: 0.0, green: 0.44, blue: 0.80), Color(red: 0.0, green: 0.31, blue: 0.62)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Text("AMEX")
                    .font(.system(size: 8, weight: .heavy))
                    .foregroundStyle(.white)
            default:
                LinearGradient(colors: [Color(white: 0.22), Color(white: 0.08)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "creditcard.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
            }
        }
        .frame(width: 40, height: 26)
        .clipShape(shape)
        .overlay { shape.strokeBorder(.white.opacity(0.18), lineWidth: 1) }
        .accessibilityHidden(true)
    }
}
