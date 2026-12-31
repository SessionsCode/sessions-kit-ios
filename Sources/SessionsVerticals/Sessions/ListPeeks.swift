import SwiftUI
import SessionsDesignSystem
import SessionsModels

// What a press and hold on a buyer list shows: the row's session or business
// larger, on ``SessionsPeekCard`` — the same family as the booked session
// page's peeks (``SessionPeeks.swift``): a picture edge to edge on top when
// there is one, then its words at one inset. Under it, the tap's own
// destination first, then what the row's object already offers elsewhere
// (the class's other dates, an instructor's sessions, directions). A tap
// still opens what it opened.

// MARK: - Schedule session

/// A schedule row's session, larger: its cover across the top, the class's
/// name over its title, the day and times on the business's clock, the
/// row's state, who leads it, where, and the description's opening lines.
struct ScheduleSessionPeek: View {
    let row: ScheduleSession
    let timeZone: TimeZone
    let tag: (label: String, tone: StatusBadge.Tone, systemImage: String?)?

    @Environment(\.brandTheme) private var brand

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let cover = row.cover {
                SessionsPeekMedia(height: 176) {
                    SessionCoverArt(cover, pointSize: 480)
                        .frame(width: SessionsPeekCard<EmptyView>.width, height: 176)
                        .clipped()
                }
            }
            SessionsPeekCaption(eyebrow: eyebrow, title: row.title, subtitle: when) {
                VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                    if let tag {
                        StatusBadge(tag.label, tone: tag.tone, systemImage: tag.systemImage)
                            .fixedSize()
                    }
                    if !row.instructors.isEmpty {
                        HStack(spacing: SessionsSpacing.xs) {
                            HStack(spacing: -6) {
                                ForEach(row.instructors.prefix(3)) { instructor in
                                    Avatar(name: instructor.name, url: instructor.photoURL, thumbHash: instructor.photoThumbHash, size: 24)
                                }
                            }
                            Text(L10n.names(row.instructors.map(\.name), width: .narrow))
                                .font(SessionsTypography.caption)
                                .foregroundStyle(brand.surfacePrimaryText)
                                .lineLimit(1)
                        }
                    }
                    if let place = row.locationName?.nilIfBlank {
                        Label(place, systemImage: "mappin.and.ellipse")
                            .font(SessionsTypography.caption)
                            .foregroundStyle(brand.surfacePrimaryTextSubdued)
                            .lineLimit(1)
                    }
                    if let description = row.description?.nilIfBlank {
                        Text(description)
                            .font(SessionsTypography.body)
                            .foregroundStyle(brand.surfacePrimaryText)
                            .lineLimit(4)
                    }
                }
                .padding(.top, SessionsSpacing.sm)
            }
        }
    }

    /// The class it's a date of, when its title says something else.
    private var eyebrow: String? {
        guard let activity = row.activityName?.nilIfBlank,
              activity.compare(row.title, options: [.caseInsensitive, .diacriticInsensitive]) != .orderedSame
        else { return nil }
        return activity
    }

    /// "Fri, Dec 18 · 9:30 – 10:20 AM", on the business's clock.
    private var when: String {
        let day = SessionsDateFormat.shortDay(row.startAt.date, timeZone: timeZone)
        let times = SessionsDateFormat.timeRange(start: row.startAt.date, end: row.endAt?.date, timeZone: timeZone)
        return "\(day) · \(times)"
    }
}

/// What a schedule row's long press offers besides its peek. Each is the
/// schedule's own (its filters) or the session page's (directions); nil
/// leaves it out.
public struct ScheduleSessionPeekActions {
    /// The tap's own: the session's page.
    public var open: @MainActor () -> Void
    /// The class's other dates on this schedule — the session page's "More
    /// dates for …" — when it has more than one.
    public var moreOf: (@MainActor () -> Void)?
    /// One instructor's sessions on this schedule — "More from …".
    public var moreFrom: (@MainActor (String) -> Void)?

    public init(
        open: @escaping @MainActor () -> Void,
        moreOf: (@MainActor () -> Void)? = nil,
        moreFrom: (@MainActor (String) -> Void)? = nil
    ) {
        self.open = open
        self.moreOf = moreOf
        self.moreFrom = moreFrom
    }
}

