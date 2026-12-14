import SwiftUI
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

/// The bookings one pass or membership has paid for, newest first, a page
/// at a time: what the web's purchase page lists under the card. Read for
/// this entitlement alone on the server, so a years-long membership's page
/// reads one page rather than every booking of every pass in the wallet.
struct EntitlementBookingsQuery: GraphQLOperation {
    static let operationName = "EntitlementBookings"
    static let document = """
    query EntitlementBookings($entitlements: [EntityRef!], $after: String) {
      me {
        bookings(entitlements: $entitlements, first: 25, after: $after, sort: startDesc) {
          nodes {
            id
            status
            isGuestBooking
            participant { id name }
            session {
              id
              name
              startAt
              activity { id name business { id localization { timezone } } }
            }
          }
          pageInfo { hasNextPage endCursor }
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let entitlements: [EntityRef]
        let after: String?
    }

    struct Data: Decodable, Sendable {
        struct Me: Decodable, Sendable {
            let bookings: Connection
        }
        struct Connection: Decodable, Sendable {
            struct PageInfo: Decodable, Sendable {
                let hasNextPage: Bool
                let endCursor: String?
            }
            let nodes: [Booking]
            let pageInfo: PageInfo
        }
        struct Booking: Decodable, Sendable, Identifiable {
            struct Participant: Decodable, Sendable { let name: String? }
            struct Session: Decodable, Sendable {
                struct Activity: Decodable, Sendable {
                    struct Business: Decodable, Sendable {
                        struct Localization: Decodable, Sendable { let timezone: String? }
                        let localization: Localization?
                    }
                    let name: String?
                    let business: Business?
                }
                let id: ID
                let name: String?
                let startAt: DateTime?
                let activity: Activity?
            }
            let id: ID
            let status: String
            let isGuestBooking: Bool?
            let participant: Participant?
            let session: Session?

            /// What the row is called: the session's own name, else its activity's.
            var title: String {
                session?.name?.nilIfBlank ?? session?.activity?.name?.nilIfBlank ?? ""
            }
        }
        let me: Me?
    }

    let variables: Variables

    init(entitlement: ID, after: String? = nil) {
        variables = Variables(entitlements: [EntityRef(id: entitlement)], after: after)
    }
}

/// The pages of an entitlement's bookings read so far, and where the next
/// one starts.
struct PurchaseBookingsPage: Sendable {
    var bookings: [EntitlementBookingsQuery.Data.Booking] = []
    /// The cursor after the last row, while there is a next page.
    var nextCursor: String?

    var hasMore: Bool { nextCursor != nil }
}

/// The bookings a pass or membership paid for, on its purchase page: each
/// session's name and when, tagged when it was a guest's or didn't go ahead,
/// and opening that session. Hidden until there is one to list. The page
/// loads them (``load(_:host:)``): a `.task` here would sit on an empty view
/// until they arrive, and never run.
struct PurchaseBookingsSection: View {
    let page: PurchaseBookingsPage
    /// Reads the next page; the button waits on it.
    var onShowMore: () async -> Void = {}

    @State private var loadingMore = false
    private var bookings: [EntitlementBookingsQuery.Data.Booking] { page.bookings }

    @Environment(\.brandTheme) private var brand

    var body: some View {
        Group {
            if !bookings.isEmpty {
                VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                    Text(L10n.string("purchases.bookings.heading"))
                        .font(SessionsTypography.sectionTitle)
                        .accessibilityAddTraits(.isHeader)
                    VStack(spacing: 0) {
                        ForEach(Array(bookings.enumerated()), id: \.element.id) { index, booking in
                            row(booking)
                            if index < bookings.count - 1 {
                                Divider().padding(.leading, SessionsSpacing.md)
                            }
                        }
                    }
                    .sessionsCardSurface(padding: 0)
                    if page.hasMore {
                        Button {
                            guard !loadingMore else { return }
                            loadingMore = true
                            Task {
                                await onShowMore()
                                loadingMore = false
                            }
                        } label: {
                            HStack(spacing: SessionsSpacing.xs) {
                                Text(L10n.string("purchases.bookings.showMore"))
                                if loadingMore { ProgressView().controlSize(.small) }
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .disabled(loadingMore)
                    }
                }
            }
        }
    }

    @ViewBuilder private func row(_ booking: EntitlementBookingsQuery.Data.Booking) -> some View {
        let content = HStack(alignment: .center, spacing: SessionsSpacing.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(booking.title)
                    .font(SessionsTypography.rowTitleStrong)
                    .foregroundStyle(brand.surfacePrimaryText)
                    .lineLimit(2)
                if let line = subtitle(booking) {
                    Text(line)
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(Color.sessionsSubduedText)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let tag = statusTag(booking.status) {
                StatusBadge(tag, tone: .neutral)
            }
            if booking.session != nil {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.sessionsSubduedText)
                    .accessibilityHidden(true)
            }
        }
        .padding(SessionsSpacing.md)
        .contentShape(Rectangle())
        if let session = booking.session {
            VerticalsLink(.session(id: session.id, title: booking.title)) { content }
                .buttonStyle(.plain)
        } else {
            content
        }
    }

    /// "Tue, Dec 16, 6:00 PM · Guest: Sam".
    private func subtitle(_ booking: EntitlementBookingsQuery.Data.Booking) -> String? {
        var parts: [String] = []
        if let start = booking.session?.startAt?.date {
            // On the business's clock, as its schedule says it.
            var style = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute()
            if let zone = booking.session?.activity?.business?.localization?.timezone.flatMap(TimeZone.init(identifier:)) {
                style.timeZone = zone
            }
            parts.append(start.formatted(style))
        }
        if booking.isGuestBooking == true {
            if let name = booking.participant?.name?.nilIfBlank {
                parts.append(String(format: L10n.string("purchases.bookings.guest %@"), name))
            } else {
                parts.append(L10n.string("purchases.bookings.guest"))
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Only what didn't go ahead is tagged; a confirmed booking carries none.
    private func statusTag(_ status: String) -> String? {
        switch status {
        case "cancelled": L10n.string("bookingCard.status.cancelled")
        case "waitlisted": L10n.string("bookingCard.status.waitlisted")
        default: nil
        }
    }

    /// The first page of what entitlement `id` paid for, newest first, as
    /// the web's purchase page lists them; none when the read fails.
    static func load(_ id: ID, host: VerticalsHost) async -> PurchaseBookingsPage {
        await loadPage(id, after: nil, host: host) ?? PurchaseBookingsPage()
    }

    /// `page` with the next page of entitlement `id`'s bookings after it;
    /// unchanged when the read fails, so the button stays to try again.
    static func loadMore(_ id: ID, after page: PurchaseBookingsPage, host: VerticalsHost) async -> PurchaseBookingsPage {
        guard let cursor = page.nextCursor,
              let next = await loadPage(id, after: cursor, host: host) else { return page }
        let seen = Set(page.bookings.map(\.id))
        return PurchaseBookingsPage(
            bookings: page.bookings + next.bookings.filter { !seen.contains($0.id) },
            nextCursor: next.nextCursor
        )
    }

    private static func loadPage(_ id: ID, after: String?, host: VerticalsHost) async -> PurchaseBookingsPage? {
        guard let connection = try? await host.client.run(EntitlementBookingsQuery(entitlement: id, after: after)).me?.bookings
        else { return nil }
        return PurchaseBookingsPage(
            bookings: connection.nodes,
            nextCursor: connection.pageInfo.hasNextPage ? connection.pageInfo.endCursor : nil
        )
    }
}

/// A pass's or membership's purchase page opened by its id — from the booked
/// page's payment card — found among the viewer's purchases, then drawn as
/// the account's Purchases draws it (``PurchaseDetailView``).
struct PurchaseDetailLoader: View {
    let id: ID
    let name: String

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @State private var purchase: OwnedProduct?
    @State private var missing = false

    var body: some View {
        Group {
            if let purchase {
                PurchaseDetailView(purchase: purchase, showsBusiness: false)
            } else if missing {
                Text(L10n.string("purchases.empty.description"))
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(Color.sessionsSubduedText)
                    .multilineTextAlignment(.center)
                    .padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(brand.surfaceSecondaryBackground)
                    .navigationTitle(name)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(brand.surfaceSecondaryBackground)
                    .navigationTitle(name)
            }
        }
        .task(id: id) {
            // The purchases as they were last read open it at once; the
            // fresh read follows.
            if purchase == nil, let cached = host.client.cached(MyEntitlementsQuery()) {
                purchase = cached.me?.entitlements.first { $0.id == id }?.owned(origin: host.webOrigin)
            }
            if let fresh = try? await OwnedProduct.reload(id, host: host) {
                purchase = fresh
            } else if purchase == nil {
                missing = true
            }
        }
    }
}
