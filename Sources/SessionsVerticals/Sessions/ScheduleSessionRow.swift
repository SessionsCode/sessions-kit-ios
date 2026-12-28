import SessionsDesignSystem
import SwiftUI

/// One session on a buyer schedule — the same row in Blueprint and Go, as
/// on Android, the web and the embed: the start time in the accent over the
/// end time, then the session's name, its instructors with their photos, and
/// — for a business with more than one location — the place's dot and name.
/// No price: that's on the session's page and in checkout, and no cover
/// photo. One tag at the end of the name's line says the row's state with
/// the web schedule's words and tones: Checked in, Booked (or what the
/// viewer holds — "Spots 4, 6, 9", "You + 2"), #3 on waitlist, Spot offered
/// for the viewer's own place; else Full, Waitlist, 1 left or Few left for
/// the room. The tag only ever takes width from the name's first line: it
/// sits at the end of that line while the whole name fits on it, else it
/// goes on its own line under the name, which keeps the row's full width and
/// runs to two lines at most. The tag is held to ``tagMaxWidth`` and shortens
/// past it. The lines under the name always run the row's full width. From
/// the largest text sizes up, the tag always goes under the name.
public struct ScheduleSessionRow: View {
    @Environment(\.brandTheme) private var brand
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Grows with the instructor names beside it, so it doesn't shrink to a
    /// speck next to accessibility-size text.
    @ScaledMetric(relativeTo: .caption) private var avatarSize: CGFloat = 22
    /// The widest the tag grows beside the name: room for the longest label
    /// the spot rule makes ("Places A4, A6 +1") at the default size; a longer
    /// one (a long room tag, a long spot label) shortens with an ellipsis.
    @ScaledMetric(relativeTo: .caption) private var tagMaxWidth: CGFloat = 150
    @Environment(\.businessVocabulary) private var vocabulary

    private let title: String
    private let start: Date
    private let end: Date?
    private let instructors: [SessionDetailContent.Instructor]
    private let place: (name: String, marker: PlaceMarker)?
    private let booking: BookingStatusCard.Status?
    private let checkedIn: Bool
    private let room: ScheduleRoomState?
    private let holding: ScheduleHolding
    private let marksBooked: Bool
    private let business: BookingRowCard.Business?
    private let party: ScheduleParty?
    private let isPast: Bool
    private let matchup: BookingRowCard.Matchup?
    private let businessPlace: String?
    private let timeTint: Color?

    /// - Parameter place: where the session is ("● Downtown"), for a
    ///   business with more than one location on a view that isn't scoped to
    ///   one (`PublicLocationPages.rowPlace`); nil draws no place line.
    /// - Parameter booking: the viewer's place on it, when they hold one.
    /// - Parameter checkedIn: the viewer's confirmed place has been checked
    ///   in at the door (`Booking.checkedInAt`).
    /// - Parameter room: how full the session is, for a viewer with no place.
    /// - Parameter holding: what the viewer's confirmed place holds — its
    ///   spots, its guests — for the Booked tag's words.
    /// - Parameter marksBooked: a confirmed place stands out down the day —
    ///   a faint wash of the accent, an accent bar on the leading edge and the
    ///   tag filled in the accent — on a schedule where the viewer's own
    ///   places are among everyone's sessions (never their own list, where
    ///   every row is theirs).
    /// - Parameter business: whose session it is, as a line with the
    ///   business's mark — for a schedule spanning businesses (Go's).
    /// - Parameter party: the places the viewer holds on it with guests,
    ///   drawn as their faces and "3 places"; nil for a place of one.
    /// - Parameter isPast: it has ended — drawn quieter, as the web's
    ///   schedule dims a session that's over.
    /// - Parameter matchup: a league fixture's sides, drawn as its team
    ///   lines in place of the title (league-match-rows.md), the business
    ///   leading as a caption above them.
    /// - Parameter businessPlace: where, after the business's name on its
    ///   line ("TREMBLE Ottawa · Bank Street"); left out when it only
    ///   repeats the name.
    /// - Parameter timeTint: the start time's colour in place of the
    ///   accent — each business's own on a list spanning businesses.
    public init(
        title: String,
        start: Date,
        end: Date?,
        instructors: [SessionDetailContent.Instructor],
        place: (name: String, marker: PlaceMarker)? = nil,
        booking: BookingStatusCard.Status? = nil,
        checkedIn: Bool = false,
        room: ScheduleRoomState? = nil,
        holding: ScheduleHolding = .none,
        marksBooked: Bool = false,
        business: BookingRowCard.Business? = nil,
        party: ScheduleParty? = nil,
        isPast: Bool = false,
        matchup: BookingRowCard.Matchup? = nil,
        businessPlace: String? = nil,
        timeTint: Color? = nil
    ) {
        self.title = title
        self.start = start
        self.end = end
        self.instructors = instructors
        self.place = place
        self.booking = booking
        self.checkedIn = checkedIn
        self.room = room
        self.holding = holding
        self.marksBooked = marksBooked
        self.business = business
        self.party = party
        self.isPast = isPast
        self.matchup = matchup
        self.businessPlace = businessPlace
        self.timeTint = timeTint
    }

