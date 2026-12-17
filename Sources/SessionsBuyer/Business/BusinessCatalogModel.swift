#if canImport(UIKit)
import Foundation
import Observation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels
import SessionsVerticals

@MainActor
@Observable
final class BusinessCatalogModel {
    var status: LoadStatus<Payload> = .idle

    struct Payload: Sendable, Hashable {
        let header: Header
        let products: [ProductRow]
        let locations: [LocationRow]
        /// The photos the price list's section headings sit on (root-relative
        /// or absolute), in section order (`Business.shopSectionImages`).
        var sectionImages: [SectionImage] = []
        /// The home products block's heading style (`Business.shopHeadingStyle`).
        var headingStyle: PriceBoard.HeadingStyle = .standard
    }

    struct SectionImage: Sendable, Hashable {
        let url: String
        let thumbHash: String?
    }

    struct Header: Sendable, Hashable {
        let id: ID
        let handle: String
        let name: String
        let timezone: String
        /// The ISO currency the business charges in.
        var currency: String = "CAD"
        let publicURL: URL?
        let calendarURL: URL?
        let googleCalendarURL: URL?
        let iconURL: URL?
        let brand: BrandTheme
        /// Whether a signed-out buyer can buy a gift card or product as a guest.
        var guestCheckout: GuestCheckoutPolicy = .disabled
        /// Whether checkout adds sales tax on top of its prices.
        var taxAddedAtCheckout = false
        /// Whether checkout offers a discount pill and a gift card pill.
        var hasDiscounts = true
        var hasGiftCards = true
    }

    struct Instructor: Identifiable, Sendable, Hashable {
        let id: ID
        let name: String
        let avatarURL: URL?
        let thumbHash: String?
        var pronouns: String? = nil
        var bio: String? = nil
        var upcomingSessions: [StaffUpcomingSession] = []
        /// The assignment's role on the session it came from ("instructor", "host"…).
        var role: String? = nil
    }

    struct StaffUpcomingSession: Identifiable, Sendable, Hashable {
        let id: ID
        let title: String
        let startAt: Date
        let endAt: Date?
    }

    /// A storefront product, shared with Sessions Go.
    typealias ProductRow = ProductOffer

    struct LocationRow: Identifiable, Sendable, Hashable {
        let id: ID
        let name: String
        let address: String?
        let cityLine: String?
    }

    private let client: GraphQLClient
    private let handle: String

    init(client: GraphQLClient, handle: String) {
        self.client = client
        self.handle = handle
        // Opens on the business as it was last time; `load` refreshes it in place.
        if let cached = client.cached(BlueprintBusinessQuery(variables: .init(handle: handle))),
           let business = cached.business {
            apply(business, services: cached.services)
        }
    }

    func load() async {
        // The skeleton only when nothing is on screen; a refresh swaps in place.
        let refreshing: Bool
        if case .loaded = status { refreshing = true } else { refreshing = false }
        if !refreshing { status = .loading }
        do {
            let result = try await client.run(
                BlueprintBusinessQuery(variables: .init(handle: handle))
            )
            guard let business = result.business else {
                status = .failed(L10n.string("business.notFound"))
                return
            }
            apply(business, services: result.services)
        } catch {
            // A failed refresh leaves what is on screen.
            if refreshing { return }
            status = error.isCancellation ? .idle : .failed(error.sessionsFriendlyMessage)
        }
    }

    /// Draws `business`, skipping an assignment that changes nothing, so a
    /// refresh that confirms the kept answer redraws nothing.
    private func apply(
        _ business: BlueprintBusinessQuery.Data.Business,
        services: BotChallengeServices?
    ) {
        let payload = Payload(
            header: Header(
                id: business.id,
                handle: business.handle,
                name: business.name,
                timezone: business.localization.timezone,
                currency: business.localization.currency,
                publicURL: business.url.go,
                calendarURL: business.calendar.url,
                googleCalendarURL: business.calendar.googleUrl,
                iconURL: business.brand.icon?.url,
                brand: BrandTheme(
                    colorScheme: business.brand.colorScheme,
                    tokens: business.brand.theming
                ),
                guestCheckout: GuestCheckoutPolicy(
                    enabled: business.guestCheckoutEnabled,
                    siteKey: services?.botChallenge.siteKey
                ),
                taxAddedAtCheckout: business.taxAddedAtCheckout ?? false,
                hasDiscounts: business.hasDiscounts ?? true,
                hasGiftCards: business.hasGiftCards ?? true
            ),
            products: Self.products(
                from: business.products.nodes,
                introOfferEligible: business.viewerEligibleForIntroOffers ?? true
            ),
            locations: Self.locations(from: business.locations.nodes),
            sectionImages: (business.shopSectionImages ?? []).map { SectionImage(url: $0.url, thumbHash: $0.thumbhash) },
            headingStyle: business.shopHeadingStyle == "display" ? .display : .standard
        )
        if case .loaded(let current) = status, current == payload { return }
        status = .loaded(payload)
    }

    private static func products(
        from products: [BlueprintBusinessQuery.Data.Business.Product],
        introOfferEligible: Bool
    ) -> [ProductRow] {
        // The business's own order, intro offers first, as the web lists them.
        ProductOffer.storefrontOrder(products.compactMap { $0.offer(introOfferEligible: introOfferEligible) })
    }

    private static func locations(
        from locations: [BlueprintBusinessQuery.Data.Business.Location]
    ) -> [LocationRow] {
        locations.map { location in
            LocationRow(
                id: location.id,
                name: location.name,
                address: location.address,
                cityLine: [
                    location.addressCity,
                    location.addressRegion,
                    location.addressPostalCode,
                ]
                .compactMap { part in
                    guard let part, !part.isEmpty else { return nil }
                    return part
                }
                .joined(separator: ", ")
            )
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
extension BusinessCatalogModel {
    /// The business a product sheet sells for: its name, time zone and guest
    /// policy, or — until the catalog loads — the chrome's name and mark.
    static func seller(_ status: LoadStatus<Payload>?, chrome: BusinessChromeModel.Chrome?) -> ProductSeller {
        guard case .loaded(let payload) = status else {
            return ProductSeller(name: chrome?.name ?? "", iconURL: chrome?.iconURL)
        }
        return ProductSeller(
            name: payload.header.name,
            timeZone: TimeZone(identifier: payload.header.timezone) ?? .current,
            guestCheckout: payload.header.guestCheckout,
            currencyCode: payload.header.currency,
            taxAddedAtCheckout: payload.header.taxAddedAtCheckout,
            iconURL: payload.header.iconURL,
            businessId: payload.header.id,
            hasDiscounts: payload.header.hasDiscounts,
            hasGiftCards: payload.header.hasGiftCards
        )
    }
}
#endif
