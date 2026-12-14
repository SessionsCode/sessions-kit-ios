import SwiftUI
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

/// Every booking a pass or membership has paid for, newest first: what the
/// web's purchase page lists under the card, read for one entitlement. The
/// viewer's wallet is a handful of rows, so its own is found in the list, as
/// the web's page does (no root field reads one entitlement by id).
struct EntitlementBookingsQuery: GraphQLOperation {
    static let operationName = "EntitlementBookings"
    static let document = """
    query EntitlementBookings {
      me {
        entitlements(includeInactive: true) {
          id
          bookings {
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
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {}

    struct Data: Decodable, Sendable {
        struct Me: Decodable, Sendable {
            let entitlements: [Entitlement]
        }
        struct Entitlement: Decodable, Sendable {
            let id: ID
            let bookings: [Booking]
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

    let variables = Variables()
}

/// The bookings a pass or membership paid for, on its purchase page: each
/// session's name and when, tagged when it was a guest's or didn't go ahead,
/// and opening that session. Hidden until there is one to list. The page
/// loads them (``load(_:host:)``): a `.task` here would sit on an empty view
/// until they arrive, and never run.
struct PurchaseBookingsSection: View {
    let bookings: [EntitlementBookingsQuery.Data.Booking]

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

    /// Every booking entitlement `id` paid for, newest first, as the web's
    /// purchase page lists them; none when the read fails.
    static func load(_ id: ID, host: VerticalsHost) async -> [EntitlementBookingsQuery.Data.Booking] {
        guard let result = try? await host.client.run(EntitlementBookingsQuery()) else { return [] }
        let own = result.me?.entitlements.first { $0.id == id }?.bookings ?? []
        return own.sorted {
            ($0.session?.startAt?.date ?? .distantPast) > ($1.session?.startAt?.date ?? .distantPast)
        }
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