    /// The viewer holds a confirmed place, and the row says so loudly.
    private var showsBooked: Bool { marksBooked && booking == .confirmed }

    /// The tag goes under the name from the largest standard text size up,
    /// where beside it the name would be left a word a line.
    private var tagUnderTitle: Bool { dynamicTypeSize >= .xxxLarge }

    private var tag: (label: String, tone: StatusBadge.Tone, systemImage: String?)? {
        Self.stateTag(
            booking: booking,
            checkedIn: checkedIn,
            room: room,
            // The party chip carries the guests, so the tag doesn't say
            // "You + 2" over it; it still names the spots they're on.
            holding: party == nil ? holding : holding.withoutParty,
            seatsByDefault: vocabulary.spot == .seat
        )
    }

    /// The row's one tag, filled in the accent on a booked row.
    @ViewBuilder
    private var stateBadge: some View {
        if let tag {
            StatusBadge(tag.label, tone: tag.tone, systemImage: tag.systemImage, filled: showsBooked)
                // One line: past the tag's width the label shortens.
                .lineLimit(1)
                .transition(.sessionsCollapse)
        }
    }

    /// The row's one tag, in the web schedule's words and tones: the viewer's
    /// own place first (the accent, as the web's registered tag), else how
    /// full the room is. Nil for an open session the viewer isn't in. A
    /// confirmed place says what it holds (``ScheduleHolding``).
    nonisolated static func stateTag(
        booking: BookingStatusCard.Status?,
        checkedIn: Bool = false,
        room: ScheduleRoomState? = nil,
        holding: ScheduleHolding = .none,
        seatsByDefault: Bool = false
    ) -> (label: String, tone: StatusBadge.Tone, systemImage: String?)? {
        switch booking {
        case .confirmed where checkedIn:
            return (L10n.string("schedule.status.checkedIn"), .accent, "checkmark.circle")
        case .confirmed: return (holding.bookedLabel(seatsByDefault: seatsByDefault), .accent, "checkmark")
        case .waitlisted(let position?): return (L10n.format("schedule.status.waitlistPosition %lld", position), .accent, "clock")
        case .waitlisted(nil): return (L10n.string("schedule.status.waitlisted"), .accent, "clock")
        case .offered: return (L10n.string("schedule.status.offered"), .neutral, nil)
        case .cancelled, nil: break
        }
        switch room {
        case .waitlistOpen: return (L10n.string("schedule.status.waitlist"), .neutral, "clock")
        case .full: return (L10n.string("schedule.status.full"), .neutral, nil)
        case .lastSpot: return (L10n.string("schedule.status.lastSpot"), .warning, nil)
        case .fewLeft: return (L10n.string("schedule.status.fewLeft"), .warning, nil)
        case nil: return nil
        }
    }

