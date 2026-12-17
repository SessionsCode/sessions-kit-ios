import SwiftUI

/// What a product card is made of, whatever its size: the face (the
/// business's accent, or the product's own art), the business's mark, and
/// what kind of product it is. Shared by ``ProductCardFace`` (full size) and
/// ``ProductMiniCard`` (one small card everywhere a product is a detail on
/// a row), so a pass reads as the same object on every screen — the web's
/// `ProductCardFace` and `ProductMiniCard`.
public enum ProductCardKind: Sendable, Hashable {
    case pass, membership, giftCard, other
}

/// The business a card is issued by: its icon (drawn bare as the card's
/// mark) and its accent, the card's face. A list spanning businesses (Go's
/// purchases) passes each one's own; elsewhere the accent is the page's.
public struct ProductCardIssuer: Sendable, Hashable {
    public let name: String
    public let iconURL: URL?
    /// `#RRGGBB`; nil takes the surrounding brand's accent.
    public let accentHex: String?

    public init(name: String, iconURL: URL?, accentHex: String? = nil) {
        self.name = name
        self.iconURL = iconURL
        self.accentHex = accentHex
    }
}

/// A pass drawn as a ticket: a stub inside the card, past a perforation,
/// holding a punch ring per visit and when it runs out.
public struct ProductCardTicket: Sendable, Hashable {
    /// Rings on the stub, one per visit; nil (or over 20) draws none.
    public let punches: Int?
    /// Visits used: punched clean through, so the rings left are what's left.
    public let used: Int
    /// "EXPIRES" over "Jun 3, 2027" ("VALID FOR" / "6 months" when it counts
    /// from the first class).
    public let expiresLabel: String?
    public let expiresValue: String?

    public init(punches: Int?, used: Int = 0, expiresLabel: String? = nil, expiresValue: String? = nil) {
        self.punches = punches.flatMap { $0 > 0 && $0 <= 20 ? $0 : nil }
        self.used = max(0, used)
        self.expiresLabel = expiresLabel
        self.expiresValue = expiresValue
    }
}

// MARK: - Images

extension URL {
    /// Resolved against `origin` when the API sent it host-relative
    /// (`/assets/images/…`), which an image view can't load on its own.
    func resolved(against origin: URL?) -> URL {
        guard scheme == nil, let origin else { return self }
        return URL(string: relativeString, relativeTo: origin)?.absoluteURL ?? self
    }
}

// MARK: - Colour

enum ProductCardPaint {
    /// Black or white, whichever reads on `color` — the web's `inkOnColor`.
    static func ink(on color: Color) -> Color {
        #if canImport(UIKit) || canImport(AppKit)
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        #if canImport(UIKit)
        UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        #else
        (NSColor(color).usingColorSpace(.sRGB) ?? .white).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        #endif
        func linear(_ value: CGFloat) -> CGFloat {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
        // Contrast against white vs. black; white wins ties, as on the web.
        return (1.05 / (luminance + 0.05)) >= ((luminance + 0.05) / 0.05) * 0.9 ? .white : .black
        #else
        return .white
        #endif
    }

    /// The face: the accent lit from the upper-left, a little light at that
    /// corner and a little shade at the opposite one.
    static func face(_ accent: Color) -> LinearGradient {
        LinearGradient(
            stops: [
                .init(color: accent.mix(with: .white, by: 0.16, in: .perceptual), location: 0),
                .init(color: accent, location: 0.46),
                .init(color: accent.mix(with: .black, by: 0.22, in: .perceptual), location: 1),
            ],
            startPoint: UnitPoint(x: 0.08, y: 0.0),
            endPoint: UnitPoint(x: 0.92, y: 1.0)
        )
    }

    /// The laminate's gloss: a specular band raking across the upper-left.
    static var gloss: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: .white.opacity(0.28), location: 0),
                .init(color: .white.opacity(0.08), location: 0.32),
                .init(color: .clear, location: 0.52),
                .init(color: .white.opacity(0.07), location: 1),
            ],
            startPoint: UnitPoint(x: 0.12, y: 0.0),
            endPoint: UnitPoint(x: 0.88, y: 1.0)
        )
    }
}

/// A membership's sheen: satin light in the business's own colour — a soft
/// wash down from the top edge, and one gentle, near-level band low across
/// the face — never a diagonal rainbow.
struct ProductCardSatin: View {
    let accent: Color

