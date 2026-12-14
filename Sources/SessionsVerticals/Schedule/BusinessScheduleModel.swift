import Foundation
import Observation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

// A business's public schedule — its upcoming sessions, a page at a time —
// for the Schedule screen both buyer apps show (Blueprint's Schedule tab, the
// schedule Sessions Go pushes over a business's page) and the few rows the
// home page previews in its schedule slot.

/// One upcoming session on a business's schedule.
public struct ScheduleSession: Identifiable, Sendable, Hashable {
    public let id: ID
    public let title: String
    public let activityName: String?
    /// Matches a deep-linked `?activity=` id to its name, which the filters
    /// key on.
    public let activityId: ID?
    public let description: String?
    public let startAt: DateTime
    public let endAt: DateTime?
    public let locationName: String?
    public let locationAddress: String?
    /// Where it's held, for the per-location page's switcher; nil (online,
    /// or no place set) shows at every location.
    public let locationId: ID?
    public let instructors: [SessionDetailContent.Instructor]
    public let cost: Int
    public let isRecurring: Bool
    /// The viewer's place on it, when they hold or are queued for one.
    public let booking: BookingStatusCard.Status?
    /// The activity's cover art, when it has one.
    public let cover: BookingRowCard.Cover?
    /// The viewer's confirmed place has been checked in at the door.
    public let checkedIn: Bool
    /// What the viewer's confirmed place holds — spots, guests — for the
    /// row's Booked tag.
    public let holding: ScheduleHolding
    /// How full it is, for the row's Few left / Full tag.
    public let room: ScheduleRoomState?

    public init(
        id: ID,
        title: String,
        activityName: String? = nil,
        activityId: ID? = nil,
        description: String? = nil,
        startAt: DateTime,
        endAt: DateTime? = nil,
        locationName: String? = nil,
        locationAddress: String? = nil,
        locationId: ID? = nil,
        instructors: [SessionDetailContent.Instructor] = [],
        cost: Int = 0,
        isRecurring: Bool = false,
        booking: BookingStatusCard.Status? = nil,
        cover: BookingRowCard.Cover? = nil,
        checkedIn: Bool = false,
        holding: ScheduleHolding = .none,
        room: ScheduleRoomState? = nil
    ) {
        self.id = id
        self.title = title
        self.activityName = activityName
        self.activityId = activityId
        self.description = description
        self.startAt = startAt
        self.endAt = endAt
        self.locationName = locationName
        self.locationAddress = locationAddress
        self.locationId = locationId
        self.instructors = instructors
        self.cost = cost
        self.isRecurring = isRecurring
        self.booking = booking
        self.cover = cover
        self.checkedIn = checkedIn
        self.holding = holding
        self.room = room
    }

    public var instructorNames: [String] { instructors.map(\.name) }

    /// What the session's page can draw before it loads: the date, its
    /// instructors, the place and About, all of which the schedule query
    /// selected. The "All dates" row's place is held for a repeating
    /// activity, or when the list holds another of its dates.
    /// `zoom` is the list the row sat in, when it zooms into the page
    /// (``SessionZoomScope``).
    public func preview(brand: BrandTheme? = nil, hasOtherDates: Bool = false, zoom: SessionZoomScope? = nil) -> SessionDetailPreview {
        SessionDetailPreview(
            id: id,
            title: title,
            startAt: startAt.date,
            endAt: endAt?.date,
            description: description,
            locationName: locationName,
            locationAddress: locationAddress,
            instructors: instructors,
            booking: booking,
            brand: brand,
            reservesDatesLink: isRecurring || hasOtherDates,
            cover: cover,
            // The schedule's query selects the activity's photo.
            knowsCover: true,
            zoom: zoom?.source(id.rawValue)
        )
    }

    /// The activities that appear more than once in `rows`, for
    /// ``preview(brand:hasOtherDates:)``.
    public static func repeatingActivities(_ rows: [ScheduleSession]) -> Set<ID> {
        Set(
            Dictionary(grouping: rows.compactMap(\.activityId), by: { $0 })
                .filter { $0.value.count > 1 }
                .keys
        )
    }

    /// Rows grouped into calendar days, in time order.
    public static func days(_ rows: [ScheduleSession], calendar: Calendar = .current) -> [ScheduleDay] {
        Dictionary(grouping: rows) { calendar.startOfDay(for: $0.startAt.date) }
            .map { ScheduleDay(date: $0.key, rows: $0.value.sorted { $0.startAt.date < $1.startAt.date }) }
            .sorted { $0.date < $1.date }
    }
}

/// A calendar day's sessions, under its "Monday, November 23" heading.
public struct ScheduleDay: Identifiable, Sendable, Hashable {
    public let date: Date
    public let rows: [ScheduleSession]
    public var id: Date { date }
}