    /// With a tag the name runs to two lines at most: past one line the tag
    /// is under it, and a long name shortens rather than pushing the row tall.
    private var titleText: some View {
        Text(title)
            .font(SessionsTypography.rowTitleStrong)
            .foregroundStyle(.primary)
            .lineLimit(tag == nil ? nil : 2)
    }

    /// The name, or a fixture's team lines with its club leading them on a
    /// list spanning businesses.
    @ViewBuilder
    private var titleBlock: some View {
        if let matchup {
            VStack(alignment: .leading, spacing: 2) {
                if let business { businessLine(business) }
                TeamMatchupLines(home: matchup.home, away: matchup.away)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(title)
            }
        } else {
            titleText
        }
    }

    public var body: some View {
        HStack(alignment: .top, spacing: SessionsSpacing.md) {
            ScheduleTimeLayout(alignment: .top) {
                // On a booked row's wash the quiet lines take the primary
                // ink: subdued grey on the accent tint falls under 4.5:1.
                ScheduleTimeColumn(start: start, end: end, tint: timeTint ?? brand.accentColor, endColor: showsBooked ? .primary : .sessionsSubduedText)
            } details: {
                VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                    VStack(alignment: .leading, spacing: 2) {
                        if tagUnderTitle {
                            titleBlock
                            stateBadge
                        } else {
                            // The tag shares only the name's first line, and
                            // only when the whole name fits on it.
                            TitleAndTagLayout(maxTagWidth: tagMaxWidth, spacing: SessionsSpacing.sm) {
                                titleBlock
                                stateBadge
                            }
                        }

                        // Whose session it is, at the row's full width under
                        // the name (a fixture's club leads its team lines).
                        if let business, matchup == nil {
                            businessLine(business)
                        }
                    }

                    if !instructors.isEmpty {
                        // Once the names wrap (accessibility sizes), first-baseline
                        // keeps the avatars with the first line rather than
                        // floating between the lines; on one line, centred.
                        HStack(
                            alignment: dynamicTypeSize.isAccessibilitySize ? .firstTextBaseline : .center,
                            spacing: SessionsSpacing.xs
                        ) {
                            HStack(spacing: -6) {
                                ForEach(instructors.prefix(3)) { instructor in
                                    Avatar(
                                        name: instructor.name,
                                        url: instructor.photoURL,
                                        thumbHash: instructor.photoThumbHash,
                                        size: avatarSize
                                    )
                                }
                            }
                            Text(instructors.map(\.name).formatted(.list(type: .and, width: .narrow)))
                                .font(SessionsTypography.caption)
                                .foregroundStyle(.primary)
                                .lineLimit(dynamicTypeSize.scheduleLineLimit)
                        }
                    }

                    // Only across several locations: a single-location
                    // business's rows are all at the same place.
                    if let place {
                        PublicPlaceLabel(name: place.name, marker: place.marker, color: showsBooked ? .primary : .sessionsSubduedText)
                    }

                    if let party {
                        SchedulePartyChip(party: party)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.sessionsSubduedText)
                .frame(maxHeight: .infinity)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, SessionsSpacing.lg)
        .padding(.vertical, SessionsSpacing.md)
        .background {
            if showsBooked { BookedRowMark().transition(.opacity) }
        }
        // Over, but still listed (today's earlier classes, the Past
        // weeks): quieter, as the web's schedule draws them.
        .opacity(isPast ? 0.6 : 1)
        .contentShape(Rectangle())
        .sessionsAnimation(value: booking)
    }

    private func businessLineText(_ business: BookingRowCard.Business) -> String {
        guard let place = businessPlace?.trimmingCharacters(in: .whitespaces), !place.isEmpty,
              place.compare(business.name, options: [.caseInsensitive, .diacriticInsensitive]) != .orderedSame
        else { return business.name }
        return "\(business.name) · \(place)"
    }

    /// Whose session it is: the business's mark and name, quiet.
    private func businessLine(_ business: BookingRowCard.Business) -> some View {
        HStack(spacing: SessionsSpacing.xs) {
            Avatar(
                name: business.name,
                url: business.iconURL,
                thumbHash: business.iconThumbHash,
                size: avatarSize - 4,
                rounded: true,
                brandFill: true
            )
            .accessibilityHidden(true)
            Text(businessLineText(business))
                .font(SessionsTypography.caption.weight(.medium))
                .foregroundStyle(Color.sessionsSubduedText)
                .lineLimit(dynamicTypeSize.scheduleLineLimit)
        }
    }
}

/// The places the viewer holds on one session — theirs and their guests' —
/// as one row draws them rather than a row each: the guests' faces and
/// "3 places".
public struct ScheduleParty: Sendable, Hashable {
    /// Everyone on it besides the viewer, named or not; an unnamed place
    /// still counts.
    public let guests: [BookingFace]
    /// Every place, the viewer's own included.
    public let places: Int