    var body: some View {
        let wash = accent.mix(with: .white, by: 0.7, in: .perceptual)
        let band = accent.mix(with: .white, by: 0.55, in: .perceptual)
        ZStack {
            LinearGradient(
                stops: [.init(color: wash, location: 0), .init(color: .clear, location: 0.42)],
                startPoint: UnitPoint(x: 0.46, y: 0), endPoint: UnitPoint(x: 0.54, y: 1)
            )
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.55),
                    .init(color: band, location: 0.71),
                    .init(color: .clear, location: 0.87),
                ],
                startPoint: UnitPoint(x: 0.46, y: 0), endPoint: UnitPoint(x: 0.54, y: 1)
            )
        }
        .blendMode(.softLight)
        .opacity(0.92)
        .allowsHitTesting(false)
    }
}

/// How a small card's meter splits and fills — the web's `meterLayout`
/// (`packages/payment-tile/source/meter.ts`), restated so one pass reads the
/// same in every client:
///
/// - a counted pass or membership splits into 4 or 5 segments, whichever
///   divides its count (10 → 5, 8 → 4; otherwise 5 from 7 up, 4 below), and
///   one per credit for 1–3;
/// - it fills from the foot with the share **used**, segments in order and a
///   partly used one partly: a fresh pass is an empty track;
/// - an unlimited one (or one whose count isn't known where it's drawn) has
///   nothing to count down: no meter at all.
public enum ProductCardMeterLayout {
    public static func segmentCount(total: Int?) -> Int {
        guard let total, total > 0 else { return 0 }
        if total < 4 { return total }
        if total % 5 == 0 { return 5 }
        if total % 4 == 0 { return 4 }
        return total >= 7 ? 5 : 4
    }

    /// Each segment's fill (0–1), the foot first; empty for no meter.
    /// `remaining` is the share left (nil: nothing used yet); `total` the
    /// credit count (nil: unlimited).
    public static func fills(total: Int?, remaining: Double?) -> [Double] {
        let segments = segmentCount(total: total)
        let used = 1 - clamp(remaining ?? 1)
        return (0..<segments).map { clamp(used * Double(segments) - Double($0)) }
    }

    private static func clamp(_ value: Double) -> Double {
        value.isFinite ? min(1, max(0, value)) : 0
    }
}

/// The meter every card carries: segments stacked up the trailing edge in the
/// card's ink, thin gaps between them reading as lines, each filled from its
/// foot (`ProductCardMeterLayout`).
struct ProductCardSegmentedMeter: View {
    let fills: [Double]
    let ink: Color
    @Environment(\.brandTheme) private var brand