@MainActor
@Observable
public final class BusinessScheduleModel {
    public private(set) var status: LoadStatus<[ScheduleSession]> = .idle
    public private(set) var loadingMore = false

    public let handle: String
    private let client: GraphQLClient
    private var cursor: String?
    private var hasNextPage = true

    public init(client: GraphQLClient, handle: String) {
        self.client = client
        self.handle = handle
        // Opens on the first page as it was last time; `load` refreshes it in place.
        if let cached = client.cached(BusinessScheduleQuery(variables: .init(handle: handle, after: nil)))?.business {
            apply(cached.scheduledSessions, replacing: true)
        }
    }

    /// The rows loaded so far (none while it first loads).
    public var rows: [ScheduleSession] {
        if case .loaded(let rows) = status { return rows }
        return []
    }

    /// The first page again, in place of whatever is on screen. The skeleton
    /// only when nothing is.
    public func load() async {
        let refreshing: Bool
        if case .loaded = status { refreshing = true } else { refreshing = false }
        if !refreshing { status = .loading }
        do {
            let result = try await client.run(BusinessScheduleQuery(variables: .init(handle: handle, after: nil)))
            guard let business = result.business else {
                status = .failed(L10n.string("schedule.notFound", table: .schedule))
                return
            }
            apply(business.scheduledSessions, replacing: true)
        } catch {
            // A failed refresh leaves what is on screen.
            if refreshing { return }
            status = error.isCancellation ? .idle : .failed(error.sessionsFriendlyMessage)
        }
    }

    /// The next page, once the list nears its end.
    public func loadMoreIfNeeded(currentItem: ScheduleSession) async {
        guard hasNextPage, !loadingMore, case .loaded(let rows) = status else { return }
        guard rows.suffix(5).contains(where: { $0.id == currentItem.id }) else { return }
        loadingMore = true
        defer { loadingMore = false }
        do {
            let result = try await client.run(BusinessScheduleQuery(variables: .init(handle: handle, after: cursor)))
            guard let connection = result.business?.scheduledSessions else { return }
            apply(connection, replacing: false)
        } catch {
            // Soft-fail: keep what we have; the next row to appear retries.
        }
    }

    private func apply(_ connection: GraphQLPageConnection<BusinessScheduleQuery.Session>, replacing: Bool) {
        let page = connection.nodes.compactMap(Self.row(from:))
        cursor = connection.pageInfo.endCursor
        hasNextPage = connection.pageInfo.hasNextPage
        let next = replacing ? page : rows + page
        // The same rows again redraw nothing.
        if case .loaded(let current) = status, current == next { return }
        status = .loaded(next)
    }

    nonisolated static func row(from session: BusinessScheduleQuery.Session) -> ScheduleSession? {
        guard let startAt = session.startAt, !session.isHiddenLeagueFixture else { return nil }
        return ScheduleSession(
            id: session.id,
            title: session.name ?? session.activity?.name ?? L10n.string("schedule.untitledSession", table: .schedule),
            activityName: session.activity?.name,
            activityId: session.activity?.id,
            description: session.activity?.description,
            startAt: startAt,
            endAt: session.endAt,
            locationName: session.location?.name,
            locationAddress: session.location?.address,
            locationId: session.location?.id,
            instructors: session.staff.map {
                SessionDetailContent.Instructor(
                    id: $0.staffMember.id,
                    name: $0.staffMember.name.full,
                    photoURL: $0.staffMember.profileImage?.url.flatMap(URL.init(string:)),
                    photoThumbHash: $0.staffMember.profileImage?.thumbhash
                )
            },
            cost: session.cost,
            isRecurring: session.activity?.isRecurring ?? false,
            // A held place first, as the session's page reads it.
            booking: (session.myBooking ?? session.myWaitlistBooking).flatMap {
                BookingStatusCard.Status(bookingStatus: $0.status, waitlistPosition: $0.waitlistPosition)
            },
            cover: session.activity?.coverImage.flatMap { image in
                URL(string: image.url).map { BookingRowCard.Cover(url: $0, thumbHash: image.thumbhash) }
            },
            checkedIn: session.myBooking?.checkedInAt != nil,
            holding: session.holding,
            room: ScheduleRoomState(
                availability: session.availability,
                waitlistEnabled: session.registration?.waitlist?.enabled ?? false
            )
        )
    }
}

