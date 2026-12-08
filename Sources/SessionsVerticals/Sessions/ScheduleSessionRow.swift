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
        marksBooked: Bool = false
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
                ScheduleTimeColumn(start: start, end: end, tint: brand.accentColor, endColor: showsBooked ? .primary : .sessionsSubduedText)
            } details: {
                VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                    Text(title)
                        .font(SessionsTypography.rowTitleStrong)
                        .foregroundStyle(.primary)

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
        .contentShape(Rectangle())
        .sessionsAnimation(value: booking)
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
