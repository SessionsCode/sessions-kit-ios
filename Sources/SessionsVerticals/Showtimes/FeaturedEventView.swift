import SwiftUI
import SessionsDesignSystem
import SessionsModels

// MARK: - Featured event

/// One event, large and poster-led: the `featuredSession` and
/// `featuredActivity` home blocks, and a showtimes block that lists a single
/// production. The whole poster (only when there is art) beside an optional
/// eyebrow, the name, when (the one night's date line, or the next one's with
/// "+N more dates"), where and from how much — all on the first screen — then,
/// full width beneath both, the primary action and the pitch's first
/// paragraph. At accessibility text sizes the poster stacks over the facts.
public struct FeaturedEventView: View {
    let production: Production
    let eyebrow: String?
    let blurb: String?
    let pinnedSession: Bool

    @Environment(\.brandTheme) private var brand
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// - Parameters:
    ///   - eyebrow: a small line over the name; nil or blank shows none.
    ///   - blurb: the pitch; nil or blank falls back to the synopsis.
    ///   - pinnedSession: a `featuredSession` block — it always sells its one
    ///     pinned date, never "See dates", whatever else the run holds.
    public init(production: Production, eyebrow: String? = nil, blurb: String? = nil, pinnedSession: Bool = false) {
        self.production = production
        self.eyebrow = eyebrow?.nilIfBlank
        self.blurb = blurb?.nilIfBlank
        self.pinnedSession = pinnedSession
    }

    public var body: some View {
        let showtime = production.directShowtime(pinned: pinnedSession)
        VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
            if let url = production.posterURL {
                PosterBesideFacts(stacked: dynamicTypeSize.isAccessibilitySize, spacing: SessionsSpacing.md) {
                    // The action below is the accessible route to the same screen.
                    VerticalsLink(showtime.map { .session(id: $0.id, title: production.name) } ?? .production(production)) {
                        EventPoster(url: url)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHidden(true)
                    facts(showtime)
                }
            } else {
                facts(showtime)
            }

            VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                EventActions(production: production, showtime: showtime, fullWidth: true)

                if let pitch = Production.firstParagraph(blurb ?? production.synopsis) {
                    Text(pitch)
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(brand.surfacePrimaryText)
                        .lineLimit(4)
                        .truncationMode(.tail)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sessionsCardSurface(padding: SessionsSpacing.md)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.string("showtimes.featuredEvent"))
    }

    /// The eyebrow, name, when, where, price and accessibility tags.
    private func facts(_ showtime: ShowtimeSummary?) -> some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
            if let eyebrow {
                Text(eyebrow)
                    .font(SessionsTypography.caption.weight(.semibold))
                    .textCase(.uppercase)
                    .foregroundStyle(brand.accentTextColor)
            }
            // The title size, not the hero's: it sits beside the poster.
            Text(production.name)
                .font(SessionsTypography.sectionTitle.weight(.bold))
                .foregroundStyle(brand.surfacePrimaryText)
                .multilineTextAlignment(.leading)
                .accessibilityAddTraits(.isHeader)
            if let line = production.nextDateLine {
                Text(line)
                    .font(SessionsTypography.rowTitleStrong)
                    .foregroundStyle(brand.surfacePrimaryText)
            }
            if let more = moreDates(showtime) {
                Text(more)
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(Color.sessionsSubduedText)
            }
            if let venue = production.venueName {
                Label(venue, systemImage: "mappin.and.ellipse")
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(Color.sessionsSubduedText)
            }
            EventPriceLine(production: production, showtime: showtime)
            if let showtime {
                AccessibilityTags(options: showtime.accessibility)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "+N more dates" beyond the next one, when the run has more and the
    /// card is not selling one pinned date.
    private func moreDates(_ direct: ShowtimeSummary?) -> String? {
        let more = production.upcomingShowtimeCount - 1
        guard direct == nil, more > 0, production.nextShowtime != nil else { return nil }
        return L10n.string("showtimes.moreDates \(more)")
    }
}

/// The whole poster at its own 2:3 — artwork, never cropped — filling the
/// frame `PosterBesideFacts` gives it.
private struct EventPoster: View {
    let url: URL

    @Environment(\.brandTheme) private var brand

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: brand.radii.nested.sm, style: .continuous)
        shape
            .fill(brand.accentColor.opacity(0.16))
            .overlay {
                AsyncImage(url: url) { $0.resizable().scaledToFit() } placeholder: { Color.clear }
            }
            .clipShape(shape)
    }
}

/// Two subviews — a poster, then the facts. Side by side, top-aligned: the
/// poster at 38% of the width (at least 104 pt) and 2:3, the facts in the
/// rest. `stacked` (accessibility text sizes) puts the poster over the facts
/// at up to 60% of the width, so the name isn't squeezed into a sliver.
struct PosterBesideFacts: Layout {
    var stacked: Bool
    var spacing: CGFloat

    static let besideFraction: CGFloat = 0.38
    static let besideMinimum: CGFloat = 104
    static let stackedFraction: CGFloat = 0.6
    static let posterAspect: CGFloat = 1.5