/// A business's upcoming sessions, a page at a time — the first page with no
/// `after`. Both buyer apps send it for their Schedule screen and the home
/// page's schedule slot.
public struct BusinessScheduleQuery: CachedGraphQLOperation {
    public static let operationName = "BusinessSchedule"
    public static let document = """
    query BusinessSchedule($handle: String!, $after: String) {
      business(handle: $handle) {
        id
        scheduledSessions(starting: { upcoming: true }, sort: startAsc, first: 30, after: $after) {
          nodes {
            id
            name
            startAt
            endAt
            cost: price
            activity { id name description structure type isRecurring coverImage { url(width: 320) thumbhash } }
            registration { status restrictions { individuals { allowed } } waitlist { enabled } }
            # How full the room is (never a count): the row's Few left / Full tag.
            availability
            location { id name address }
            staff {
              staffMember {
                id
                name { full }
                profileImage { url(width: 96) thumbhash }
              }
            }
            # The viewer's place, and what it holds: the Booked tag names the
            # spots ("Spots 4, 6, 9") or the party ("You + 2").
            myBooking { id status checkedInAt admissions spot { label } tickets { spot { label } } }
            myWaitlistBooking { id status waitlistPosition }
            myGuestBookings { id spot { label } }
          }
          pageInfo { endCursor hasNextPage }
        }
      }
    }
    """

    public struct Variables: Encodable, Sendable {
        let handle: String
        let after: String?
    }

    public struct Session: Decodable, Sendable {
        struct Activity: Decodable, Sendable {
            struct CoverImage: Decodable, Sendable {
                let url: String
                let thumbhash: String?
            }
            let id: ID
            let name: String
            let description: String?
            let structure: String?
            /// The activity's type ("performance.theater"): a performance's
            /// spots are seats.
            var type: String? = nil
            let isRecurring: Bool?
            let coverImage: CoverImage?
        }

        struct Registration: Decodable, Sendable {
            struct Restrictions: Decodable, Sendable {
                struct Individuals: Decodable, Sendable { let allowed: Bool }
                let individuals: Individuals
            }
            struct Waitlist: Decodable, Sendable { let enabled: Bool }
            let status: String
            let restrictions: Restrictions
            var waitlist: Waitlist? = nil
        }

        struct Location: Decodable, Sendable {
            let id: ID
            let name: String
            let address: String?
        }

        struct StaffAssignment: Decodable, Sendable {
            struct StaffMember: Decodable, Sendable {
                struct Name: Decodable, Sendable { let full: String }
                struct ProfileImage: Decodable, Sendable {
                    let url: String?
                    let thumbhash: String?
                }
                let id: ID
                let name: Name
                let profileImage: ProfileImage?
            }
            let staffMember: StaffMember
        }

        struct SpotLabel: Decodable, Sendable { let label: String? }
        struct Ticket: Decodable, Sendable { var spot: SpotLabel? = nil }

        /// The viewer's place on the session.
        struct ViewerBooking: Decodable, Sendable {
            let id: ID
            let status: String
            var waitlistPosition: Int? = nil
            /// Set once the door has checked the party in.
            var checkedInAt: String? = nil
            /// How many people the party admits.
            var admissions: Int? = nil
            var spot: SpotLabel? = nil
            /// Each of a party's tickets, with its own spot on a map.
            var tickets: [Ticket]? = nil

            /// Its spots: each ticket's, else the booking's one.
            var spotLabels: [String] {
                let fromTickets = (tickets ?? []).compactMap { $0.spot?.label }
                return fromTickets.isEmpty ? [spot?.label].compactMap { $0 } : fromTickets
            }
        }

        /// A guest the viewer booked: one person, maybe on a spot.
        struct GuestBooking: Decodable, Sendable {
            let id: ID
            var spot: SpotLabel? = nil
        }

        let id: ID
        let name: String?
        let startAt: DateTime?
        let endAt: DateTime?
        let cost: Int
        let activity: Activity?
        let registration: Registration?
        /// `open`, `fewLeft`, `lastSpot` or `soldOut`.
        var availability: String? = nil
        let location: Location?
        let staff: [StaffAssignment]
        let myBooking: ViewerBooking?
        let myWaitlistBooking: ViewerBooking?
        var myGuestBookings: [GuestBooking]? = nil

        /// What the viewer's confirmed place holds, for the Booked tag.
        var holding: ScheduleHolding {
            guard let myBooking else { return .none }
            let guests = myGuestBookings ?? []
            return ScheduleHolding(
                spotLabels: myBooking.spotLabels + guests.compactMap { $0.spot?.label },
                partySize: max(1, myBooking.admissions ?? 1) + guests.count,
                seats: activity?.type.map { BusinessVocabulary.activityIsPerformance(type: $0) }
            )
        }

        /// The web's `hidesFromPublicCalendar`: a league's fixtures live on the
        /// league page, and only a game individuals can still sign up for (a
        /// drop-in) shows on the schedule.
        var isHiddenLeagueFixture: Bool {
            guard activity?.structure == "league" else { return false }
            return registration?.status != "open"
                || registration?.restrictions.individuals.allowed != true
        }
    }

    public struct Data: Decodable, Sendable {
        public struct Business: Decodable, Sendable {
            let id: ID
            let scheduledSessions: GraphQLPageConnection<Session>
        }
        let business: Business?
    }

    public let variables: Variables
}
