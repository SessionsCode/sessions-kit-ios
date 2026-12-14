import Foundation
import SessionsDesignSystem
import SessionsModels

// Per-location public pages (`BusinessPublicChannel.locationPages`): a business
// with several locations lets the viewer pick one, and its page — schedule,
// hero place line, location block, scoped blocks — follows. The native port of
// the web's `publicLocation.ts` and `BusinessPublicFrame`'s `locationPages`,
// `currentLocation` and `featuredLocation`.

/// One of the business's locations, as the switcher and the page read it.
public struct PublicLocation: Sendable, Hashable, Identifiable {
    public let id: ID
    public let name: String
    /// Its URL segment, `/@<handle>/locations/<slug>`.
    public let slug: String
    public let isPrimary: Bool
    /// The switcher row's second line: the city, else the street.
    public let detail: String?
    /// What a following location block draws for it.
    public let block: HomeBlockLocation

    public init(id: ID, name: String, slug: String, isPrimary: Bool, detail: String?, block: HomeBlockLocation) {
        self.id = id
        self.name = name
        self.slug = slug
        self.isPrimary = isPrimary
        self.detail = detail
        self.block = block
    }
}

/// The business's locations and whether its page works per location.
public struct PublicLocationPages: Sendable, Hashable {
    /// `channels.public.locationPages`, as the server sent it.
    public let locationPagesSetting: Bool
    public let locations: [PublicLocation]
    /// The business's name, which the switcher's trigger leaves off the
    /// current location's (``shortLocationName(_:businessName:)``).
    public let businessName: String?

    public init(locationPages: Bool, locations: [PublicLocation], businessName: String? = nil) {
        self.locationPagesSetting = locationPages
        self.locations = locations
        self.businessName = businessName
    }

    public static let none = PublicLocationPages(locationPages: false, locations: [])

    /// Whether the page works per location: the setting is on and there are
    /// two or more locations to choose between.
    public var isEnabled: Bool { locationPagesSetting && locations.count >= 2 }

    /// The chosen location, or nil on "All locations" and whenever
    /// per-location pages are off.
    public func current(_ selectedId: ID?) -> PublicLocation? {
        guard isEnabled, let selectedId else { return nil }
        return locations.first { $0.id == selectedId }
    }

    /// The location the page speaks for when it names one place: the chosen
    /// one, else the primary, else the first.
    public func featured(_ selectedId: ID?) -> PublicLocation? {
        current(selectedId) ?? locations.first(where: \.isPrimary) ?? locations.first
    }

    /// The location a `/locations/<slug>` link names (case-insensitive), when the page
    /// works per location.
    public func location(slug: String) -> PublicLocation? {
        guard isEnabled else { return nil }
        let wanted = slug.lowercased()
        return locations.first { $0.slug.lowercased() == wanted }
    }

    /// The marker colour of the location at `index` in the business's
    /// location list — the web's `locationMarkerColor`.
    public static func markerColor(index: Int) -> PlaceMarker {
        PlaceMarker.location(index: index)
    }

    /// The marker of the location with `id`, by its place in the list.
    public func marker(for id: ID?) -> PlaceMarker? {
        guard let id, let index = locations.firstIndex(where: { $0.id == id }) else { return nil }
        return Self.markerColor(index: index)
    }

    /// The "● Downtown" line a schedule row carries for a business with more
    /// than one location, on a view not scoped to one of them; nil
    /// otherwise, or for a session with no known location. The web's
    /// `scheduleRowPlaces`, so every buyer client names the place alike.
    public func rowPlace(sessionAt locationId: ID?, selected selectedId: ID?) -> (name: String, marker: PlaceMarker)? {
        guard locations.count >= 2, current(selectedId) == nil,
              let locationId, let index = locations.firstIndex(where: { $0.id == locationId })
        else { return nil }
        return (Self.shortLocationName(locations[index].name, businessName: businessName ?? ""), Self.markerColor(index: index))
    }

    /// An address's first line ("100 Harbour St, Unit 105, Miami, FL" →
    /// "100 Harbour St"); nil for an empty one.
    public static func streetLine(_ address: String) -> String? {
        let first = address.split(separator: ",", maxSplits: 1).first.map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        return (first?.isEmpty ?? true) ? nil : first
    }

