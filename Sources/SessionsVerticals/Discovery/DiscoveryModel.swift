import Foundation
import Observation
import SessionsGraphQL
import SessionsModels

/// Sessions Go's Discover: the native port of the web discovery page's model.
/// It loads the viewer's
/// location, the nearby feed, their favorites and search results, and derives
/// every list and label the screen draws, with the web's rules.
@MainActor
@Observable
final class DiscoveryModel {
    enum Lens: String, Hashable, CaseIterable {
        case businesses, activities
    }

    /// One business and the feed activities that put it on the page.
    struct BusinessSummary: Identifiable, Hashable {
        let business: DiscoveryBusiness
        var activities: [DiscoveryActivityNode]
        var id: ID { business.id }
    }

    /// An active filter, as a removable chip.
    struct FilterChip: Identifiable, Hashable {
        enum Kind: Hashable { case sport, highlight }
        let kind: Kind
        let value: String
        let label: String
        let emoji: String
        var id: String { "\(kind):\(value)" }
    }

    /// A favorite's card, ready to draw.
    struct FavoriteCard: Identifiable, Hashable {
        struct Row: Identifiable, Hashable {
            let id: ID
            let title: String
            /// When it starts; the card draws it on the viewer's clock.
            let start: Date
            /// Who leads it, shown beside the time when it isn't booked.
            let instructorName: String?
            let registered: Bool
        }
        let business: DiscoveryBusiness
        let hint: String
        let rows: [Row]
        let emptyLabel: String?
        let footer: String?
        var id: ID { business.id }
    }

    static let searchMinLength = 2
    static let activityInlineLimit = 8
    static let activityChipLimit = 4
    static let fallbackActivities = ["yoga", "basketball", "soccer", "tennis", "pilates.mat", "hiit", "swimming", "running"]
    static let fallbackHeroActivities = ["yoga", "strength_training", "swimming", "soccer", "dance"]

    let origin: URL
    /// Captured once, like the web's `today`: a date before this year shows
    /// its year.
    let today = Date()

    private let client: GraphQLClient
    private let defaults: UserDefaults

    // MARK: Location

    private(set) var inferredLocation: DiscoveryLocation?
    private(set) var chosenLocation: DiscoveryLocation?
    /// The page query (signed-in state, geo-IP) has answered or failed: the
    /// feed may now run, with whatever location there is.
    private(set) var pageSettled = false

    // MARK: Nearby

    /// Nil until the first feed answers.
    private(set) var nearbyActivities: [DiscoveryActivityNode]?
    private(set) var nearbyFailed = false
    private(set) var nearbyInFlight = false
    private var nearbyLoadedKey: String?
    /// The place the feed on screen is for (kept from last time, until the
    /// first answer), and the one a request in flight is for: refreshing the
    /// same place again is quiet, only a new place says "Updating".
    private var nearbyShownKey: String?
    private var nearbyInFlightKey: String?
    private var nearbyRequest = 0

    // MARK: Search

    var searchText = ""
    private(set) var searchActivities: [DiscoveryActivityNode] = []
    private(set) var searchBusy = false
    private(set) var searchFailed = false
    private var searchRequest = 0

    // MARK: Favorites

    private(set) var isSignedIn = false
    private(set) var favoritesMe: GoDiscoveryFavoritesQuery.Data.Me?
    private(set) var favoritesLoaded = false
    private(set) var favoritesFailed = false
    /// Businesses taken off the rail here, hidden before the refetch lands.
    private var hiddenFavorites: Set<ID> = []
    /// How many favorite cards the last visit drew (0–6): that many
    /// skeletons stand in while favorites load, and none means the section
    /// waits to appear until it has cards. The web keeps it in a cookie.
    private(set) var favoritesHint: Int
    private static let favoritesHintKey = "discover.favoritesCount"
    private var favoritesRequest = 0

    // MARK: Filters

    var sports: [String] = []
    var highlights: [String] = []
    var lens: Lens = .businesses