    var body: some View {
        GeometryReader { proxy in
            let count = max(1, fills.count)
            let gap = count > 1 ? max(0.75, proxy.size.height * 0.05) : 0
            let height = (proxy.size.height - gap * CGFloat(count - 1)) / CGFloat(count)
            // 1.5pt on the default scale, scaled with the brand's xs step; one
            // segment is a capsule clamped by `round` — both square off with a
            // brand that squares its corners, as the web's meter does.
            let radius = count > 1
                ? min(1.5 * brand.radii.xs / BrandRadii.standard.xs, proxy.size.width * 0.3)
                : min(proxy.size.width / 2, brand.radii.round)
            VStack(spacing: gap) {
                // The foot is the first segment: draw top-down from the last.
                ForEach(Array(fills.enumerated().reversed()), id: \.offset) { _, fill in
                    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
                    ZStack(alignment: .bottom) {
                        shape.fill(ink.opacity(0.22))
                        Rectangle()
                            .fill(ink.opacity(0.78))
                            .frame(height: height * min(1, max(0, fill)))
                    }
                    .frame(height: height)
                    .clipShape(shape)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// The business's mark, bare: its own icon (often an SVG), never inside an
/// avatar tile. Without one, its initials in the card's ink.
struct ProductCardMark: View {
    let issuer: ProductCardIssuer?
    let size: CGFloat
    let ink: Color
    var fallbackSymbol = "ticket"
    @Environment(\.sessionsAssetOrigin) private var origin
    @Environment(\.brandTheme) private var brand

    var body: some View {
        Group {
            if let url = issuer?.iconURL?.resolved(against: origin) {
                #if canImport(UIKit)
                RemoteImage(url: url, pointSize: size) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFit()
                    case .empty, .failure:
                        Color.clear
                    }
                }
                #else
                AsyncImage(url: url) { $0.resizable().scaledToFit() } placeholder: { Color.clear }
                #endif
            } else if let name = issuer?.name, !name.isEmpty {
                Text(Self.initials(name))
                    // 46% of the mark, heavy — the web's and Android's initials.
                    .font(.system(size: size * 0.46, weight: .black))
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(ink)
            } else {
                Image(systemName: fallbackSymbol)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(ink)
                    .padding(size * 0.12)
            }
        }
        .frame(width: size, height: size)
        // 24% of the mark (the web's and the email tile's), clamped by
        // `round` so a brand that squares its corners squares the mark too.
        .clipShape(RoundedRectangle(cornerRadius: min(size * 0.24, brand.radii.round), style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: size * 0.04, y: size * 0.03)
    }

    /// The same initials every avatar of the business draws.
    static func initials(_ name: String) -> String {
        Avatar.initials(for: name)
    }
}

/// Uploaded art filling a card, with a blurred copy of itself fading in
/// toward the foot — clear at the top, frosted where the words sit — so the
/// name reads over any photograph.
struct ProductCardArt: View {
    let url: URL
    /// Where the frost begins, as a share of the height.
    var frostFrom: CGFloat = 0.45
    var blurRadius: CGFloat = 10
    var frosted = true
    @Environment(\.sessionsAssetOrigin) private var origin

    var body: some View {
        AsyncImage(url: url.resolved(against: origin)) { phase in
            if let image = phase.image {
                ZStack {
                    image.resizable().scaledToFill()
                    if frosted {
                        image.resizable().scaledToFill()
                            .blur(radius: blurRadius, opaque: true)
                            .saturation(1.15)
                            .mask(
                                LinearGradient(
                                    stops: [
                                        .init(color: .clear, location: frostFrom),
                                        .init(color: .black, location: frostFrom + (1 - frostFrom) * 0.55),
                                    ],
                                    startPoint: .top, endPoint: .bottom
                                )
                            )
                    }
                }
                .transition(.opacity)
            } else {
                Color.black.opacity(0.35)
            }
        }
    }
}

// MARK: - Full card

/// A pass, membership or gift card drawn as the card the buyer holds: one
/// even rectangle at credit-card proportions. The business's accent lit
/// from the upper-left (or the product's own art, frosted behind its words),
/// the business's mark bare at the top-left, the kind in small caps at the
/// top-right and the name along the foot.
///
/// - A pass is a ticket: a stub past a dashed perforation at about 73% of
///   the width, a shade deeper, holding the kind, a punch ring per visit
///   (used ones punched through) and "EXPIRES" over its date.
/// - A membership wears a satin sheen in the business's colour and, when it
///   counts visits, a quiet vertical meter on its lower trailing edge under
///   "3/8 REMAINING"; its foot says how it bills.
///
/// Sized by its width: the type and insets scale with the card, so it reads
/// the same large on a product sheet's stage and in a wallet row.
public struct ProductCardFace<StubHead: View>: View {
    let name: String
    let kind: ProductCardKind
    let kindLabel: String?
    let issuer: ProductCardIssuer?
    let artURL: URL?
    let ticket: ProductCardTicket?
    let meta: [String]
    let footNote: String?
    let footValue: String?
    let remaining: (count: Int, total: Int, label: String)?
    let meterShare: Double?
    let stubHead: StubHead?

    @Environment(\.brandTheme) private var brand

    public init(
        name: String,
        kind: ProductCardKind,
        kindLabel: String?,
        issuer: ProductCardIssuer?,
        artURL: URL? = nil,
        ticket: ProductCardTicket? = nil,
        meta: [String] = [],
        footNote: String? = nil,
        footValue: String? = nil,
        remaining: (count: Int, total: Int, label: String)? = nil,
        meterShare: Double? = nil,
        @ViewBuilder stubHead: () -> StubHead
    ) {
        self.name = name
        self.kind = kind
        self.kindLabel = kindLabel
        self.issuer = issuer
        self.artURL = artURL
        self.ticket = ticket
        self.meta = meta
        self.footNote = footNote
        self.footValue = footValue
        self.remaining = remaining
        self.meterShare = meterShare
        self.stubHead = stubHead()
    }

    public static var aspectRatio: CGFloat { 1.586 }

    private var accent: Color {
        Color(hex: issuer?.accentHex) ?? brand.accentColor
    }

    private var ink: Color {
        if artURL != nil { return .white }
        if issuer?.accentHex != nil { return ProductCardPaint.ink(on: accent) }
        return brand.accentOnColor
    }

    public var body: some View {
        GeometryReader { proxy in
            let unit = proxy.size.width / 100
            let radius = min(brand.radii.lg, unit * 6.5)
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            ZStack(alignment: .topLeading) {
                face(unit: unit)
                if kind == .membership { ProductCardSatin(accent: accent) }
                ProductCardPaint.gloss.allowsHitTesting(false)
                RadialGradient(
                    colors: [.black.opacity(0.14), .clear],
                    center: .bottomTrailing, startRadius: 0, endRadius: proxy.size.width * 0.6
                )
                .allowsHitTesting(false)
                if let ticket { stub(ticket, unit: unit, size: proxy.size) }
                content(unit: unit, size: proxy.size)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipShape(shape)
            .overlay(
                shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.3), .clear, .black.opacity(0.2)], startPoint: .top, endPoint: .bottom),
                    lineWidth: 1
                )
            )
            .environment(\.colorScheme, .dark)
        }
        .aspectRatio(Self.aspectRatio, contentMode: .fit)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func face(unit: CGFloat) -> some View {
        if let artURL {
            ZStack {
                ProductCardArt(url: artURL, blurRadius: unit * 2.6)
                // A light darkening overall, heavier at the foot, so white
                // ink reads over a bright photograph.
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.28), location: 0),
                        .init(color: .black.opacity(0.12), location: 0.34),
                        .init(color: .black.opacity(0.2), location: 0.54),
                        .init(color: .black.opacity(0.6), location: 1),
                    ],
                    startPoint: .top, endPoint: .bottom
                )
            }
        } else {
            Rectangle().fill(ProductCardPaint.face(accent))
        }
    }

    private func smallCaps(_ text: String, size: CGFloat, opacity: Double = 0.8) -> some View {
        Text(text.uppercased(with: .current))
            .font(.system(size: size, weight: .bold))
            .tracking(size * 0.12)
            .foregroundStyle(ink.opacity(opacity))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }

    private func clamp(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
        min(high, max(low, value))
    }

    @ViewBuilder
    private func content(unit: CGFloat, size: CGSize) -> some View {
        let trailingRoom = ticket != nil ? size.width * 0.27 : 0
        let shadow: Color = artURL != nil ? .black.opacity(0.4) : .clear
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: unit * 3) {
                ProductCardMark(
                    issuer: issuer,
                    size: clamp(unit * 13, 26, 52),
                    ink: ink,
                    fallbackSymbol: kind == .membership ? "person.crop.rectangle.stack" : "ticket"
                )
                Spacer(minLength: 0)
                if ticket == nil {
                    if let remaining {
                        VStack(alignment: .trailing, spacing: unit * 0.6) {
                            Text("\(Text("\(remaining.count)").font(.system(size: clamp(unit * 7.5, 15, 30), weight: .bold)))\(Text(" /\(remaining.total)").font(.system(size: clamp(unit * 5.6, 12, 22), weight: .regular)).foregroundStyle(ink.opacity(0.72)))")
                                .monospacedDigit()
                                .foregroundStyle(ink)
                            smallCaps(remaining.label, size: clamp(unit * 2.5, 7.5, 10), opacity: 0.78)
                        }
                    } else if let kindLabel {
                        smallCaps(kindLabel, size: clamp(unit * 2.9, 8.5, 11.5), opacity: 0.78)
                    }
                }
            }
            Spacer(minLength: unit * 2)
            HStack(alignment: .bottom, spacing: unit * 3) {
                VStack(alignment: .leading, spacing: unit * 0.9) {
                    Text(name)
                        .font(.system(size: clamp(unit * 5, 12.5, 19), weight: .bold))
                        .tracking(-0.1)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .foregroundStyle(ink)
                    ForEach(meta, id: \.self) { line in
                        Text(line)
                            .font(.system(size: clamp(unit * 3.4, 10, 13.5), weight: .medium))
                            .foregroundStyle(ink.opacity(0.8))
                            .lineLimit(1)
                    }
                    if let footNote {
                        smallCaps(footNote, size: clamp(unit * 2.9, 8.5, 11.5), opacity: 0.82)
                            .padding(.top, unit * 1.2)
                    }
                }
                Spacer(minLength: 0)
                if let footValue {
                    Text(footValue)
                        .font(.system(size: clamp(unit * 6, 14, 24), weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(ink)
                }
            }
        }
        .shadow(color: shadow, radius: 1.5, y: 1)
        .padding(.horizontal, unit * 7)
        .padding(.vertical, unit * 6.5)
        .padding(.trailing, trailingRoom)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .overlay(alignment: .bottomTrailing) {
            // The same segmented meter as the small card, at card scale: the
            // credit count from `remaining`, filled with the share used.
            if ticket == nil, let meterShare, let total = remaining?.total,
               case let fills = ProductCardMeterLayout.fills(total: total, remaining: meterShare), !fills.isEmpty {
                ProductCardSegmentedMeter(fills: fills, ink: ink)
                    .frame(width: max(3, unit * 1.6), height: size.height * 0.36)
                    .padding(.trailing, unit * 6.5)
                    .padding(.bottom, size.height * 0.14)
            }
        }
    }

    @ViewBuilder
    private func stub(_ ticket: ProductCardTicket, unit: CGFloat, size: CGSize) -> some View {
        let width = size.width * 0.27
        // Never under 5pt, so a wallet-sized card's rings still read as rings.
        let ring = max(5, unit * 3.2)
        ZStack {
            if artURL != nil {
                // Over a photograph, a solid strip of the accent taken
                // toward black: the photograph doesn't show through, so the
                // punches and date read on any image.
                accent.mix(with: .black, by: 0.22, in: .perceptual)
            } else {
                Color.black.opacity(0.14)
            }
            VStack(spacing: unit * 2) {
                Group {
                    if let stubHead {
                        stubHead
                    } else if let kindLabel {
                        smallCaps(kindLabel, size: clamp(unit * 2.6, 8, 11), opacity: 0.8)
                    }
                }
                .frame(maxWidth: .infinity)
                Spacer(minLength: 0)
                if let punches = ticket.punches {
                    LazyVGrid(
                        columns: [GridItem(.fixed(ring), spacing: unit * 2.2), GridItem(.fixed(ring))],
                        spacing: unit * 1.6
                    ) {
                        ForEach(0..<punches, id: \.self) { index in
                            punch(used: index < ticket.used, size: ring, unit: unit)
                        }
                    }
                    .accessibilityHidden(true)
                }
                Spacer(minLength: 0)
                if let label = ticket.expiresLabel, let value = ticket.expiresValue {
                    VStack(spacing: unit * 0.4) {
                        smallCaps(label, size: clamp(unit * 2.2, 7, 9.5), opacity: 0.72)
                        Text(value)
                            .font(.system(size: clamp(unit * 2.6, 8, 11.5), weight: .semibold))
                            .foregroundStyle(ink)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                    }
                }
            }
            .shadow(color: artURL != nil ? .black.opacity(0.4) : .clear, radius: 1.5, y: 1)
            .padding(.horizontal, unit * 2)
            .padding(.vertical, unit * 6)
        }
        .frame(width: width, height: size.height)
        .overlay(alignment: .leading) {
            // The perforation.
            Line()
                .stroke(ink.opacity(0.45), style: StrokeStyle(lineWidth: max(1, unit * 0.45), dash: [unit * 1.4, unit * 1.1]))
                .frame(width: 1)
        }
        .frame(width: size.width, height: size.height, alignment: .trailing)
    }

    private func punch(used: Bool, size: CGFloat, unit: CGFloat) -> some View {
        // The measures as typed constants: inline, the `max(literal, unit *
        // literal)` calls left Xcode 26's type checker timing out here.
        let holeEdge: CGFloat = max(1, unit * 0.4)
        let holeBlur: CGFloat = max(0.6, unit * 0.3)
        let holeDrop: CGFloat = max(0.5, unit * 0.2)
        let ringWidth: CGFloat = max(1.25, unit * 0.45)
        let hole: Color = .black
        return Group {
            if used {
                // Punched clean through: a dark hole with a soft shadow
                // inside its top edge, no ring.
                Circle()
                    .fill(hole.opacity(0.58))
                    .overlay(
                        Circle()
                            .stroke(hole.opacity(0.6), lineWidth: holeEdge)
                            .blur(radius: holeBlur)
                            .offset(y: holeDrop)
                            .clipShape(Circle())
                    )
            } else {
                // A ring in near-full ink, at least 1.25pt, so it reads at
                // every size.
                Circle()
                    .fill(ink.opacity(0.12))
                    .overlay(Circle().strokeBorder(ink.opacity(0.9), lineWidth: ringWidth))
            }
        }
        .frame(width: size, height: size)
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            return path
        }
    }
}

