#if canImport(UIKit)
import Foundation
import SessionsAccount
import Observation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsHomeBlocks
import SessionsModels
import SessionsVerticals

/// Loads the business-level "chrome" shared across every tab: the brand theme,
/// header identity, the Stripe publishable key used by checkout, and capability
/// flags that drive which tabs are shown. Owned by `MainTabView` and injected
/// into the environment so feature views read one source of truth instead of
/// each re-fetching the business.
@MainActor
@Observable
public final class BusinessChromeModel {
    public struct Chrome: Sendable, Hashable {
        public let id: ID
        public let handle: String
        public let name: String
        public let timezone: String
        public let publicURL: URL?
        public let calendarURL: URL?
        public let googleCalendarURL: URL?
        public let iconURL: URL?
        public let brand: BrandTheme
        /// The platform's publishable key, for the account add-card wallet
        /// only. A purchase confirms with the business-mode key carried on
        /// what is being bought (`ProductRow.stripePublishableKey`, the
        /// session's `CardPaymentOption`), handed to `CheckoutCoordinator`.
        public let platformStripePublishableKey: String?
        public let hasProducts: Bool
        public let hasChallenges: Bool
        /// Whether it sells gift cards, so there is one to redeem.
        public let hasGiftCards: Bool
        /// What the business calls its sessions, staff and people.
        public let vocabulary: BusinessVocabulary
        /// The business's locations, and whether its pages work per location.
        public let locations: PublicLocationPages
        /// The brand it's a franchise of, and the brand's businesses (nil on
        /// its own): the business nav menu's last section.
        public var organization: Organization? = nil
    }

    /// A brand and its businesses, as the business nav menu lists them.
    public struct Organization: Sendable, Hashable {
        public let name: String
        public let handle: String
        public let businesses: [OrganizationPlaceBusiness]
    }

    /// The visitor's rough place (edge geo-IP), asked once the business turns
    /// out to be in a brand: the nav menu lists the brand's businesses in
    /// the visitor's region first and marks them "Near you".
    public private(set) var near: OrganizationPlaceNear?
    @ObservationIgnored private var askedNear = false

    /// The business nav menu's organization section — the brand's
    /// businesses, this one checked, and the brand's page — or nil for a
    /// business on its own (or a brand with no other business).
    /// `openBusiness` gets the page to open it on.
    public func navPlaces(
        openBusiness: @escaping @MainActor (_ handle: String, _ name: String, _ landing: BusinessNavPage) -> Void,
        openOrganization: @escaping @MainActor (_ handle: String, _ name: String) -> Void
    ) -> BusinessNavPlaces? {
        guard let chrome, let organization = chrome.organization else { return nil }
        return .organization(
            name: organization.name,
            handle: organization.handle,
            businesses: organization.businesses,
            currentBusinessId: chrome.id,
            near: near,
            assetBaseURL: client.absoluteLink("/"),
            openBusiness: openBusiness,
            openOrganization: openOrganization
        )
    }

    public private(set) var chrome: Chrome?
    /// The business as this device last saw it (or as a white-label build
    /// baked it): its name, mark and brand, for the first frame when no
    /// response is cached for this viewer — after a sign-in, say.
    public private(set) var identity: BusinessIdentity?
    /// The loaded brand, else the kept one, else `.sessionsChrome`, so the UI
    /// is always themable without optional-chaining at every call site and
    /// never flashes Sessions' own theme before a business it has seen.
    public var brand: BrandTheme { chrome?.brand ?? identity?.brand ?? .sessionsChrome }
    /// `.general` until the business loads.
    public var vocabulary: BusinessVocabulary { chrome?.vocabulary ?? .general }

    /// The locations, `.none` until the business loads.
    public var locations: PublicLocationPages { chrome?.locations ?? .none }
    /// The location Home and Schedule are for on per-location pages
    /// (`channels.public.locationPages`); nil is "All locations". Shared by
    /// both tabs, as the web's `/locations/<slug>` is one page for both.
    public var selectedLocationId: ID?
    /// A `/@handle/locations/<slug>` link that arrived before the locations loaded.
    private var pendingLocationSlug: String?

