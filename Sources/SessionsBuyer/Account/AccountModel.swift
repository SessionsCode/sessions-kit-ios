#if canImport(UIKit)
import Foundation
import Observation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels
import SessionsVerticals

@MainActor
@Observable
final class AccountModel {
    var status: LoadStatus<Payload> = .idle

    struct Payload: Sendable, Hashable {
        let user: User
        let upcoming: [BookingRow]
        let previous: [BookingRow]
        let purchases: [PurchaseRow]
        let challenges: [ChallengesModel.ChallengeItem]
    }

    struct User: Sendable, Hashable {
        let id: ID
        let name: String
        let email: String?
        var photoURL: URL?
        var photoThumbHash: String?
    }

    struct BookingRow: Identifiable, Sendable, Hashable {
        let id: ID
        let sessionId: ID
        let title: String
        let startAt: DateTime?
        let endAt: DateTime?
        let locationName: String?
        let status: String
        /// Checked in at the door — a past booking they attended (My
        /// schedule's query selects it; the account hub's doesn't).
        var checkedIn = false
        /// A league fixture's sides, drawn as team lines in place of the title.
        var matchup: BookingRowCard.Matchup? = nil
        var locationAddress: String? = nil
        var description: String? = nil
        var instructors: [SessionDetailContent.Instructor] = []
        /// Whether the row's query selected the instructors and About (My
        /// schedule's does; the account hub's doesn't).
        var knowsDetails = false
        var isRecurring = false
        /// The activity's cover art, when it has one.
        var cover: BookingRowCard.Cover? = nil
        /// The business's mark, on the corner of the row's staff photos.
        var business: BookingRowCard.Business? = nil
        /// The class it's a session of, for Account › Schedule's Activity
        /// filter and search.
        var activityName: String? = nil

        static func business(of business: BlueprintAccountQuery.Data.Me.Booking.Session.Activity.Business) -> BookingRowCard.Business? {
            guard let name = business.name?.nilIfBlank else { return nil }
            return BookingRowCard.Business(
                name: name,
                iconURL: business.brand?.icon?.url.flatMap(URL.init(string:)),
                iconThumbHash: business.brand?.icon?.thumbhash
            )
        }

        /// Who runs it, as the row's faces.
        var staffFaces: [BookingFace] {
            instructors.map { BookingFace(id: $0.id.rawValue, name: $0.name, url: $0.photoURL, thumbHash: $0.photoThumbHash) }
        }

        /// What the session's page can draw before it loads: when and where,
        /// the viewer's place on it, who leads it and About.
        var preview: SessionDetailPreview {
            SessionDetailPreview(
                id: sessionId,
                title: title,
                startAt: startAt?.date,
                endAt: endAt?.date,
                description: description,
                locationName: locationName,
                locationAddress: locationAddress,
                instructors: instructors,
                booking: BookingStatusCard.Status(bookingStatus: status),
                knowsDetails: knowsDetails,
                reservesDatesLink: isRecurring,
                cover: cover,
                // My schedule's query selects the photo with the details.
                knowsCover: knowsDetails
            )
        }
    }

    /// Something the viewer owns, shared with Sessions Go.
    typealias PurchaseRow = OwnedProduct

    /// A refresh failed over content already on screen: it stays, and this toasts.
    var notice: Toast?

    private let rootClient: GraphQLClient
    private let businessHandle: String
    /// Whether the app has the next-booking widget to keep in step.
    private let updatesBookingSurfaces: Bool

    init(rootClient: GraphQLClient, businessHandle: String, updatesBookingSurfaces: Bool = true) {
        self.rootClient = rootClient
        self.businessHandle = businessHandle
        self.updatesBookingSurfaces = updatesBookingSurfaces
        // Opens on the account as it was last time; `load` refreshes it in place.
        if let cached = rootClient.cached(BlueprintAccountQuery()), let payload = Self.payload(from: cached, handle: businessHandle) {
            status = .loaded(payload)
        }
    }

    /// Loads the account. The skeleton shows on the first load only: a
    /// refresh (pull to refresh, coming back from a pushed screen) keeps the
    /// loaded content up and swaps it in place.
    func load() async {
        let refreshing: Bool
        if case .loaded = status { refreshing = true } else { refreshing = false }
        if !refreshing { status = .loading }
        do {
            let result = try await rootClient.run(BlueprintAccountQuery())
            guard let payload = Self.payload(from: result, handle: businessHandle) else {
                status = .failed(L10n.string("account.signedOut.title"))
                return
            }
            // The next-booking widget follows the account's upcoming places.
            if updatesBookingSurfaces { publishUpcoming(payload) }
            // The same account again leaves the page alone.
            if case .loaded(let current) = status, current == payload { return }
            status = .loaded(payload)
        } catch {
            if refreshing {
                // Leaving the screen mid-refresh is not a failure.
                if !error.isCancellation {
                    notice = .critical(L10n.string("account.refreshFailed"), detail: error.sessionsFriendlyMessage)
                }
                return
            }
            status = error.isCancellation ? .idle : .failed(error.sessionsFriendlyMessage)
        }
    }