public extension ProductCardFace where StubHead == EmptyView {
    init(
        name: String,
        kind: ProductCardKind,
        kindLabel: String?,
        issuer: ProductCardIssuer?,
        artURL: URL? = nil,
        ticket: ProductCardTicket? = nil,
        meta: [String] = [],
        footNote: String? = nil,
        footValue: String? = nil,
        remaining: (count: Int, total: Int, label: String)? = nil,
        meterShare: Double? = nil
    ) {
        self.name = name
        self.kind = kind
        self.kindLabel = kindLabel
        self.issuer = issuer
        self.artURL = artURL
        self.ticket = ticket
        self.meta = meta
        self.footNote = footNote
        self.footValue = footValue
        self.remaining = remaining
        self.meterShare = meterShare
        self.stubHead = nil
    }
}

/// The card set on a stage softly lit in the business's accent, as a
/// product sheet opens on it: a glow behind it and a floor shadow it sits
/// over. The card rises into place.
///
/// `edgeToEdge` is the product sheet's hero, the session page's photo
/// band: the stage runs to the sheet's edges and up under its bar, square
/// and unframed, stretching on a pull and the card drifting as the sheet
/// scrolls away. `topInset` is the room the bar's buttons take above the
/// card. Inset, it is a rounded panel (a purchase's own page).
public struct ProductCardStage<Card: View>: View {
    let card: Card
    let edgeToEdge: Bool
    let topInset: CGFloat
    @Environment(\.brandTheme) private var brand
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var risen = false