    /// A location's name without the brand it shares with the business, for
    /// the switcher and the schedule's rows: "Harbour Yoga Downtown" at
    /// "Harbour Yoga Metro" reads "Downtown", "Northwind Eastside" at
    /// "Northwind Central" reads "Eastside". When the name starts with the
    /// business's whole name, its last word stays ("Harbour Yoga Metro East"
    /// reads "Metro East"); a name
    /// that is only the brand stays whole. The web's `shortLocationName`.
    public static func shortLocationName(_ locationName: String, businessName: String) -> String {
        let brand = businessName.split(whereSeparator: \.isWhitespace)
        let words = locationName.split(whereSeparator: \.isWhitespace)
        var shared = 0
        while shared < brand.count, shared < words.count,
              words[shared].compare(brand[shared], options: .caseInsensitive) == .orderedSame {
            shared += 1
        }
        if shared == words.count { return locationName }
        if shared == brand.count, shared > 1 { shared -= 1 }
        return shared > 0 ? words.dropFirst(shared).joined(separator: " ") : locationName
    }

    /// Whether a place or headline line only says what the business's name
    /// already does, so it can be left out under the name: true when every
    /// word of `line` appears in `name` as a run of whole words, ignoring
    /// case and accents. "Ottawa" under "TREMBLE Ottawa" adds nothing;
    /// "Ottawa · 100 Bank St", "Kanata" or "Otta" all do. An empty line adds
    /// nothing either. The web's `repeatsName`, the same on Android.
    public static func repeatsName(_ line: String?, name: String?) -> Bool {
        let words = nameWords(line ?? "")
        if words.isEmpty { return true }
        let named = nameWords(name ?? "")
        guard named.count >= words.count else { return false }
        for start in 0...(named.count - words.count)
        where named[start..<(start + words.count)].elementsEqual(words) {
            return true
        }
        return false
    }

    private static func nameWords(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }

    /// What the home blocks follow for `selectedId`.
    public func scope(_ selectedId: ID?) -> HomeLocationScope {
        HomeLocationScope(
            locationPages: isEnabled,
            current: current(selectedId)?.block,
            featuredName: featured(selectedId)?.name,
            featuredAddress: featured(selectedId)?.block.address
        )
    }

    /// Whether a session held at `locationId` is on the schedule for
    /// `selectedId`: everything on "All locations"; at a location, its own
    /// sessions plus those with no location at all (an online class belongs
    /// to every location's page). The web's `filterEntriesByLocation`.
    public func scheduleShows(sessionAt locationId: ID?, selected selectedId: ID?) -> Bool {
        guard let current = current(selectedId) else { return true }
        return locationId == nil || locationId == current.id
    }

    /// The header switcher's rows, or nil when the page doesn't work per
    /// location (no switcher then).
    public func switcher(selected selectedId: ID?) -> PublicPlaceSwitcherData? {
        guard isEnabled else { return nil }
        let current = current(selectedId)
        let allLabel = L10n.string("locationSwitcher.all")
        let switcherLabel = L10n.string("locationSwitcher.label")
        return PublicPlaceSwitcherData(
            label: switcherLabel,
            // The business's name is already on screen, so the trigger and the
            // rows drop its brand word ("Downtown"); a row's second line is
            // the street — what tells two studios apart and gets someone
            // there — rather than a city that often repeats the name. The
            // web's `buildPlaceSwitcher` does the same.
            // A place whose name is only the business's ("TREMBLE Ottawa"
            // at TREMBLE Ottawa) would just echo the heading: the trigger
            // stays — there are other places to pick — but says what it
            // does, and the street beside it says where this one is.
            currentName: current.map { place in
                let short = Self.shortLocationName(place.name, businessName: businessName ?? "")
                return Self.repeatsName(short, name: businessName) ? switcherLabel : short
            } ?? allLabel,
            currentMarker: marker(for: current?.id),
            all: .init(id: nil, name: allLabel, detail: L10n.locationCount(locations.count), isCurrent: current == nil),
            places: locations.enumerated().map { index, location in
                .init(
                    id: location.id,
                    name: Self.shortLocationName(location.name, businessName: businessName ?? ""),
                    detail: Self.streetLine(location.block.address) ?? location.detail,
                    isCurrent: location.id == current?.id,
                    marker: Self.markerColor(index: index)
                )
            }
        )
    }
}