    /// The poster's width in a row `width` wide.
    static func posterWidth(in width: CGFloat, stacked: Bool) -> CGFloat {
        if stacked { return (width * stackedFraction).rounded() }
        return min(max((width * besideFraction).rounded(), besideMinimum), width)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = place(width: proposal.width ?? 360, subviews: subviews)
        let width = frames.reduce(0) { max($0, $1.maxX) }
        let height = frames.reduce(0) { max($0, $1.maxY) }
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, place(width: bounds.width, subviews: subviews)) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size))
        }
    }

    /// Each subview's frame, relative to the layout's origin.
    private func place(width: CGFloat, subviews: Subviews) -> [CGRect] {
        guard subviews.count == 2 else {
            return subviews.map { CGRect(origin: .zero, size: $0.sizeThatFits(ProposedViewSize(width: width, height: nil))) }
        }
        let posterWidth = Self.posterWidth(in: width, stacked: stacked)
        let poster = CGRect(x: 0, y: 0, width: posterWidth, height: (posterWidth * Self.posterAspect).rounded())
        let factsWidth = stacked ? width : max(width - posterWidth - spacing, 0)
        let factsHeight = subviews[1].sizeThatFits(ProposedViewSize(width: factsWidth, height: nil)).height
        let facts = stacked
            ? CGRect(x: 0, y: poster.maxY + spacing, width: factsWidth, height: factsHeight)
            : CGRect(x: posterWidth + spacing, y: 0, width: factsWidth, height: factsHeight)
        return [poster, facts]
    }
}

/// The price ("From $38.87", or "$41.00" when every ticket costs the same)
/// and, for the showtime sold directly, its availability ("2 seats left",
/// "Sold out") as a neutral tag.
struct EventPriceLine: View {
    let production: Production
    let showtime: ShowtimeSummary?

    @Environment(\.brandTheme) private var brand

    var body: some View {
        let availability = showtime?.availabilityLabel
        if production.priceLine != nil || availability != nil {
            HStack(spacing: SessionsSpacing.sm) {
                if let price = production.priceLine {
                    Text(price)
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(brand.surfacePrimaryText)
                }
                if let availability {
                    StatusBadge(availability, tone: .neutral)
                }
            }
        }
    }
}

/// A showtime's accessibility features ("ASL", "AD", "CC", "Relaxed") as
/// outlined tags — the showtime rows' own.
struct AccessibilityTags: View {
    let options: [String]

    @Environment(\.brandTheme) private var brand

    var body: some View {
        if !options.isEmpty {
            HStack(spacing: SessionsSpacing.xs) {
                ForEach(options, id: \.self) { option in
                    Text(PerformanceFacts.abbreviation(option))
                        .font(SessionsTypography.caption.weight(.semibold))
                        .foregroundStyle(brand.surfacePrimaryText)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .overlay { brand.radii.roundShape.stroke(brand.surfacePrimaryBorder, lineWidth: 1) }
                }
            }
        }
    }
}

extension EnvironmentValues {
    /// Sessions the signed-in viewer holds a confirmed place on, set by a
    /// business home from its account card: a featured night among them
    /// offers the viewer's tickets instead of selling more.
    @Entry public var heldSessionIDs: Set<ID> = []
}

/// The event's actions. A showtime sold directly opens its page — "Get
/// tickets", "Book" when it sells none, "View event" once it is sold out
/// (the page offers the waitlist), "Show tickets" (or "View booking") for a
/// night the viewer already holds — where the night's description, lineup,
/// age rule and venue sit above its own "Get tickets", as the web's showtime
/// link opens its session sheet. An app with no session page
/// (`verticalsSessionPage`) opens the ticket screen instead. A run opens the
/// production's showtimes: "See dates".
struct EventActions: View {
    let production: Production
    let showtime: ShowtimeSummary?
    let fullWidth: Bool

    @Environment(\.heldSessionIDs) private var heldSessionIDs

    var body: some View {
        if let showtime {
            VerticalsLink(.session(id: showtime.id, title: production.name)) {
                Text(Self.label(showtime, production: production, held: heldSessionIDs.contains(showtime.id)))
            }
            .buttonStyle(.sessions(.primary, fullWidth: fullWidth))
        } else {
            VerticalsLink(.production(production)) {
                Text(L10n.string("showtimes.seeDates"))
            }
            .buttonStyle(.sessions(.primary, fullWidth: fullWidth))
        }
    }

    /// "Get tickets" only for a performance that sells ticket types; a class
    /// with Member and Drop-in prices still says "Book". A night the viewer
    /// holds offers their tickets (or their booking), sold out or not — the
    /// booked page is where they get more. Android's `eventPresentation`.
    static func label(_ showtime: ShowtimeSummary, production: Production, held: Bool = false) -> String {
        let tickets = showtime.sellsTickets && BusinessVocabulary.activitySaysTickets(type: production.type)
        if held { return L10n.string(tickets ? "tickets.showTickets" : "showtimes.viewBooking") }
        if showtime.soldOut { return L10n.string("showtimes.viewEvent") }
        return tickets ? L10n.string("showtimes.getTickets") : L10n.string("showtimes.book")
    }
}