    public init(guests: [BookingFace], places: Int) {
        self.guests = guests
        self.places = places
    }
}

/// A party on a schedule row: the guests' faces overlapping, then "3 places",
/// in a quiet capsule — the session page's map capsule, small.
struct SchedulePartyChip: View {
    @Environment(\.brandTheme) private var brand
    @ScaledMetric(relativeTo: .caption) private var faceSize: CGFloat = 20
    let party: ScheduleParty

    var body: some View {
        HStack(spacing: SessionsSpacing.xs) {
            let named = party.guests.filter { !$0.name.isEmpty || $0.url != nil }
            if !named.isEmpty {
                HStack(spacing: -6) {
                    ForEach(named.prefix(3)) { face in
                        Avatar(name: face.name, url: face.url, thumbHash: face.thumbHash, size: faceSize)
                            .overlay { Circle().strokeBorder(brand.surfacePrimaryBackground, lineWidth: 1.5) }
                    }
                }
            } else {
                Image(systemName: "person.2.fill")
                    .font(.caption2)
                    .foregroundStyle(brand.accentTextColor)
            }
            Text(L10n.format("schedule.party.places %lld", party.places))
                .font(SessionsTypography.caption.weight(.semibold))
                .foregroundStyle(.primary)
        }
        .padding(.leading, 3)
        .padding(.trailing, SessionsSpacing.sm)
        .padding(.vertical, 3)
        .background(brand.surfacePrimaryText.opacity(0.06), in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        let names = party.guests.map(\.name).filter { !$0.isEmpty }
        let places = L10n.format("schedule.party.places %lld", party.places)
        return names.isEmpty ? places : "\(places): \(names.formatted(.list(type: .and)))"
    }
}

/// A row's name and its tag. While the whole name fits on one line in what
/// the tag leaves, the tag sits at that line's end, level with the name's
/// top; otherwise the name takes the full width and the tag goes on its own
/// line under it, at the leading edge. The tag takes its own width, up to
/// `maxTagWidth` (past that its one-line label shortens).
private struct TitleAndTagLayout: Layout {
    let maxTagWidth: CGFloat
    let spacing: CGFloat

    private struct Arrangement {
        var title: CGSize
        var tag: CGSize
        var titleWidth: CGFloat?
        var beside: Bool
    }