/// What a business's home blocks follow on a per-location page.
public struct HomeLocationScope: Sendable, Hashable {
    /// Whether block scopes apply at all (per-location pages are on).
    public let locationPages: Bool
    /// The chosen location; nil on "All locations".
    public let current: HomeBlockLocation?
    /// The hero's place line: the chosen location, else the primary.
    public let featuredName: String?
    /// The primary location's address: what the hero's place line shows when
    /// the business has one page for all of it.
    public let featuredAddress: String?

    public init(locationPages: Bool, current: HomeBlockLocation?, featuredName: String? = nil, featuredAddress: String? = nil) {
        self.locationPages = locationPages
        self.current = current
        self.featuredName = featuredName
        self.featuredAddress = featuredAddress
    }

    /// The street after the switcher on the hero's place line (the web's
    /// `Hero` place line). At a chosen location, its street's first part
    /// ("100 Harbour St"): the name beside it already says which part of
    /// town. A business with one page for all of it — a brand's
    /// single-studio franchise, whose switcher lists the brand's other
    /// businesses — keeps its address, as a hero without a switcher does,
    /// unless the operator wrote a subheadline. The all-locations page of a
    /// business with per-location pages shows none.
    public func heroStreet(subheadline: String?) -> String? {
        if let current { return PublicLocationPages.streetLine(current.address) }
        guard !locationPages, subheadline?.isEmpty ?? true else { return nil }
        let address = featuredAddress?.trimmingCharacters(in: .whitespaces) ?? ""
        return address.isEmpty ? nil : address
    }

    /// No per-location pages: every block shows, as before.
    public static let none = HomeLocationScope(locationPages: false, current: nil)

    /// Whether `block` shows on this page (web `blockShowsAtLocation`): a
    /// block with no locations shows everywhere; one scoped to some shows
    /// only on their pages, never on "All locations". Scopes are ignored
    /// while per-location pages are off.
    public func shows(_ block: HomePageBlock) -> Bool {
        guard locationPages else { return true }
        let scope = block.locations ?? []
        if scope.isEmpty { return true }
        guard let current else { return false }
        return scope.contains { $0.id == current.id }
    }

    /// A location block's config on this page: one left on the primary
    /// follows the chosen location.
    func locationConfig(_ config: LocationBlockConfig) -> LocationBlockConfig {
        config.following(locationPages ? current : nil)
    }
}

/// The header place switcher's data, drawn by `PublicPlaceSwitcher`: plain
/// rows, so it can list a business's locations (or, one day, an
/// organization's businesses) the way the web's `PublicPlaceSwitcherData` does.
public struct PublicPlaceSwitcherData: Sendable, Hashable {
    public struct Place: Sendable, Hashable, Identifiable {
        /// Nil for the "All locations" row.
        public let id: ID?
        public let name: String
        public let detail: String?
        public let isCurrent: Bool
        /// The group it's listed under ("Florida", "More from Harbour Yoga");
        /// consecutive places with the same heading share one section.
        public var heading: String? = nil
        /// Its mark at the row's lead: a business's brand icon. Without one
        /// the row leads with a map pin.
        public var imageURL: URL? = nil
        /// A short marker beside the name, e.g. "Near you".
        public var badge: String? = nil
        /// A business's own location's colour dot (`markerColor(index:)`),
        /// drawn at the row's lead instead of a mark.
        public var marker: PlaceMarker? = nil
        /// Another business's page (a brand's other businesses): choosing it
        /// opens that business rather than selecting a location here.
        public var businessHandle: String? = nil
        /// The brand's own page ("All Harbour Yoga locations"): choosing it opens
        /// the organization.
        public var organizationHandle: String? = nil

        public init(
            id: ID?,
            name: String,
            detail: String?,
            isCurrent: Bool,
            heading: String? = nil,
            imageURL: URL? = nil,
            badge: String? = nil,
            marker: PlaceMarker? = nil,
            businessHandle: String? = nil,
            organizationHandle: String? = nil
        ) {
            self.id = id
            self.name = name
            self.detail = detail
            self.isCurrent = isCurrent
            self.heading = heading
            self.imageURL = imageURL
            self.badge = badge
            self.marker = marker
            self.businessHandle = businessHandle
            self.organizationHandle = organizationHandle
        }
    }

    /// The menu's accessibility label, "Choose a location".
    public let label: String
    /// What the pill reads: the current place, or "All locations".
    public let currentName: String
    /// The current location's colour dot; nil on "All locations" and for a
    /// business (the trigger then leads with a map pin).
    public let currentMarker: PlaceMarker?
    /// The leading "All locations" row, above a divider.
    public let all: Place?
    public let places: [Place]