    public init(edgeToEdge: Bool = false, topInset: CGFloat = 0, @ViewBuilder card: () -> Card) {
        self.card = card()
        self.edgeToEdge = edgeToEdge
        self.topInset = topInset
    }

    /// At accessibility text sizes the sheet's words need the screen: the
    /// hero's card draws smaller on a shallower stage, so the price is still
    /// on the first screen. (The card's own lettering is the card's.)
    private var compact: Bool { edgeToEdge && typeSize.isAccessibilitySize }

    public var body: some View {
        let accent = brand.accentColor
        let shape = RoundedRectangle(cornerRadius: edgeToEdge ? 0 : brand.radii.lg, style: .continuous)
        card
            .frame(maxWidth: compact ? 220 : 352)
            .shadow(color: .black.opacity(0.32), radius: 16, y: 14)
            .shadow(color: accent.mix(with: .black, by: 0.45).opacity(0.5), radius: 24, y: 22)
            .rotation3DEffect(.degrees(risen || reduceMotion ? 0 : 14), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
            .offset(y: risen || reduceMotion ? 0 : 14)
            .scaleEffect(risen || reduceMotion ? 1 : 0.96)
            .opacity(risen || reduceMotion ? 1 : 0)
            .coverParallax(edgeToEdge && !reduceMotion)
            .padding(.horizontal, SessionsSpacing.xl + SessionsSpacing.md)
            .padding(.top, (compact ? SessionsSpacing.sm : SessionsSpacing.xl + SessionsSpacing.xs) + topInset)
            .padding(.bottom, compact ? SessionsSpacing.xl : SessionsSpacing.xl + SessionsSpacing.md)
            .frame(maxWidth: .infinity)
            .background {
                ZStack {
                    brand.surfacePrimaryBackground
                    accent.opacity(0.05)
                    RadialGradient(
                        stops: [
                            .init(color: accent.opacity(0.26), location: 0),
                            .init(color: accent.opacity(0.09), location: 0.55),
                            .init(color: .clear, location: 1),
                        ],
                        center: UnitPoint(x: 0.5, y: 0.42), startRadius: 0, endRadius: 260
                    )
                    Ellipse()
                        .fill(accent.mix(with: .black, by: 0.55))
                        .frame(width: 220, height: 20)
                        .blur(radius: 14)
                        .opacity(0.35)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, SessionsSpacing.lg)
                }
                // Edge to edge, the stage's foot eases into the sheet's own
                // surface rather than ending on a hard line, as the web's
                // stage fades into its sheet.
                .overlay(alignment: .bottom) {
                    if edgeToEdge {
                        LinearGradient(
                            colors: [brand.surfaceSecondaryBackground.opacity(0), brand.surfaceSecondaryBackground],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: SessionsSpacing.xl)
                    }
                }
                // Edge to edge, a pull past the sheet's top grows the stage up
                // from its foot, so its wash keeps meeting the sheet's edge.
                .coverStretch(edgeToEdge && !reduceMotion)
                .clipShape(edgeToEdge ? AnyShape(CoverClipShape()) : AnyShape(shape))
            }
            .overlay {
                if !edgeToEdge {
                    shape.strokeBorder(accent.opacity(0.14), lineWidth: 1)
                }
            }
            // Edge to edge, the card drifts with the scroll inside the
            // stage, never below it: clipped with the stage, it can't smear
            // under the floating header once the page has scrolled away.
            .modifier(StageClip(enabled: edgeToEdge))
            .onAppear {
                withAnimation(.spring(response: 0.62, dampingFraction: 0.82)) { risen = true }
            }
    }
}