    init(client: GraphQLClient, origin: URL, defaults: UserDefaults = .standard) {
        self.client = client
        self.origin = origin
        self.defaults = defaults
        self.chosenLocation = DiscoveryLocationStore.load(defaults)
        self.favoritesHint = min(max(defaults.integer(forKey: Self.favoritesHintKey), 0), 6)
        // Open on the page as it was last time — the place, and the feed
        // around it — and refresh both in place, with no skeleton between.
        if let page = client.cached(GoDiscoveryPageQuery()) { applyPage(page) }
        if let feed = client.cached(GoDiscoveryNearbyQuery(variables: .init(near: nearVariable))) {
            nearbyActivities = feed.activities
            nearbyShownKey = activeLocation?.key ?? "fallback"
        }
    }

    private var nearVariable: GoDiscoveryNearbyQuery.Variables.Near? {
        activeLocation.map {
            GoDiscoveryNearbyQuery.Variables.Near(latitude: $0.latitude, longitude: $0.longitude, country: $0.country)
        }
    }

    private func applyPage(_ data: GoDiscoveryPageQuery.Data) {
        guard let inferred = data.inferredLocation,
              DiscoveryLocation.isValid(latitude: inferred.latitude, longitude: inferred.longitude),
              let latitude = inferred.latitude, let longitude = inferred.longitude else { return }
        inferredLocation = DiscoveryLocation(
            latitude: latitude,
            longitude: longitude,
            country: DiscoveryFormat.countryCode(inferred.country),
            label: inferred.city ?? inferred.region ?? "",
            source: .inferred
        )
    }

    // MARK: - Loading

    /// Reads the edge's location once. A failure leaves the feed to rank by
    /// the server's own fallback.
    func loadPage() async {
        guard !pageSettled else { return }
        do {
            let data = try await client.runAllowingPartialData(GoDiscoveryPageQuery())
            // The same place again leaves the feed's key, and the feed, alone.
            if data.inferredLocation != nil { applyPage(data) }
        } catch {
            if error.isCancellation { return }
        }
        pageSettled = true
    }

    /// What the feed is asked around: "fallback" with no location, nil while
    /// the edge's location may still arrive.
    var nearbyKey: String? {
        guard pageSettled || chosenLocation != nil else { return nil }
        return activeLocation?.key ?? "fallback"
    }

    /// Runs the feed for the current location, unless it already has. A
    /// failed load always reruns: returning to the last good place after
    /// another one failed must clear the error, as Android does.
    func loadNearby(force: Bool = false) async {
        guard let key = nearbyKey, force || nearbyFailed || key != nearbyLoadedKey else { return }
        nearbyRequest += 1
        let request = nearbyRequest
        nearbyInFlight = true
        nearbyInFlightKey = key
        do {
            let data = try await client.runAllowingPartialData(GoDiscoveryNearbyQuery(variables: .init(near: nearVariable)))
            guard request == nearbyRequest else { return }
            nearbyActivities = data.activities
            nearbyLoadedKey = key
            nearbyShownKey = key
            nearbyFailed = false
        } catch {
            guard request == nearbyRequest else { return }
            if !error.isCancellation { nearbyFailed = true }
        }
        nearbyInFlight = false
    }

    /// Searches for `text` after a 250 ms pause; run from a task keyed on the
    /// text, so each keystroke cancels the last.
    func search(_ text: String) async {
        searchRequest += 1
        let request = searchRequest
        let term = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard term.count >= Self.searchMinLength else {
            searchBusy = false
            searchFailed = false
            return
        }
        searchBusy = true
        do {
            try await Task.sleep(for: .milliseconds(250))
            let data = try await client.runAllowingPartialData(GoDiscoverySearchQuery(variables: .init(query: term)))
            guard request == searchRequest else { return }
            searchActivities = data.search.businesses.flatMap { business in
                let owner = business.withoutActivities
                return (business.activities?.nodes ?? []).map { activity in
                    var activity = activity
                    activity.business = owner
                    return activity
                }
            }
            searchFailed = false
        } catch {
            guard request == searchRequest else { return }
            if error.isCancellation { return }
            searchFailed = true
        }
        searchBusy = false
    }