    /// The header switcher's rows; nil without per-location pages.
    public var placeSwitcher: PublicPlaceSwitcherData? {
        locations.switcher(selected: selectedLocationId)
    }

    /// Opens the page for the location `slug` names (a `/locations/<slug>` link), once
    /// the locations are known. One the business doesn't have is ignored.
    public func selectLocation(slug: String) {
        guard chrome != nil else {
            pendingLocationSlug = slug
            return
        }
        if let location = locations.location(slug: slug) { selectedLocationId = location.id }
    }

    private let client: GraphQLClient
    private let handle: String

    /// Opens on the business as it was last time, if it's kept, so its brand
    /// is there from the first frame instead of flashing in from Sessions'
    /// own after the network answers.
    public init(client: GraphQLClient, handle: String) {
        self.client = client
        self.handle = handle
        identity = BusinessIdentityStore.load(handle: handle)
        if let cached = client.cached(BusinessChromeQuery(variables: .init(handle: handle))) {
            apply(cached)
        }
    }

    /// The business this model is for.
    public var businessHandle: String { handle }

    public func load() async {
        do {
            let result = try await client.run(
                BusinessChromeQuery(variables: .init(handle: handle))
            )
            apply(result)
        } catch {
            // Chrome failures are non-fatal: feature tabs surface their own
            // load errors, and the neutral brand keeps the UI usable.
        }
        await loadNear()
    }

    /// Asks where the visitor roughly is, once, for a business in a brand
    /// (a business on its own has nothing to rank). A failure only loses the
    /// "Near you" marks.
    private func loadNear() async {
        guard !askedNear, chrome?.organization != nil else { return }
        askedNear = true
        if let found = (try? await client.run(ViewerInferredLocationQuery()))?.inferredLocation {
            let next = OrganizationPlaceNear(country: found.country, region: found.region)
            if next != near { near = next }
        }
    }

    private func apply(_ result: BusinessChromeQuery.Data) {
        guard let business = result.business else { return }
        let next = Chrome(
            id: business.id,
            handle: business.handle,
            name: business.name,
            timezone: business.localization.timezone,
            publicURL: business.url.go,
            calendarURL: business.calendar.url,
            googleCalendarURL: business.calendar.googleUrl,
            iconURL: business.brand.icon?.url,
            brand: BrandTheme(
                colorScheme: business.brand.colorScheme,
                tokens: business.brand.theming
            ),
            platformStripePublishableKey: result.services?.stripe.publishableKey,
            hasProducts: (business.products?.nodes.count ?? 0) > 0,
            hasChallenges: (business.challenges?.nodes.count ?? 0) > 0,
            hasGiftCards: business.hasGiftCards ?? false,
            vocabulary: BusinessVocabulary(structures: business.structures, activityTypes: business.activityTypes),
            locations: PublicLocationPages(
                locationPages: business.channels?.public?.locationPages ?? false,
                locations: (business.locations?.nodes ?? []).map(\.publicLocation),
                businessName: business.name
            ),
            organization: business.organization.map { organization in
                Organization(
                    name: organization.name,
                    handle: organization.handle,
                    businesses: organization.businesses.map(\.place)
                )
            }
        )
        // The same answer again leaves every view that reads it alone.
        if next != chrome { chrome = next }
        // Kept for the next open, whoever is signed in by then.
        let kept = BusinessIdentity(handle: handle, name: next.name, iconURL: next.iconURL, brand: next.brand)
        BusinessIdentityStore.save(kept)
        if identity != kept { identity = kept }
        if let slug = pendingLocationSlug {
            pendingLocationSlug = nil
            selectLocation(slug: slug)
        }
        // A location that's gone (or pages turned off) drops back to all.
        if selectedLocationId != nil, next.locations.current(selectedLocationId) == nil {
            selectedLocationId = nil
        }
    }
}
#endif