/// Clips an edge-to-edge stage, card and all, open at the top so a pull can
/// still stretch it; an inset stage keeps its card's shadow unclipped.
private struct StageClip: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.clipShape(CoverClipShape())
        } else {
            content
        }
    }
}

// MARK: - Small card

/// A pass, membership or gift card at small size — the one miniature every
/// surface draws: a payment option, an order line, a purchases or orders
/// list, a wallet row. Credit-card proportions; the accent face (or the
/// product's art); the business's mark always at the leading edge, centred
/// top to bottom (white over art, seated by a soft shade from that edge); a
/// meter near the trailing edge — segmented for a counted pass or
/// membership and filled with the share used, none when unlimited
/// (`ProductCardMeterLayout`) — and a membership's satin sheen. No name hairline:
/// the row beside it carries the words.
public struct ProductMiniCard: View {
    public enum Size: Sendable {
        /// Inline beside a line of text — what paid for an order: 24pt wide.
        case mark
        /// A receipt or option row: 44pt wide.
        case row
        /// A list's media slot: 56pt.
        case list
        /// A checkout summary: 64pt.
        case large

        public var width: CGFloat {
            switch self {
            case .mark: 24
            case .row: 44
            case .list: 56
            case .large: 64
            }
        }
    }

    let kind: ProductCardKind
    let issuer: ProductCardIssuer?
    let artURL: URL?
    let remaining: Double?
    let total: Int?
    let size: Size