    /// Follows the app's signed-in state: favorites load on sign-in and go on
    /// sign-out.
    func setSignedIn(_ signedIn: Bool) async {
        guard signedIn != isSignedIn || (signedIn && !favoritesLoaded && !favoritesFailed) else { return }
        isSignedIn = signedIn
        guard signedIn else {
            favoritesRequest += 1
            favoritesMe = nil
            favoritesLoaded = false
            favoritesFailed = false
            return
        }
        // Their favorites as they were last time, refreshed below.
        if favoritesMe == nil, let cached = client.cached(GoDiscoveryFavoritesQuery()) {
            favoritesMe = cached.me
            favoritesLoaded = true
        }
        await loadFavorites()
    }

    func loadFavorites() async {
        guard isSignedIn else { return }
        favoritesRequest += 1
        let request = favoritesRequest
        do {
            let data = try await client.runAllowingPartialData(GoDiscoveryFavoritesQuery())
            guard request == favoritesRequest else { return }
            favoritesMe = data.me
            favoritesLoaded = true
            favoritesFailed = false
            hiddenFavorites = []
            favoritesHint = min(data.me?.user?.favoriteBusinesses.count ?? 0, 6)
            defaults.set(favoritesHint, forKey: Self.favoritesHintKey)
        } catch {
            guard request == favoritesRequest, !error.isCancellation else { return }
            favoritesFailed = true
        }
    }

    /// Pull to refresh: everything again.
    func refresh() async {
        async let nearby: Void = loadNearby(force: true)
        async let favorites: Void = loadFavorites()
        if searchActive { await search(searchText) }
        _ = await (nearby, favorites)
    }

    /// Takes a business off the rail at once; the favorites refetch confirms.
    func hideFavorite(_ id: ID) {
        hiddenFavorites.insert(id)
    }

    // MARK: - Location

    var activeLocation: DiscoveryLocation? { chosenLocation ?? inferredLocation }

    var hasLocation: Bool { activeLocation != nil }

    /// "Ottawa", "Current location", "Estimated location", or "".
    var locationLabel: String {
        guard let location = activeLocation else { return "" }
        if !location.label.isEmpty { return location.label }
        return location.source == .detected
            ? L10n.string("discover.locationCurrent", table: .discovery)
            : L10n.string("discover.locationEstimated", table: .discovery)
    }

    func setLocation(_ location: DiscoveryLocation) {
        chosenLocation = location
        DiscoveryLocationStore.save(location, defaults)
    }

    func clearChosenLocation() {
        chosenLocation = nil
        DiscoveryLocationStore.save(nil, defaults)
    }

    /// Places matching `query` in the location sheet.
    func geocode(_ query: String) async throws -> [DiscoveryGeocodeSuggestion] {
        try await client.run(GoDiscoveryGeocodeQuery(variables: .init(query: query))).geocode
    }

    /// Adopts a picked place: "K1P 1J1 · Ottawa" for a postal code, else its
    /// city, region or address.
    func select(_ suggestion: DiscoveryGeocodeSuggestion) {
        guard DiscoveryLocation.isValid(latitude: suggestion.latitude, longitude: suggestion.longitude) else { return }
        let label: String = if suggestion.kind == "postcode", let postal = suggestion.addressPostalCode {
            suggestion.addressCity.map { "\(postal) · \($0)" } ?? postal
        } else {
            suggestion.addressCity ?? suggestion.addressRegion ?? suggestion.address ?? ""
        }
        setLocation(DiscoveryLocation(
            latitude: suggestion.latitude,
            longitude: suggestion.longitude,
            country: DiscoveryFormat.countryCode(suggestion.addressCountry),
            label: label,
            source: .chosen
        ))
    }

    /// Adopts a device fix once, already labelled by the place it falls in.
    func adoptDetected(latitude: Double, longitude: Double) async {
        let place = try? await client.run(
            GoDiscoveryReverseGeocodeQuery(variables: .init(latitude: latitude, longitude: longitude))
        ).reverseGeocode
        setLocation(DiscoveryLocation(
            latitude: latitude,
            longitude: longitude,
            country: DiscoveryFormat.countryCode(place?.addressCountry),
            label: place?.addressCity ?? place?.addressRegion ?? place?.address
                ?? L10n.string("discover.locationCurrent", table: .discovery),
            source: .detected
        ))
    }