    private func arrange(_ width: CGFloat?, _ subviews: Subviews) -> Arrangement {
        guard subviews.count == 2 else {
            let title = subviews.first?.sizeThatFits(ProposedViewSize(width: width, height: nil)) ?? .zero
            return Arrangement(title: title, tag: .zero, titleWidth: width, beside: true)
        }
        let idealTag = subviews[1].sizeThatFits(.unspecified)
        let tagWidth = min(idealTag.width, maxTagWidth, width ?? .infinity)
        let tag = subviews[1].sizeThatFits(ProposedViewSize(width: tagWidth, height: nil))
        // The name on one line, at its own width.
        let oneLine = subviews[0].sizeThatFits(.unspecified).width
        let besideWidth = width.map { max(0, $0 - tag.width - spacing) }
        if let width, let besideWidth, oneLine > besideWidth + 0.5 {
            let title = subviews[0].sizeThatFits(ProposedViewSize(width: width, height: nil))
            return Arrangement(title: title, tag: tag, titleWidth: width, beside: false)
        }
        let title = subviews[0].sizeThatFits(ProposedViewSize(width: besideWidth, height: nil))
        return Arrangement(title: title, tag: tag, titleWidth: besideWidth, beside: true)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let a = arrange(proposal.width, subviews)
        guard a.beside else {
            return CGSize(width: proposal.width ?? max(a.title.width, a.tag.width), height: a.title.height + spacing + a.tag.height)
        }
        let gap = a.tag.width > 0 ? spacing : 0
        return CGSize(width: proposal.width ?? a.title.width + gap + a.tag.width, height: max(a.title.height, a.tag.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let a = arrange(bounds.width, subviews)
        subviews[0].place(
            at: CGPoint(x: bounds.minX, y: bounds.minY),
            proposal: ProposedViewSize(width: a.titleWidth, height: a.title.height)
        )
        guard subviews.count == 2 else { return }
        let origin = a.beside
            ? CGPoint(x: bounds.maxX - a.tag.width, y: bounds.minY)
            : CGPoint(x: bounds.minX, y: bounds.minY + a.title.height + spacing)
        subviews[1].place(at: origin, proposal: ProposedViewSize(width: a.tag.width, height: a.tag.height))
    }
}

/// A booked row's mark, behind it: the faintest wash of the business's
/// accent, and a short accent bar on the leading edge, rounded on its
/// trailing corners — the web schedule's booked row (#6700, option A).
private struct BookedRowMark: View {
    @Environment(\.brandTheme) private var brand

    /// The brand's smallest radius, held to the bar's width: zero for a
    /// square brand.
    private var barRadius: CGFloat { min(brand.radii.xs, 3) }

    var body: some View {
        brand.accentColor.opacity(0.08)
            .overlay(alignment: .leading) {
                // Rounded as the brand rounds its smallest things, so a
                // square brand gets a square bar.
                UnevenRoundedRectangle(
                    cornerRadii: .init(bottomTrailing: barRadius, topTrailing: barRadius),
                    style: .continuous
                )
                .fill(brand.accentColor)
                .frame(width: 3)
                .padding(.vertical, 10)
            }
            .accessibilityHidden(true)
    }
}

/// How full a session is, as a schedule row says it to a viewer with no
/// place on it — the server's summary (`Session.availability`),
/// never a count. The web's "Full" / "Waitlist" / "1 left" / "Few left".
public enum ScheduleRoomState: Sendable, Hashable {
    /// Sold out, with a waitlist to join.
    case waitlistOpen
    /// Sold out, no waitlist.
    case full
    case lastSpot
    case fewLeft

    /// The room's state from `Session.availability` (`open`,
    /// `fewLeft`, `lastSpot`, `soldOut`) and whether the waitlist takes
    /// sign-ups; nil for an open room or an unknown value.
    public init?(availability: String?, waitlistEnabled: Bool) {
        switch availability {
        case "soldOut": self = waitlistEnabled ? .waitlistOpen : .full
        case "lastSpot": self = .lastSpot
        case "fewLeft": self = .fewLeft
        default: return nil
        }
    }
}

/// A schedule day's heading — "Monday, November 23" — above its card, the
/// same words in every buyer app.
public struct ScheduleDayHeading: View {
    /// How loud the day is: a section of its own on a schedule page, or a
    /// step down under a "Schedule" section title (Go's business page), so
    /// the two headings don't compete.
    public enum Level: Sendable {
        case section
        case subsection
    }

    private let date: Date
    private let level: Level

    public init(_ date: Date, level: Level = .section) {
        self.date = date
        self.level = level
    }

    public var body: some View {
        Text(date.formatted(SessionsDateFormat.style().weekday(.wide).month(.wide).day()))
            .font(level == .section ? SessionsTypography.sectionTitle : SessionsTypography.rowTitleStrong)
            .accessibilityAddTraits(.isHeader)
    }
}