    private func publishUpcoming(_ payload: Payload) {
        // The app's name without the `.dev` a development build adds.
        let appName = SessionsAppInfo.current.name
        BookingSurfaces.upcoming(payload.upcoming.compactMap { row in
            guard row.status == "confirmed", let start = row.startAt?.date else { return nil }
            return BookingSurfaces.Upcoming(
                sessionId: row.sessionId,
                title: row.title,
                businessName: appName,
                placeName: row.locationName,
                startAt: start,
                endAt: row.endAt?.date
            )
        })
    }

    private static func payload(from result: BlueprintAccountQuery.Data, handle: String) -> Payload? {
        guard let me = result.me else { return nil }
        return Payload(
            user: User(
                id: me.user.id,
                name: me.user.name.full,
                email: me.user.email,
                photoURL: me.user.avatar?.url.flatMap(URL.init(string:)),
                photoThumbHash: me.user.avatar?.thumbhash
            ),
            upcoming: bookings(me.upcomingBookings.nodes, handle: handle),
            previous: bookings(me.previousBookings.nodes, handle: handle),
            purchases: entitlements(me.entitlements, handle: handle),
            challenges: challenges(me.challengeRegistrations.nodes, handle: handle)
        )
    }

    /// A booking with no session is held at the activity — a league entry —
    /// and has nothing to place on a schedule, so it is skipped.
    private static func bookings(
        _ bookings: [BlueprintAccountQuery.Data.Me.Booking],
        handle: String
    ) -> [BookingRow] {
        bookings.compactMap { booking -> BookingRow? in
            guard let session = booking.session,
                  session.activity?.business?.handle == handle else {
                return nil
            }
            return BookingRow(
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
                matchup: session.match?.matchup,
                // The hub's query selects who runs it for the row's faces,
                // not the About a session page's preview would need.
                instructors: (session.staff ?? []).map {
                    .init(
                        id: $0.staffMember.id,
                        name: $0.staffMember.name.full,
                        photoURL: $0.staffMember.profileImage?.url.flatMap(URL.init(string:)),
                        photoThumbHash: $0.staffMember.profileImage?.thumbhash
                    )
                },
                business: session.activity?.business.flatMap(BookingRow.business(of:))
            )
        }
    }

    private static func entitlements(
        _ entitlements: [BlueprintAccountQuery.Data.Me.Entitlement],
        handle: String
    ) -> [PurchaseRow] {
        entitlements
            .filter { $0.owner.business.handle == handle }
            .map { entitlement in
                PurchaseRow(
                    id: entitlement.id,
                    kind: PurchaseRow.Kind(typename: entitlement.product.__typename),
                    name: entitlement.product.name ?? L10n.string("products.product"),
                    price: entitlement.product.price,
                    status: entitlement.status,
                    sessionsRemaining: entitlement.creditsRemaining,
                    totalSessions: entitlement.product.sessionCount,
                    balanceRemaining: entitlement.balanceRemaining,
                    expiresAt: entitlement.expiresAt,
                    currentPeriodEnd: entitlement.currentPeriodEnd,
                    giftCardCode: entitlement.giftCardCode,
                    cancellationAt: entitlement.subscription?.cancelsAt,
                    billingIssue: entitlement.subscription?.billingIssue,
                    billingInterval: entitlement.product.billingCycle?.interval,
                    card: entitlement.subscription?.card,
                    // The account's own business: a gift card's QR code links to it.
                    businessHandle: handle,
                    purchasedAt: entitlement.createdAt,
                    balanceDue: entitlement.purchaseItem?.purchase?.balanceDue,
                    gift: entitlement.purchaseItem?.gift,
                    hold: entitlement.hold,
                    artURL: entitlement.product.featuredImage?.url.flatMap(URL.init(string:)),
                    isRedeemed: entitlement.redeemedBy != nil
                )
            }
            .sorted {
                ($0.expiresAt?.date ?? .distantFuture) < ($1.expiresAt?.date ?? .distantFuture)
            }
    }

    private static func challenges(
        _ registrations: [BlueprintAccountQuery.Data.Me.ChallengeRegistration],
        handle: String
    ) -> [ChallengesModel.ChallengeItem] {
        registrations
            .filter { $0.challenge.business.handle == handle }
            .map { reg in
                ChallengesModel.ChallengeItem(
                    id: reg.challenge.id,
                    name: reg.challenge.name,
                    description: reg.challenge.description,
                    startAt: reg.challenge.startAt.date,
                    endAt: reg.challenge.endAt.date,
                    goalSessionCount: reg.challenge.sessionCount,
                    active: reg.challenge.active,
                    participantCount: reg.challenge.registrationCount,
                    progress: ChallengesModel.ChallengeItem.Progress(
                        completed: reg.progress.completedSessionCount,
                        remaining: reg.progress.remainingSessionCount,
                        fraction: reg.progress.percentComplete,
                        isComplete: reg.progress.completed
                    )
                )
            }
            .sorted { $0.active && !$1.active }
    }
}
#endif