    /// The location sheet's placeholder: a ZIP code in the US, a postal code
    /// elsewhere.
    var locationSearchPlaceholder: String {
        let country = (activeLocation?.country ?? Locale.current.region?.identifier ?? "").uppercased()
        return country == "US"
            ? L10n.string("discover.locationSearchPlaceholderZip", table: .discovery)
            : L10n.string("discover.locationSearchPlaceholderPostal", table: .discovery)
    }

    // MARK: - Filters

    var activeFilterCount: Int { sports.count + highlights.count }

    /// Anything Reset would undo, a picked location included.
    var filtersActive: Bool {
        activeFilterCount > 0 || (activeLocation.map { $0.source != .inferred } ?? false)
    }

    func toggleSport(_ type: String) {
        if let index = sports.firstIndex(of: type) { sports.remove(at: index) } else { sports.append(type) }
    }

    func toggleHighlight(_ value: String) {
        if let index = highlights.firstIndex(of: value) { highlights.remove(at: index) } else { highlights.append(value) }
    }

    func remove(_ chip: FilterChip) {
        switch chip.kind {
        case .sport: sports.removeAll { $0 == chip.value }
        case .highlight: highlights.removeAll { $0 == chip.value }
        }
    }

    /// The filter sheet's Reset and the chips row's Clear filters: every
    /// filter, and the picked location.
    func resetFilters() {
        sports = []
        highlights = []
        clearChosenLocation()
    }

    /// The empty state's Clear filters: the filters, the location and the
    /// search.
    func clearFilters() {
        resetFilters()
        searchText = ""
    }

    var filterChips: [FilterChip] {
        sports.map {
            FilterChip(kind: .sport, value: $0, label: DiscoveryFormat.activityLabel($0), emoji: DiscoveryFormat.activityEmoji($0))
        } + highlights.map {
            FilterChip(kind: .highlight, value: $0, label: DiscoveryFormat.highlightLabel($0), emoji: DiscoveryFormat.highlightEmoji($0))
        }
    }

    /// Activity types by how many nearby businesses offer them, then A–Z.
    var promotedActivities: [String] {
        var businesses: [String: Set<ID>] = [:]
        for activity in allActivities {
            guard let type = activity.type, let business = activity.business else { continue }
            businesses[type, default: []].insert(business.id)
        }
        let labels = Dictionary(uniqueKeysWithValues: businesses.keys.map { ($0, DiscoveryFormat.activityLabel($0)) })
        return businesses.keys.sorted { lhs, rhs in
            let left = businesses[lhs]?.count ?? 0
            let right = businesses[rhs]?.count ?? 0
            if left != right { return left > right }
            return (labels[lhs] ?? lhs).localizedCompare(labels[rhs] ?? rhs) == .orderedAscending
        }
    }