    public init(label: String, currentName: String, currentMarker: PlaceMarker? = nil, all: Place?, places: [Place]) {
        self.label = label
        self.currentName = currentName
        self.currentMarker = currentMarker
        self.all = all
        self.places = places
    }

    /// Whether the rows' marks sit in an image's square: some row carries a
    /// brand icon. A dot is then centred in the square, a business without an
    /// icon gets a pin tile, so every name starts on one edge.
    public var showsMarks: Bool {
        places.contains { $0.imageURL != nil }
    }

    /// Whether some row leads with a colour dot (a business's own location).
    /// Without an image anywhere the dots stay small, and a row with no dot
    /// ("All locations", a brand's other business) keeps the column with a
    /// blank — never a grey dot that reads as a location. The web's
    /// `PublicPlaceSwitcher` `showDots`.
    public var showsDots: Bool {
        places.contains { $0.marker != nil }
    }

    /// The places in their sections: consecutive places sharing a heading.
    public var sections: [(heading: String?, places: [Place])] {
        var result: [(heading: String?, places: [Place])] = []
        for place in places {
            if let last = result.last, last.heading == place.heading {
                result[result.count - 1].places.append(place)
            } else {
                result.append((place.heading, [place]))
            }
        }
        return result
    }
}

/// A business of an organization, as the switcher lists it.
public struct OrganizationPlaceBusiness: Sendable, Hashable {
    public struct Location: Sendable, Hashable {
        public let city: String?
        public let regionCode: String?
        public let regionName: String?
        public let country: String?

        public init(city: String?, regionCode: String?, regionName: String?, country: String?) {
            self.city = city
            self.regionCode = regionCode
            self.regionName = regionName
            self.country = country
        }
    }

    public let id: ID
    public let name: String
    public let handle: String
    public let iconURL: URL?
    /// Its first few locations: enough to place it and mark it near.
    public let locations: [Location]
    /// How many locations it has in all.
    public let locationCount: Int

    public init(id: ID, name: String, handle: String, iconURL: URL?, locations: [Location], locationCount: Int? = nil) {
        self.id = id
        self.name = name
        self.handle = handle
        self.iconURL = iconURL
        self.locations = locations
        self.locationCount = locationCount ?? locations.count
    }
}

/// The visitor's rough place (edge geo-IP), to mark the businesses near them.
public struct OrganizationPlaceNear: Sendable, Hashable {
    public let country: String?
    /// A region code ("ON") or name ("Ontario"); geo-IP gives either.
    public let region: String?

    public init(country: String?, region: String?) {
        self.country = country
        self.region = region
    }
}

