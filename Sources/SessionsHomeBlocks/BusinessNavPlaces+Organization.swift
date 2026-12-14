import Foundation
import SessionsDesignSystem
import SessionsModels

public extension BusinessNavPlaces {
    /// The business nav menu's organization section for a business of
    /// `organizationName`: "All <brand> locations" (the brand's page), and
    /// the brand's businesses by region ("Ontario, Canada"),
    /// `currentBusinessId` checked. Nil when the brand has no other business
    /// to switch to.
    ///
    /// `openBusiness` gets another business's handle and name, and the page
    /// to open it on (the one the menu was opened from, as it has it);
    /// `openOrganization` the brand's.
    static func organization(
        name organizationName: String,
        handle organizationHandle: String,
        businesses: [OrganizationPlaceBusiness],
        currentBusinessId: ID,
        near: OrganizationPlaceNear?,
        assetBaseURL: URL? = nil,
        openBusiness: @escaping @MainActor (_ handle: String, _ name: String, _ landing: BusinessNavPage) -> Void,
        openOrganization: @escaping @MainActor (_ handle: String, _ name: String) -> Void
    ) -> BusinessNavPlaces? {
        guard let switcher = PublicPlaceSwitcherData.withOrganization(
            locations: nil,
            organizationName: organizationName,
            organizationHandle: organizationHandle,
            businesses: businesses,
            currentBusinessId: currentBusinessId,
            near: near
        ) else { return nil }
        let places = switcher.places.compactMap { place -> Place? in
            guard let handle = place.businessHandle else { return nil }
            return Place(
                id: handle,
                name: place.name,
                detail: place.detail,
                badge: place.badge,
                // Every business's own avatar, even where the brand's
                // businesses share one: the nested menu always shows it.
                // (read against the asset origin: the server hands out
                // `/assets/…` paths, and a native menu can't load those).
                iconURL: businesses.first { $0.handle == handle }?.iconURL.flatMap { url in
                    guard url.scheme == nil, let base = assetBaseURL else { return url }
                    return HomeAssetURL.resolve(url.relativeString, base: base)
                },
                isCurrent: place.isCurrent,
                group: place.heading
            )
        }
        let all = switcher.all.map {
            Place(id: Self.organizationID(organizationHandle), name: $0.name, detail: $0.detail, isCurrent: false)
        }
        return BusinessNavPlaces(all: all, places: places, organizationName: organizationName) { place, landing in
            if place.id == Self.organizationID(organizationHandle) {
                openOrganization(organizationHandle, organizationName)
            } else {
                openBusiness(place.id, place.name, landing)
            }
        }
    }

    private static func organizationID(_ handle: String) -> String { "organization:\(handle)" }
}