    /// The filter sheet's eight activity chips: the selection, then what's
    /// popular nearby, then the defaults.
    var inlineActivities: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for type in sports + promotedActivities + Self.fallbackActivities where !seen.contains(type) {
            seen.insert(type)
            result.append(type)
            if result.count == Self.activityInlineLimit { break }
        }
        return result
    }

    /// The hero's five emoji: what's popular nearby, or the defaults.
    var heroActivities: [String] {
        let promoted = promotedActivities
        return Array((promoted.count < 3 ? Self.fallbackHeroActivities : promoted).prefix(5))
    }

    /// Highlights some business in the pool carries, in canonical order.
    var highlightOptions: [String] {
        let pool = searchActive ? allActivities + searchActivities : allActivities
        let present = Set(pool.flatMap { $0.business?.highlights ?? [] })
        return DiscoveryCatalog.highlights.map(\.value).filter(present.contains)
    }

    // MARK: - Results

    var trimmedSearch: String { searchText.trimmingCharacters(in: .whitespacesAndNewlines) }

    var searchActive: Bool { trimmedSearch.count >= Self.searchMinLength }

    var searchLoading: Bool { searchActive && searchBusy }

    /// The feed, minus activities whose business is hidden.
    var allActivities: [DiscoveryActivityNode] {
        (nearbyActivities ?? []).filter { $0.business != nil }
    }

    /// The first feed is still on its way.
    var nearbyLoading: Bool { nearbyActivities == nil && !nearbyFailed }

    /// A new location's feed is on its way over the old one.
    var nearbyRefreshing: Bool { nearbyInFlight && nearbyActivities != nil && nearbyInFlightKey != nearbyShownKey }

    /// Nearby matches A–Z, then, while searching, the rest of the platform's
    /// matches A–Z.
    var filteredSummaries: [BusinessSummary] {
        let term = searchActive ? trimmedSearch : nil
        let nearby = allActivities.filter { activity in
            (term.map { matches(activity, term: $0) } ?? true) && passesFilters(activity)
        }
        let summaries = Self.groupByBusiness(nearby)
        guard term != nil else { return summaries }
        let nearbyIds = Set(nearby.compactMap { $0.business?.id })
        let global = searchActivities.filter { activity in
            guard let business = activity.business else { return false }
            return !nearbyIds.contains(business.id) && passesFilters(activity)
        }
        return summaries + Self.groupByBusiness(global)
    }

    /// Every result activity, soonest next session first; none last.
    var filteredActivities: [DiscoveryActivityNode] {
        filteredSummaries
            .flatMap(\.activities)
            .enumerated()
            .sorted { lhs, rhs in
                let left = lhs.element.sessions?.nodes.first?.startAt?.date
                let right = rhs.element.sessions?.nodes.first?.startAt?.date
                switch (left, right) {
                case let (left?, right?) where left != right: return left < right
                case (_?, nil): return true
                case (nil, _?): return false
                default: return lhs.offset < rhs.offset
                }
            }
            .map(\.element)
    }

    private func matches(_ activity: DiscoveryActivityNode, term: String) -> Bool {
        let candidates = [activity.name, activity.type.map(DiscoveryFormat.activityLabel), activity.business?.name]
        return candidates.contains { $0?.range(of: term, options: .caseInsensitive) != nil }
    }

    private func passesFilters(_ activity: DiscoveryActivityNode) -> Bool {
        if !sports.isEmpty, !sports.contains(activity.type ?? "") { return false }
        if !highlights.isEmpty {
            let carried = Set(activity.business?.highlights ?? [])
            if !highlights.contains(where: carried.contains) { return false }
        }
        return true
    }

    private static func groupByBusiness(_ activities: [DiscoveryActivityNode]) -> [BusinessSummary] {
        var order: [ID] = []
        var groups: [ID: BusinessSummary] = [:]
        for activity in activities {
            guard let business = activity.business else { continue }
            if groups[business.id] == nil {
                order.append(business.id)
                groups[business.id] = BusinessSummary(business: business, activities: [])
            }
            groups[business.id]?.activities.append(activity)
        }
        return order
            .compactMap { groups[$0] }
            .enumerated()
            .sorted { lhs, rhs in
                let order = lhs.element.business.name.localizedCompare(rhs.element.business.name)
                return order == .orderedSame ? lhs.offset < rhs.offset : order == .orderedAscending
            }
            .map(\.element)
    }

    // MARK: - Business card labels

    /// "Ottawa · 12 open classes", or the sessions part alone.
    func metaLabel(_ summary: BusinessSummary) -> String {
        let sessions = sessionsLabel(summary.business)
        guard let locality = locality(summary) else { return sessions }
        return L10n.format("discover.businessMeta", table: .discovery, locality, sessions)
    }

    private func locality(_ summary: BusinessSummary) -> String? {
        var seen = Set<String>()
        var places: [String] = []
        for activity in summary.activities {
            for location in activity.availableLocations ?? [] {
                guard let place = location.addressCity ?? location.name, !place.isEmpty, !seen.contains(place) else { continue }
                seen.insert(place)
                places.append(place)
            }
        }
        if places.count == 1 { return places[0] }
        if places.count > 1 {
            return L10n.format("discover.localityWithMore", table: .discovery, places[0], places.count - 1)
        }
        let first = summary.business.locations?.nodes.first
        return first?.addressCity ?? first?.addressRegion
    }

    private func sessionsLabel(_ business: DiscoveryBusiness) -> String {
        if DiscoveryFormat.isBookingOnly(business.structures) {
            return DiscoveryFormat.bookingAvailability(
                business.nextBookingAvailability?.date,
                timeZone: DiscoveryFormat.timeZone(business.localization?.timezone)
            )
        }
        return DiscoveryFormat.openSessions(openSessions(business.id), structures: business.structures)
    }

    /// Open upcoming sessions across the business's whole feed — the nearby
    /// one, or its search activities for a business only search found (the
    /// web counts 0 for those).
    private func openSessions(_ businessId: ID) -> Int {
        let nearby = allActivities.filter { $0.business?.id == businessId }
        let source = nearby.isEmpty ? searchActivities.filter { $0.business?.id == businessId } : nearby
        return source.reduce(0) { total, activity in
            activity.registration?.status == "open" ? total + (activity.sessions?.totalCount ?? 0) : total
        }
    }

    /// Up to four activity types, in feed order, and how many more there are.
    func activityChips(_ summary: BusinessSummary) -> (labels: [String], more: Int) {
        var seen = Set<String>()
        var types: [String] = []
        for activity in summary.activities {
            guard let type = activity.type, !seen.contains(type) else { continue }
            seen.insert(type)
            types.append(type)
        }
        return (
            types.prefix(Self.activityChipLimit).map(DiscoveryFormat.activityLabel),
            max(0, types.count - Self.activityChipLimit)
        )
    }

    /// "November 13 · 8:00–9:30pm" on the business's clock, with its zone
    /// ("… 8:00–8:45am PST") when that clock differs from the viewer's: the
    /// Activities lens sorts by instant across businesses, so a bare 8:00
    /// Pacific after 10:00 Eastern rows would read out of order.
    func activityWhen(_ activity: DiscoveryActivityNode) -> String? {
        guard let next = activity.sessions?.nodes.first, let start = next.startAt?.date else { return nil }
        let timeZone = DiscoveryFormat.timeZone(activity.business?.localization?.timezone)
        let when = DiscoveryFormat.sessionDateTime(start: start, end: next.endAt?.date, today: today, timeZone: timeZone)
        guard let zone = DiscoveryFormat.zoneLabel(start, timeZone: timeZone) else {
            return DiscoveryFormat.keepingTimeTogether(when)
        }
        return DiscoveryFormat.keepingTimeTogether("\(when) \(zone)")
    }

    // MARK: - Favorites

    /// Signed in and waiting on the first answer.
    var favoritesLoading: Bool { isSignedIn && !favoritesFailed && !favoritesLoaded }

    var favoriteCards: [FavoriteCard] {
        guard let me = favoritesMe else { return [] }
        let index = BookingsIndex(me)
        let businesses = (me.user?.favoriteBusinesses ?? []).filter { !hiddenFavorites.contains($0.id) }
        return businesses
            .sorted { lhs, rhs in
                let left = index.upcoming[lhs.id]?.first?.start
                let right = index.upcoming[rhs.id]?.first?.start
                if left != right {
                    switch (left, right) {
                    case let (left?, right?): return left < right
                    case (_?, nil): return true
                    case (nil, _?): return false
                    default: break
                    }
                }
                let leftPast = index.lastPast[lhs.id]
                let rightPast = index.lastPast[rhs.id]
                if leftPast != rightPast {
                    switch (leftPast, rightPast) {
                    case let (leftPast?, rightPast?): return rightPast < leftPast
                    case (_?, nil): return true
                    case (nil, _?): return false
                    default: break
                    }
                }
                return lhs.name.localizedCompare(rhs.name) == .orderedAscending
            }
            .map { card(for: $0, registered: index.upcoming[$0.id] ?? []) }
    }

    private func card(for business: DiscoveryBusiness, registered: [BookingsIndex.Registered]) -> FavoriteCard {
        let nouns = DiscoveryFormat.sessionNouns(business.structures)
        let registeredIds = Set(registered.map(\.id))
        let open = (business.sessions ?? [])
            .compactMap { session -> (DiscoveryBusiness.Session, Date)? in
                guard let start = session.startAt?.date,
                      session.status == "scheduled" || session.status == "active",
                      session.activity?.registration?.status == "open"
                else { return nil }
                return (session, start)
            }
            .sorted { $0.1 < $1.1 }
        let openRows = open
            .filter { !registeredIds.contains($0.0.id) }
            .map { session, start in
                row(id: session.id, title: session.name ?? session.activity?.name, start: start, staff: session.staff, registered: false)
            }
        let registeredRows = registered.map {
            row(id: $0.id, title: $0.title, start: $0.start, staff: $0.staff, registered: true)
        }
        let relevant = registeredRows.isEmpty ? openRows : registeredRows

        let hint: String
        if !registered.isEmpty {
            hint = L10n.format("discover.favoriteHintRegistered", table: .discovery, nouns.other)
        } else if DiscoveryFormat.isBookingOnly(business.structures) {
            hint = DiscoveryFormat.bookingAvailability(
                business.nextBookingAvailability?.date,
                timeZone: DiscoveryFormat.timeZone(business.localization?.timezone)
            )
        } else if !open.isEmpty {
            hint = L10n.format("discover.favoriteHintOpen", table: .discovery, nouns.other)
        } else {
            hint = L10n.string("discover.favoriteHintEmpty", table: .discovery)
        }

        let rows = Array(relevant.prefix(2))
        return FavoriteCard(
            business: business,
            hint: hint,
            rows: rows,
            emptyLabel: rows.isEmpty ? L10n.format("discover.noUpcomingSessions", table: .discovery, nouns.other) : nil,
            footer: relevant.count > 2 ? L10n.format("discover.seeAllSessions", table: .discovery, nouns.other) : nil
        )
    }

    /// A favorite's session: its name, when it starts and who leads it.
    private func row(id: ID, title: String?, start: Date, staff: [DiscoveryStaffAssignment]?, registered: Bool) -> FavoriteCard.Row {
        let name = Self.instructor(staff)?.name?.full
        return FavoriteCard.Row(
            id: id,
            title: title ?? "",
            start: start,
            instructorName: name?.isEmpty == false ? name : nil,
            registered: registered
        )
    }

    /// The lead instructor, else an instructor, else the host; never a
    /// referee or other role.
    private static func instructor(_ staff: [DiscoveryStaffAssignment]?) -> DiscoveryStaffAssignment.Member? {
        for role in ["instructor.lead", "instructor", "host"] {
            if let match = staff?.first(where: { $0.role == role })?.staffMember { return match }
        }
        return nil
    }

    /// The viewer's confirmed upcoming sessions per business, soonest first,
    /// and the latest one they went to.
    private struct BookingsIndex {
        struct Registered {
            let id: ID
            let title: String?
            let start: Date
            let staff: [DiscoveryStaffAssignment]?
        }

        var upcoming: [ID: [Registered]] = [:]
        var lastPast: [ID: Date] = [:]

        init(_ me: GoDiscoveryFavoritesQuery.Data.Me) {
            for booking in me.upcomingBookings?.nodes ?? [] {
                guard booking.status == "confirmed",
                      let session = booking.session,
                      let business = session.activity?.business?.id,
                      let start = session.startAt?.date
                else { continue }
                upcoming[business, default: []].append(
                    Registered(id: session.id, title: session.name ?? session.activity?.name, start: start, staff: session.staff)
                )
            }
            for key in upcoming.keys {
                upcoming[key]?.sort { $0.start < $1.start }
            }
            for booking in me.previousBookings?.nodes ?? [] {
                guard let session = booking.session,
                      let business = session.activity?.business?.id,
                      let start = session.startAt?.date
                else { continue }
                if let latest = lastPast[business], !(latest < start) { continue }
                lastPast[business] = start
            }
        }
    }
}

extension DiscoveryBusiness {
    /// The business a search activity belongs to, without the list it came in.
    var withoutActivities: DiscoveryBusiness {
        DiscoveryBusiness(
            id: id,
            name: name,
            handle: handle,
            kind: kind,
            structures: structures,
            highlights: highlights,
            localization: localization,
            nextBookingAvailability: nextBookingAvailability,
            channels: channels,
            brand: brand,
            locations: locations,
            sessions: sessions,
            activities: nil
        )
    }
}
