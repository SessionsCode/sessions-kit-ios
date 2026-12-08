#if canImport(UIKit)
import Foundation
import Observation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels
import SessionsVerticals

/// Cursor-paginated bookings for Account › Schedule, filtered to
/// the selected business and a time window (upcoming / past).
struct AccountScheduleQuery: CachedGraphQLOperation {
    static let operationName = "AccountSchedule"
    static let document = """
    query AccountSchedule($time: ActivityRegistrationTimeFilter, $after: String) {
      me {
        bookings(first: 20, time: $time, after: $after) {
          nodes {
            id
            status
            checkedInAt
            session {
              id
              name
              startAt
              endAt
              activity { id name description isRecurring coverImage { url(width: 320) thumbhash } business { id handle name brand { icon { url thumbhash } } } }
              location { id name address }
              staff {
                staffMember {
                  id
                  name { full }
                  profileImage { url(width: 96) thumbhash }
                }
              }
              match {
                homeCompetitor { id name abbreviation colors { values textColors on } }
                awayCompetitor { id name abbreviation colors { values textColors on } }
              }
            }
          }
          pageInfo { endCursor hasNextPage }
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let time: String
        let after: String?
    }

    struct Data: Decodable, Sendable {
        struct Me: Decodable, Sendable {
            let bookings: GraphQLPageConnection<BlueprintAccountQuery.Data.Me.Booking>
        }
        let me: Me?
    }

    let variables: Variables
}

@MainActor
@Observable
final class AccountScheduleModel {
    enum Window: String, CaseIterable, Identifiable {
        case upcoming, past
        var id: String { rawValue }
        var filter: String { rawValue }
    }

    private(set) var rows: [AccountModel.BookingRow] = []
    private(set) var loading = false
    private(set) var loadingMore = false
    var error: String?
    private var cursor: String?
    private var hasNextPage = true

    var window: Window {
        didSet { if oldValue != window { Task { await reload() } } }
    }

    private let client: GraphQLClient
    let handle: String

    init(client: GraphQLClient, handle: String, window: Window = .upcoming) {
        self.client = client
        self.handle = handle
        self.window = window
        // Opens on the first page as it was last time.
        showKeptFirstPage()
    }

    /// The window's first page as it was last time, if it's kept; whether
    /// anything is now on screen.
    @discardableResult
    private func showKeptFirstPage() -> Bool {
        guard let connection = client.cached(
            AccountScheduleQuery(variables: .init(time: window.filter, after: nil))
        )?.me?.bookings else { return false }
        let mapped = connection.nodes.compactMap { Self.row(from: $0, handle: handle) }
        if mapped != rows { rows = mapped }
        cursor = connection.pageInfo.endCursor
        hasNextPage = connection.pageInfo.hasNextPage
        return true
    }

    func reload() async {
        // The window's kept first page while it refreshes; the skeleton only
        // when there's none.
        if !showKeptFirstPage() {
            rows = []
            cursor = nil
            hasNextPage = true
            loading = true
        }
        defer { loading = false }
        await fetch(replacing: true)
    }

    func loadMoreIfNeeded(currentItem: AccountModel.BookingRow) async {
        guard hasNextPage, !loadingMore, !loading else { return }
        guard rows.suffix(5).contains(where: { $0.id == currentItem.id }) else { return }
        loadingMore = true
        defer { loadingMore = false }
        await fetch(replacing: false)
    }

    /// The next page, or — `replacing` — the first page again in place of
    /// whatever is on screen.
    private func fetch(replacing: Bool) async {
        do {
            let result = try await client.run(
                AccountScheduleQuery(variables: .init(time: window.filter, after: replacing ? nil : cursor))
            )
            guard let connection = result.me?.bookings else { return }
            let mapped = connection.nodes.compactMap { Self.row(from: $0, handle: handle) }
            if replacing {
                if mapped != rows { rows = mapped }
            } else {
                rows.append(contentsOf: mapped)
            }
            cursor = connection.pageInfo.endCursor
            hasNextPage = connection.pageInfo.hasNextPage
        } catch {
            // A cancelled page (the view left) is not an error to show, and
            // a failed refresh leaves the kept page on screen.
            if !error.isCancellation, !(replacing && !rows.isEmpty) {
                self.error = error.sessionsFriendlyMessage
            }
        }
    }

    /// A booking held at the activity rather than a session has nothing to
    /// place on a schedule, so it is skipped.
    private static func row(
        from booking: BlueprintAccountQuery.Data.Me.Booking,
        handle: String
    ) -> AccountModel.BookingRow? {
        guard let session = booking.session,
              session.activity?.business?.handle == handle else { return nil }
        return AccountModel.BookingRow(
            id: booking.id,
            sessionId: session.id,
            // A league fixture reads by its matchup, not "Week 6 · Court B".
            title: session.match?.matchupTitle
                ?? session.name
                ?? session.activity?.name
                ?? L10n.string("mySessions.untitled"),
            startAt: session.startAt,
            endAt: session.endAt,
            locationName: session.location?.name,
            status: booking.status,
            checkedIn: booking.checkedInAt != nil,
            matchup: session.match?.matchup,
            locationAddress: session.location?.address,
            description: session.activity?.description,
            instructors: (session.staff ?? []).map {
                .init(
                    id: $0.staffMember.id,
                    name: $0.staffMember.name.full,
                    photoURL: $0.staffMember.profileImage?.url.flatMap(URL.init(string:)),
                    photoThumbHash: $0.staffMember.profileImage?.thumbhash
                )
            },
            knowsDetails: session.staff != nil,
            isRecurring: session.activity?.isRecurring ?? false,
            cover: session.activity?.coverImage.flatMap { image in
                URL(string: image.url).map { BookingRowCard.Cover(url: $0, thumbHash: image.thumbhash) }
            },
            business: session.activity?.business.flatMap(AccountModel.BookingRow.business(of:)),
            activityName: session.activity?.name
        )
    }
}
#endif