    @Environment(\.brandTheme) private var brand

    /// - Parameters:
    ///   - remaining: The share left (0–1); nil when nothing is used yet.
    ///   - total: The credit count — a 10-class pass's 10 — splitting the
    ///     meter into segments; nil for an unlimited membership (no meter).
    public init(kind: ProductCardKind, issuer: ProductCardIssuer?, artURL: URL? = nil, remaining: Double? = nil, total: Int? = nil, size: Size = .row) {
        self.kind = kind
        self.issuer = issuer
        self.artURL = artURL
        self.remaining = remaining
        self.total = total
        self.size = size
    }

    private var accent: Color { Color(hex: issuer?.accentHex) ?? brand.accentColor }
    private var ink: Color {
        if artURL != nil { return .white }
        if issuer?.accentHex != nil { return ProductCardPaint.ink(on: accent) }
        return brand.accentOnColor
    }

    public var body: some View {
        let width = size.width
        let height = width / 1.586
        let shape = RoundedRectangle(cornerRadius: min(brand.radii.sm, width * 0.13), style: .continuous)
        ZStack(alignment: .leading) {
            if let artURL {
                ProductCardArt(url: artURL, frosted: false)
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.42), location: 0),
                        .init(color: .black.opacity(0.12), location: 0.55),
                        .init(color: .clear, location: 1),
                    ],
                    startPoint: .leading, endPoint: .trailing
                )
            } else {
                Rectangle().fill(ProductCardPaint.face(accent))
                ProductCardPaint.gloss
            }
            if kind == .membership { ProductCardSatin(accent: accent) }
            ProductCardMark(
                issuer: issuer,
                // The smallest card's mark is larger (66%, not 52%) so the
                // business's icon still reads at 24pt.
                size: height * (size == .mark ? 0.66 : 0.52),
                ink: ink,
                fallbackSymbol: kind == .giftCard ? "gift" : kind == .membership ? "person.crop.rectangle.stack" : "ticket"
            )
            .padding(.leading, width * (size == .mark ? 0.09 : 0.11))
            let fills = ProductCardMeterLayout.fills(total: total, remaining: remaining)
            if (kind == .pass || kind == .membership), !fills.isEmpty {
                ProductCardSegmentedMeter(fills: fills, ink: ink)
                    .frame(width: max(2.5, min(5.5, width * 0.11)), height: height * 0.68)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.trailing, width * 0.09)
            }
        }
        .frame(width: width, height: height)
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(0.14), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.16), radius: 1.5, y: 1)
        .environment(\.colorScheme, .dark)
        .accessibilityHidden(true)
    }
}

/// A gift card as the code sheets draw it while a code is typed, the way
/// the web's `ProductCardFace` draws it: the card lit from the upper-left in
/// the business's surface-dominant blend (74% its surface, 26% its accent,
/// never the raw accent), with gloss and a shade at the far corner; the mark
/// bare at the top-left and "GIFT CARD" in small caps at the top-right; the
/// business's name along the foot over the code filling in group by group
/// (``GiftCardCodeSlot``). Android's code sheets draw the same card.
/// Decorative: the field beside it is what VoiceOver reads.
public struct GiftCardCodeCard: View {
    let code: String
    let kindLabel: String
    let issuer: ProductCardIssuer?

