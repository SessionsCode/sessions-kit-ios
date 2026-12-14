import SessionsDesignSystem
import SwiftUI

/// One session on a buyer schedule — the same row in Blueprint and Go, as
/// on Android, the web and the embed: the start time in the accent over the
/// end time, then the session's name, its instructors with their photos, and
/// — for a business with more than one location — the place's dot and name.
/// No price: that's on the session's page and in checkout. One tag under the
/// name says the row's state, with the web schedule's words and tones:
/// Checked in, Booked, #3 on waitlist, Spot offered for the viewer's own
/// place; else Full, Waitlist, 1 left or Few left for the room.
public struct ScheduleSessionRow: View {
    @Environment(\.brandTheme) private var brand
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Grows with the instructor names beside it, so it doesn't shrink to a
    /// speck next to accessibility-size text.
    @ScaledMetric(relativeTo: .caption) private var avatarSize: CGFloat = 22

    private let title: String
    private let start: Date
    private let end: Date?
    private let instructors: [SessionDetailContent.Instructor]
    private let place: (name: String, marker: PlaceMarker)?
    private let cover: BookingRowCard.Cover?
    private let booking: BookingStatusCard.Status?
    private let checkedIn: Bool
    private let room: ScheduleRoomState?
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
    /// - Parameter cover: the class's cover art, drawn as a thumbnail at the
    ///   row's end when it has one (Android's `CoverThumbnail` beside it).
    /// - Parameter booking: the viewer's place on it, when they hold one.
    /// - Parameter checkedIn: the viewer's confirmed place has been checked
    ///   in at the door (`Booking.checkedInAt`).
    /// - Parameter room: how full the session is, for a viewer with no place.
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
        cover: BookingRowCard.Cover? = nil,
        booking: BookingStatusCard.Status? = nil,
        checkedIn: Bool = false,
        room: ScheduleRoomState? = nil,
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
        self.cover = cover
        self.booking = booking
        self.checkedIn = checkedIn
        self.room = room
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

    /// The row's one tag, in the web schedule's words and tones: the viewer's
    /// own place first (the accent, as the web's registered tag), else how
    /// full the room is. Nil for an open session the viewer isn't in.
    nonisolated static func stateTag(
        booking: BookingStatusCard.Status?,
        checkedIn: Bool = false,
        room: ScheduleRoomState? = nil
    ) -> (label: String, tone: StatusBadge.Tone, systemImage: String?)? {
        switch booking {
        case .confirmed where checkedIn:
            return (L10n.string("schedule.status.checkedIn"), .accent, "checkmark.circle")
        case .confirmed: return (L10n.string("schedule.status.booked"), .accent, "checkmark")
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

    public var body: some View {
        HStack(alignment: .top, spacing: SessionsSpacing.md) {
            ScheduleTimeLayout(alignment: .top) {
                // On a booked row's wash the quiet lines take the primary
                // ink: subdued grey on the accent tint falls under 4.5:1.
                ScheduleTimeColumn(start: start, end: end, tint: timeTint ?? brand.accentColor, endColor: showsBooked ? .primary : .sessionsSubduedText)
            } details: {
                VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                    VStack(alignment: .leading, spacing: 2) {
                        if let matchup {
                            // The club leads a fixture on a list spanning
                            // businesses; the team lines are its title.
                            if let business { businessLine(business) }
                            TeamMatchupLines(home: matchup.home, away: matchup.away)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(title)
                        } else {
                            Text(title)
                                .font(SessionsTypography.rowTitleStrong)
                                .foregroundStyle(.primary)
                        }
                        if let business, matchup == nil {
                            businessLine(business)
                        }
                    }

                    if let tag = Self.stateTag(booking: booking, checkedIn: checkedIn, room: room) {
                        StatusBadge(tag.label, tone: tag.tone, systemImage: tag.systemImage, filled: showsBooked)
                            .transition(.sessionsCollapse)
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
            }

            Spacer(minLength: 0)

            // The class's cover art, when it has one.
            if let cover {
                SessionCoverArt(cover, pointSize: 48)
                    .frame(width: 48, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: min(11, brand.radii.md), style: .continuous))
                    .accessibilityHidden(true)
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
        Text(date.formatted(.dateTime.weekday(.wide).month(.wide).day()))
            .font(level == .section ? SessionsTypography.sectionTitle : SessionsTypography.rowTitleStrong)
            .accessibilityAddTraits(.isHeader)
    }
}