public extension View {
    /// A press and hold on a schedule row: ``ScheduleSessionPeek``, with the
    /// tap's own action, the class's other dates and its instructors'
    /// sessions, and directions to the place under it.
    func scheduleSessionPeek(_ row: ScheduleSession, isEnabled: Bool = true, actions: ScheduleSessionPeekActions) -> some View {
        modifier(ScheduleSessionPeekModifier(row: row, isEnabled: isEnabled, actions: actions))
    }
}

private struct ScheduleSessionPeekModifier: ViewModifier {
    let row: ScheduleSession
    let isEnabled: Bool
    let actions: ScheduleSessionPeekActions

    @Environment(\.timeZone) private var timeZone
    @Environment(\.businessVocabulary) private var vocabulary
    @Environment(\.openURL) private var openURL

    func body(content: Content) -> some View {
        content.sessionsPeek(isEnabled: isEnabled) {
            Button(action: actions.open) {
                Label(openTitle, systemImage: row.booking == .confirmed ? "ticket" : "arrow.up.forward.app")
            }
            if actions.moreOf != nil || (actions.moreFrom != nil && !row.instructors.isEmpty) {
                Section {
                    if let moreOf = actions.moreOf, let activity = (row.activityName?.nilIfBlank ?? row.title.nilIfBlank) {
                        Button(action: moreOf) {
                            Label(L10n.format("sessionDetail.moreOf %@", activity), systemImage: "calendar")
                        }
                    }
                    if let moreFrom = actions.moreFrom {
                        ForEach(row.instructors.prefix(3)) { instructor in
                            Button { moreFrom(instructor.name) } label: {
                                Label(L10n.format("sessionDetail.moreFrom %@", instructor.name), systemImage: "person.crop.circle")
                            }
                        }
                    }
                }
            }
            if let place {
                Section {
                    Menu {
                        ForEach(place.fact(openURL: openURL).menu) { item in
                            Button(action: item.action) { Label(item.title, systemImage: item.systemImage) }
                        }
                    } label: {
                        Label(L10n.string("sessionDetail.directions"), systemImage: "map")
                    }
                }
            }
        } preview: {
            ScheduleSessionPeek(row: row, timeZone: timeZone, tag: tag)
        }
    }

    /// "View booking" over a place the viewer holds, else "Open".
    private var openTitle: String {
        row.booking == .confirmed ? L10n.string("showtimes.viewBooking") : L10n.string("schedule.peek.open", table: .schedule)
    }

    private var tag: (label: String, tone: StatusBadge.Tone, systemImage: String?)? {
        ScheduleSessionRow.stateTag(
            booking: row.booking,
            checkedIn: row.checkedIn,
            room: row.room,
            holding: row.holding,
            seatsByDefault: vocabulary.spot == .seat
        )
    }

    /// Where it's held, with an address to find: an online session or a
    /// place with only a name has no directions to give.
    private var place: SessionPlace? {
        guard let name = row.locationName?.nilIfBlank, row.locationAddress?.nilIfBlank != nil else { return nil }
        return SessionPlace(name: name, address: row.locationAddress, latitude: nil, longitude: nil)
    }
}

// MARK: - Favorites

/// A long-press menu's heart: adds a business or an instructor to the
/// viewer's favourites, or takes them off, signing them in first — the same
/// change the page's heart makes (``FavoriteBusinessButton``,
/// ``FavoriteInstructorButton``).
public struct FavoriteMenuButton: View {
    public enum Target: Sendable, Hashable {
        case business(ID)
        case instructor(ID)
    }

    let target: Target
    let name: String

    @Environment(VerticalsHost.self) private var host

    public init(_ target: Target, name: String) {
        self.target = target
        self.name = name
    }

    public var body: some View {
        let favorites = FavoritesModel.shared(for: host)
        let on = switch target {
        case .business(let id): favorites.businesses.contains(id)
        case .instructor(let id): favorites.instructors.contains(id)
        }
        Button {
            host.whenSignedIn {
                Task {
                    await favorites.load()
                    switch target {
                    case .business(let id): await favorites.toggleBusiness(id, name: name)
                    case .instructor(let id): await favorites.toggleInstructor(id, name: name)
                    }
                }
            }
        } label: {
            Label(L10n.string(on ? "favorites.remove" : "favorites.add"), systemImage: on ? "heart.slash" : "heart")
        }
    }
}