    @Environment(\.brandTheme) private var brand

    public init(code: String, kindLabel: String, issuer: ProductCardIssuer?) {
        self.code = code
        self.kindLabel = kindLabel
        self.issuer = issuer
    }

    public var body: some View {
        let face = brand.surfacePrimaryBackground.mix(with: brand.accentColor, by: 0.26, in: .perceptual)
        let ink = brand.surfacePrimaryText
        GeometryReader { proxy in
            let unit = proxy.size.width / 100
            let shape = RoundedRectangle(cornerRadius: min(brand.radii.lg, unit * 6.5), style: .continuous)
            ZStack(alignment: .topLeading) {
                Rectangle().fill(ProductCardPaint.face(face))
                ProductCardPaint.gloss
                RadialGradient(
                    colors: [.black.opacity(0.14), .clear],
                    center: .bottomTrailing, startRadius: 0, endRadius: proxy.size.width * 0.6
                )
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: unit * 3) {
                        ProductCardMark(issuer: issuer, size: clamp(unit * 11, 24, 40), ink: ink, fallbackSymbol: "giftcard")
                        Spacer(minLength: 0)
                        Text(kindLabel.uppercased(with: .current))
                            .font(.system(size: clamp(unit * 2.9, 9, 11.5), weight: .bold))
                            .tracking(clamp(unit * 2.9, 9, 11.5) * 0.12)
                            .foregroundStyle(ink.opacity(0.78))
                            .lineLimit(1)
                    }
                    Spacer(minLength: unit * 2)
                    VStack(alignment: .leading, spacing: unit * 3.5) {
                        if let name = issuer?.name, !name.isEmpty {
                            Text(name)
                                .font(.system(size: clamp(unit * 5, 13, 18), weight: .semibold))
                                .tracking(-0.2)
                                .foregroundStyle(ink)
                                .lineLimit(2)
                        }
                        GiftCardCodeSlot(code: code, ink: ink)
                            .font(.system(size: clamp(unit * 5, 12, 15), weight: .semibold, design: .monospaced))
                    }
                }
                .padding(.horizontal, unit * 7)
                .padding(.vertical, unit * 6.5)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipShape(shape)
            .overlay(
                shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.3), .clear, .black.opacity(0.2)], startPoint: .top, endPoint: .bottom),
                    lineWidth: 1
                )
            )
        }
        .aspectRatio(ProductCardFace<EmptyView>.aspectRatio, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private func clamp(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
        min(high, max(low, value))
    }
}

/// A gift card's code along its foot, the way the card prints it: groups of
/// four, what has been typed in full ink and what is still to come as faint
/// dots (`TL3F 73JH ···· ····`). Four groups at least, more once the code
/// runs longer. The face it sits on is decorative; the field beside it is
/// what VoiceOver reads.
public struct GiftCardCodeSlot: View {
    let code: String
    let ink: Color

    public init(code: String, ink: Color) {
        self.code = code
        self.ink = ink
    }

    /// The typed code's letters and digits in groups of four, the last one
    /// padded with dots, then whole groups of dots up to `minimumGroups`.
    /// A code longer than those groups (Sessions mints 26 characters) is
    /// complete as it is: its short last group gets no dots, as on the web.
    public nonisolated static func groups(_ code: String, minimumGroups: Int = 4) -> [(typed: String, rest: String)] {
        let characters = Array(code.uppercased().filter { $0.isLetter || $0.isNumber })
        let pads = characters.count <= minimumGroups * 4
        var groups: [(typed: String, rest: String)] = stride(from: 0, to: characters.count, by: 4).map { start in
            let typed = String(characters[start..<min(start + 4, characters.count)])
            return (typed, pads ? String(repeating: "·", count: 4 - typed.count) : "")
        }
        while groups.count < minimumGroups { groups.append(("", "····")) }
        return groups
    }

    public var body: some View {
        // One Text, so a code too long for the card shrinks as a whole: as
        // separate Texts each group scaled on its own, and a 26-character
        // code's short last group (`X5`) stayed larger than the rest.
        Self.groups(code).enumerated().reduce(Text(verbatim: "")) { line, item in
            let (index, group) = item
            return Text("\(line)\(Text(verbatim: index == 0 ? "" : " "))\(Text(verbatim: group.typed).foregroundStyle(ink))\(Text(verbatim: group.rest).foregroundStyle(ink.opacity(0.4)))")
        }
        .tracking(1.6)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .accessibilityHidden(true)
    }
}