public extension PublicPlaceSwitcherData {
    /// An organization's businesses as switcher rows — the web's
    /// `organizationPlaces`. Listed under their region and country
    /// ("Ontario, Canada") when they span more than one region (the
    /// visitor's own first), else with no heading; `heading` replaces the
    /// regions with one group ("More from Harbour Yoga").
    static func organizationPlaces(
        _ businesses: [OrganizationPlaceBusiness],
        currentBusinessId: ID?,
        excluding excluded: ID? = nil,
        heading: String? = nil,
        near: OrganizationPlaceNear? = nil
    ) -> [Place] {
        struct Row {
            let business: OrganizationPlaceBusiness
            /// What it's grouped and sorted by: its region, in its country.
            let region: String?
            /// The group's heading: "Ontario, Canada".
            let regionTitle: String?
            let isNear: Bool
            let detail: String?
        }
        let rows = businesses.filter { $0.id != excluded }.map { business -> Row in
            let first = business.locations.first
            let regionName = first?.regionName ?? first?.regionCode
            let region = regionName.map { name in [name, first?.country?.uppercased()].compactMap { $0 }.joined(separator: "|") }
            let regionTitle = regionName.map { name in
                [name, first?.country.flatMap { Locale.current.localizedString(forRegionCode: $0) }]
                    .compactMap { $0 }
                    .joined(separator: ", ")
            }
            let isNear = near.map { near in
                guard let country = near.country?.uppercased(), let wanted = near.region?.uppercased() else { return false }
                return business.locations.contains { location in
                    location.country?.uppercased() == country
                        && [location.regionCode, location.regionName].contains { $0?.uppercased() == wanted }
                }
            } ?? false
            let detail = business.locationCount > 1
                ? L10n.locationCount(business.locationCount)
                : (first?.city ?? regionName)
            return Row(business: business, region: region, regionTitle: regionTitle, isNear: isNear, detail: detail)
        }
        // A brand's businesses usually wear one mark; on every row it tells
        // nothing apart, so rows only carry marks when those differ.
        let showIcons = Set(rows.map { $0.business.iconURL?.absoluteString ?? "" }).count > 1
        let byRegion = heading == nil && Set(rows.map { $0.region ?? "" }).count > 1
        let nearRegions = Set(rows.filter(\.isNear).map { $0.region ?? "" })
        let sorted = rows.sorted { a, b in
            if byRegion {
                let rankA = nearRegions.contains(a.region ?? "") ? 0 : 1
                let rankB = nearRegions.contains(b.region ?? "") ? 0 : 1
                if rankA != rankB { return rankA < rankB }
                let order = (a.regionTitle ?? "").localizedCaseInsensitiveCompare(b.regionTitle ?? "")
                if order != .orderedSame { return order == .orderedAscending }
            } else if a.isNear != b.isNear {
                return a.isNear
            }
            return a.business.name.localizedCaseInsensitiveCompare(b.business.name) == .orderedAscending
        }
        return sorted.map { row in
            Place(
                id: row.business.id,
                name: row.business.name,
                detail: row.detail,
                isCurrent: row.business.id == currentBusinessId,
                heading: heading ?? (byRegion ? row.regionTitle : nil),
                imageURL: showIcons ? row.business.iconURL : nil,
                badge: row.isNear ? L10n.string("locationSwitcher.nearYou") : nil,
                businessHandle: row.business.handle
            )
        }
    }

    /// The switcher on a brand's own page: a chip counting the brand's
    /// locations ("5 Harbour Yoga locations") that opens every business by
    /// region, with "All Harbour Yoga locations" as the current place — the same
    /// control a franchise's page carries. Nil for a brand with no business.
    public static func organizationPage(
        organizationName: String,
        organizationHandle: String,
        businesses: [OrganizationPlaceBusiness],
        near: OrganizationPlaceNear?
    ) -> PublicPlaceSwitcherData? {
        guard !businesses.isEmpty else { return nil }
        let total = businesses.reduce(0) { $0 + max($1.locationCount, 1) }
        return PublicPlaceSwitcherData(
            label: L10n.string("locationSwitcher.label"),
            currentName: L10n.organizationCount(total, organizationName),
            all: Place(
                id: nil,
                name: L10n.allOrganization(organizationName),
                detail: L10n.locationCount(total),
                isCurrent: true,
                organizationHandle: organizationHandle
            ),
            places: organizationPlaces(businesses, currentBusinessId: nil, near: near)
        )
    }

    /// The switcher for a business in an organization: on per-location pages,
    /// the business's locations then "More from <brand>"; otherwise the
    /// brand's businesses by region, under a trigger reading
    /// "5 Harbour Yoga locations". Nil when there's nowhere else to go.
    static func withOrganization(
        locations: PublicPlaceSwitcherData?,
        organizationName: String,
        organizationHandle: String,
        businesses: [OrganizationPlaceBusiness],
        currentBusinessId: ID,
        near: OrganizationPlaceNear?
    ) -> PublicPlaceSwitcherData? {
        guard businesses.count > 1 else { return locations }
        if let locations {
            let siblings = organizationPlaces(
                businesses,
                currentBusinessId: nil,
                excluding: currentBusinessId,
                heading: L10n.moreFrom(organizationName),
                near: near
            )
            return PublicPlaceSwitcherData(
                label: locations.label,
                currentName: locations.currentName,
                currentMarker: locations.currentMarker,
                all: locations.all,
                places: locations.places + siblings
            )
        }
        let total = businesses.reduce(0) { $0 + max($1.locationCount, 1) }
        return PublicPlaceSwitcherData(
            label: L10n.string("locationSwitcher.label"),
            currentName: L10n.organizationCount(total, organizationName),
            // The brand's page: every location, with its picker.
            all: Place(
                id: nil,
                name: L10n.allOrganization(organizationName),
                detail: L10n.locationCount(total),
                isCurrent: false,
                organizationHandle: organizationHandle
            ),
            places: organizationPlaces(businesses, currentBusinessId: currentBusinessId, near: near)
        )
    }
}
