import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// Where a tap on Discover leads; the host app maps it onto its own routes.
public enum DiscoveryDestination: Hashable, Sendable {
    /// The business's page: a favorite card's own tap. `brand` is the card's
    /// own, so the page opens in the business's colours rather than turning
    /// branded once it loads.
    /// `preview` is what the card knows of the page (its mark and cover),
    /// for the page's skeleton.
    case business(handle: String, name: String, brand: BrandTheme? = nil, preview: BusinessPagePreview? = nil)
    /// A session's detail, over its business.
    case session(id: ID, handle: String, title: String)
    /// The business's Schedule, straight: a favorite's "+", invitation,
    /// schedule band and Book.
    case schedule(handle: String, name: String, brand: BrandTheme? = nil)
    /// The viewer's account at the business (bookings and passes there),
    /// straight: a favorite's Your account.
    case account(handle: String, name: String, brand: BrandTheme? = nil)
}

/// Sessions Go's Discover tab: the native go.sessions.website home page. A
/// hero with search, location, filters and the Businesses | Activities lens;
/// the viewer's favorites; and what's popular nearby (or search results).
/// Reads the root client from `VerticalsHost`.
///
/// The host owns the navigation stack and its title, and hands `open` the
/// destination of every tap.
public struct DiscoveryScreen: View {
    private let open: (DiscoveryDestination) -> Void

    @Environment(VerticalsHost.self) private var host
    @State private var model: DiscoveryModel?

    public init(open: @escaping (DiscoveryDestination) -> Void) {
        self.open = open
    }

    public var body: some View {
        Group {
            if let model {
                DiscoveryContent(model: model, open: open)
            } else {
                Color.sessionsBackground
            }
        }
        .onAppear {
            if model == nil {
                model = DiscoveryModel(client: host.client, origin: host.webOrigin)
            }
        }
    }
}

private struct DiscoveryContent: View {
    @Bindable var model: DiscoveryModel
    let open: (DiscoveryDestination) -> Void

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @State private var showingLocation = false
    @State private var showingFilters = false
    @State private var knownFavorites: Set<ID>?
    @FocusState private var searchFocused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SessionsSpacing.xxl) {
                hero
                favoritesSection
                nearbySection
            }
            .padding(.horizontal, SessionsSpacing.lg)
            .padding(.top, SessionsSpacing.sm)
            .padding(.bottom, SessionsSpacing.xxl)
            .frame(maxWidth: 1280)
            .frame(maxWidth: .infinity)
        }
        // Back to the top when the bar's menu picks Discover again.
        .scrollsToTopOnRequest()
        .background(Color.sessionsBackground)
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await model.refresh() }
        .task { await model.loadPage() }
        .task(id: host.isSignedIn) { await model.setSignedIn(host.isSignedIn) }
        .task(id: model.nearbyKey) { await model.loadNearby() }
        .task(id: model.searchText) { await model.search(model.searchText) }
        // A business favorited or unfavorited elsewhere reorders the rail.
        .task(id: FavoritesModel.shared(for: host).businesses) {
            let favorites = FavoritesModel.shared(for: host)
            await favorites.load()
            if let knownFavorites, knownFavorites != favorites.businesses {
                await model.loadFavorites()
            }
            knownFavorites = favorites.businesses
        }
        .sheet(isPresented: $showingLocation) {
            DiscoveryLocationSheet(model: model)
        }
        .sheet(isPresented: $showingFilters) {
            DiscoveryFiltersSheet(model: model)
        }
    }

    // MARK: - Hero

    private var hero: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            HeroEmoji(types: model.heroActivities)
            VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                Text(L10n.string("discover.heroHeading", table: .discovery))
                    .font(SessionsTypography.heroTitle)
                    .accessibilityAddTraits(.isHeader)
                Text(L10n.string("discover.heroSubheading", table: .discovery))
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(Color.sessionsSubduedText)
            }
            searchField
            controls
        }
    }

    private var searchField: some View {
        HStack(spacing: SessionsSpacing.sm) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Color.sessionsSubduedText)
                .accessibilityHidden(true)
            TextField(L10n.string("discover.searchPlaceholder", table: .discovery), text: $model.searchText)
                .focused($searchFocused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .onSubmit { searchFocused = false }
            if model.searchLoading {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel(L10n.string("discover.searching", table: .discovery))
            }
            if !model.searchText.isEmpty {
                Button {
                    model.searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Color.sessionsSubduedText)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.string("showtimes.clearSelection"))
            }
        }
        .font(.body)
        .padding(.horizontal, SessionsSpacing.md)
        .padding(.vertical, SessionsSpacing.md)
        .background(Color.sessionsSecondaryBackground, in: RoundedRectangle(cornerRadius: brand.radii.field, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { searchFocused = true }
    }

    /// Location, Filters and the lens: one row when it fits, the lens on a
    /// row of its own when it doesn't.
    private var controls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: SessionsSpacing.sm) {
                locationPill
                filtersPill
                Spacer(minLength: SessionsSpacing.sm)
                lensPicker.fixedSize()
            }
            VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                HStack(spacing: SessionsSpacing.sm) {
                    locationPill
                    filtersPill
                }
                lensPicker
            }
        }
    }

    private var locationPill: some View {
        Button { showingLocation = true } label: {
            HStack(spacing: SessionsSpacing.xs) {
                Image(systemName: "location.fill")
                    .font(.caption)
                Text(model.hasLocation ? model.locationLabel : L10n.string("discover.locationPromptAction", table: .discovery))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
            }
            .font(SessionsTypography.rowSubtitle.weight(.medium))
            .foregroundStyle(model.hasLocation ? Color.primary : brand.accentTextColor)
            .padding(.horizontal, SessionsSpacing.md)
            .padding(.vertical, SessionsSpacing.sm)
            .background(
                model.hasLocation ? AnyShapeStyle(Color.sessionsSecondaryBackground) : AnyShapeStyle(brand.accentColor.opacity(0.12)),
                in: brand.radii.roundShape
            )
            .contentShape(brand.radii.roundShape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            model.hasLocation
                ? L10n.format("discover.locationNear", table: .discovery, model.locationLabel)
                : L10n.string("discover.locationPromptAction", table: .discovery)
        )
    }

    private var filtersPill: some View {
        Button { showingFilters = true } label: {
            HStack(spacing: SessionsSpacing.xs) {
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.caption.weight(.semibold))
                Text(L10n.string("discover.filtersTitle", table: .discovery))
                if model.activeFilterCount > 0 {
                    Text(model.activeFilterCount, format: .number)
                        .font(SessionsTypography.captionSmall.weight(.bold))
                        .foregroundStyle(brand.accentOnColor)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(brand.accentColor, in: Capsule())
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .font(SessionsTypography.rowSubtitle.weight(.medium))
            .foregroundStyle(Color.primary)
            .padding(.horizontal, SessionsSpacing.md)
            .padding(.vertical, SessionsSpacing.sm)
            .background(Color.sessionsSecondaryBackground, in: brand.radii.roundShape)
            .contentShape(brand.radii.roundShape)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .sessionsAnimation(value: model.activeFilterCount)
    }

    private var lensPicker: some View {
        Picker(L10n.string("discover.activitiesViewLabel", table: .discovery), selection: $model.lens) {
            Text(L10n.string("discover.resultsBusinesses", table: .discovery)).tag(DiscoveryModel.Lens.businesses)
            Text(L10n.string("discover.resultsActivities", table: .discovery)).tag(DiscoveryModel.Lens.activities)
        }
        .pickerStyle(.segmented)
    }

    // MARK: - Favorites

    @ViewBuilder
    private var favoritesSection: some View {
        let cards = model.favoriteCards
        Group {
            if !model.isSignedIn {
                EmptyView()
            } else if model.favoritesFailed, model.favoritesMe == nil {
                section(favoritesHeader) {
                    SessionsErrorState { Task { await model.loadFavorites() } }
                }
            } else if model.favoritesLoading {
                if model.favoritesHint > 0 {
                    section(favoritesHeader) {
                        grid(minimum: 320) {
                            ForEach(0..<model.favoritesHint, id: \.self) { _ in DiscoveryFavoriteCardSkeleton() }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(L10n.string("common.loading"))
                    }
                }
            } else if !cards.isEmpty {
                section(favoritesHeader) {
                    grid(minimum: 320) {
                        ForEach(cards) { card in
                            favoriteCard(card)
                                .transition(.sessionsCollapse)
                        }
                    }
                }
            }
        }
        .sessionsAnimation(value: cards.map(\.id))
    }

    private var favoritesHeader: some View {
        SectionHeader(
            L10n.string("discover.yourFavorites", table: .discovery),
            subtitle: L10n.string("discover.yourFavoritesSubtitle", table: .discovery)
        )
    }

    private func favoriteCard(_ card: DiscoveryModel.FavoriteCard) -> some View {
        let business = card.business
        let openSchedule = { open(.schedule(handle: business.handle, name: business.name, brand: business.brandTheme)) }
        return DiscoveryFavoriteCard(
            card: card,
            origin: model.origin,
            openBusiness: { open(.business(handle: business.handle, name: business.name, brand: business.brandTheme, preview: business.pagePreview)) },
            openSchedule: openSchedule,
            openSession: { row in open(.session(id: row.id, handle: business.handle, title: row.title)) }
        )
        // What people come to a favorite for, one press away (the web's Go
        // menu nests the same two under each favorite): book the next
        // place, or open what they hold there. The rail is editable too: a
        // favourite comes back with a tap on the heart, so Remove is a
        // reversible switch, drawn neutral, last.
        .contextMenu {
            // A tap opens the business's Home, so the menu leads with booking.
            Button(action: openSchedule) {
                Label(L10n.string("discover.favoriteBook", table: .discovery), systemImage: "calendar.badge.plus")
            }
            Button {
                open(.account(handle: business.handle, name: business.name, brand: business.brandTheme))
            } label: {
                Label(L10n.string("discover.favoriteAccount", table: .discovery), systemImage: "person.crop.circle")
            }
            Divider()
            Button {
                model.hideFavorite(business.id)
                Task { await FavoritesModel.shared(for: host).toggleBusiness(business.id, name: business.name) }
            } label: {
                Label(L10n.string("favorites.remove"), systemImage: "heart.slash")
            }
        }
    }

    // MARK: - Nearby

    private var nearbySection: some View {
        let summaries = model.filteredSummaries
        let searching = model.searchActive
        return VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
            SectionHeader(
                searching
                    ? L10n.format("discover.searchResultsHeading", table: .discovery, model.trimmedSearch)
                    : L10n.string("discover.nearbyBusinesses", table: .discovery),
                subtitle: searching
                    ? L10n.string("discover.searchResultsSubtitle", table: .discovery)
                    : L10n.string("discover.nearbyBusinessesSubtitle", table: .discovery)
            ) {
                if let busy = searching
                    ? (model.searchLoading ? L10n.string("discover.searching", table: .discovery) : nil)
                    : (model.nearbyRefreshing ? L10n.string("discover.updating", table: .discovery) : nil) {
                    HStack(spacing: SessionsSpacing.xs) {
                        ProgressView().controlSize(.mini)
                        Text(busy)
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsSubduedText)
                    }
                    .transition(.opacity)
                }
            }

            if !model.filterChips.isEmpty {
                filterChipsRow
                    .transition(.sessionsCollapse)
            }

            nearbyContent(summaries, searching: searching)
        }
        .sessionsAnimation(value: model.filterChips)
        .sessionsAnimation(SessionsMotion.swap, value: model.nearbyRefreshing || model.searchLoading)
    }

    @ViewBuilder
    private func nearbyContent(_ summaries: [DiscoveryModel.BusinessSummary], searching: Bool) -> some View {
        if searching, model.searchFailed, summaries.isEmpty {
            SessionsErrorState { Task { await model.search(model.searchText) } }
        } else if !searching, model.nearbyFailed {
            SessionsErrorState { Task { await model.loadNearby(force: true) } }
        } else if searching ? (model.searchLoading && summaries.isEmpty) : model.nearbyLoading {
            grid(minimum: 264) {
                ForEach(0..<6, id: \.self) { _ in DiscoveryBusinessCardSkeleton() }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L10n.string("common.loading"))
        } else if summaries.isEmpty {
            emptyState(searching: searching)
        } else {
            Group {
                switch model.lens {
                case .businesses:
                    grid(minimum: 264) {
                        ForEach(summaries) { summary in
                            let chips = model.activityChips(summary)
                            Button {
                                open(.business(
                                    handle: summary.business.handle,
                                    name: summary.business.name,
                                    brand: summary.business.brandTheme,
                                    preview: summary.business.pagePreview
                                ))
                            } label: {
                                DiscoveryBusinessCard(
                                    business: summary.business,
                                    origin: model.origin,
                                    meta: model.metaLabel(summary),
                                    chips: chips.labels,
                                    moreChips: chips.more
                                )
                            }
                            .buttonStyle(.plain)
                            .modifier(businessPeek(summary))
                        }
                    }
                case .activities:
                    grid(minimum: 304) {
                        ForEach(model.filteredActivities) { activity in
                            if let business = activity.business {
                                Button { openActivity(activity, business: business) } label: {
                                    DiscoveryActivityRow(
                                        activity: activity,
                                        business: business,
                                        origin: model.origin,
                                        when: model.activityWhen(activity)
                                    )
                                }
                                .buttonStyle(.plain)
                                .modifier(activityPeek(activity, business: business))
                            }
                        }
                    }
                }
            }
            .opacity(!searching && model.nearbyRefreshing ? 0.4 : 1)
        }
    }

    /// A business card's long press: the business larger — its band, name,
    /// where and what's on next — with its Home, Book, the viewer's account
    /// there and the heart under it.
    private func businessPeek(_ summary: DiscoveryModel.BusinessSummary) -> DiscoveryPeekModifier {
        let business = summary.business
        return DiscoveryPeekModifier(business: business, open: openBusiness(business), host: host, navigate: open) {
            DiscoveryBusinessPeek(
                business: business,
                origin: model.origin,
                title: business.name,
                subtitle: model.metaLabel(summary),
                lines: summary.activities.map { ($0.name, model.activityWhen($0)) }
            )
        }
    }

    /// An activity row's long press: the activity over its business's band,
    /// with its next session, the business's Home, Book and the heart.
    private func activityPeek(_ activity: DiscoveryActivityNode, business: DiscoveryBusiness) -> DiscoveryPeekModifier {
        let place = (activity.availableLocations ?? []).compactMap { $0.name?.nilIfBlank ?? $0.addressCity?.nilIfBlank }.first
        return DiscoveryPeekModifier(
            business: business,
            open: (
                L10n.string("schedule.peek.open", table: .schedule),
                "arrow.up.forward.app",
                { openActivity(activity, business: business) }
            ),
            alsoOpensBusiness: true,
            host: host,
            navigate: open
        ) {
            DiscoveryBusinessPeek(
                business: business,
                origin: model.origin,
                eyebrow: business.name,
                title: activity.name,
                subtitle: [model.activityWhen(activity), place].compactMap { $0 }.joined(separator: " · ").nilIfBlank
            )
        }
    }

    private func openBusiness(_ business: DiscoveryBusiness) -> (String, String, () -> Void) {
        (
            L10n.string("schedule.peek.open", table: .schedule),
            "arrow.up.forward.app",
            { open(.business(handle: business.handle, name: business.name, brand: business.brandTheme, preview: business.pagePreview)) }
        )
    }

    private func openActivity(_ activity: DiscoveryActivityNode, business: DiscoveryBusiness) {
        if let session = activity.sessions?.nodes.first {
            open(.session(id: session.id, handle: business.handle, title: activity.name))
        } else {
            open(.business(handle: business.handle, name: business.name, brand: business.brandTheme, preview: business.pagePreview))
        }
    }

    private var filterChipsRow: some View {
        let chips = model.filterChips
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: SessionsSpacing.sm) {
                ForEach(chips) { chip in
                    Button { model.remove(chip) } label: {
                        HStack(spacing: SessionsSpacing.xs) {
                            if !chip.emoji.isEmpty { Text(chip.emoji) }
                            Text(chip.label)
                            Image(systemName: "xmark")
                                .font(.caption2.weight(.bold))
                        }
                        .font(SessionsTypography.rowSubtitle.weight(.medium))
                        .foregroundStyle(brand.accentTextColor)
                        .padding(.horizontal, SessionsSpacing.md)
                        .padding(.vertical, SessionsSpacing.sm - 2)
                        .background(brand.accentColor.opacity(0.12), in: brand.radii.roundShape)
                        .contentShape(brand.radii.roundShape)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.format("discover.filterChipRemove", table: .discovery, chip.label))
                }
                if chips.count > 1 {
                    Button(L10n.string("discover.clearFilters", table: .discovery)) { model.resetFilters() }
                        .font(SessionsTypography.rowSubtitle.weight(.semibold))
                        .foregroundStyle(brand.accentTextColor)
                        .padding(.horizontal, SessionsSpacing.xs)
                }
            }
        }
        .scrollClipDisabled()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.string("discover.activeFiltersLabel", table: .discovery))
    }

    @ViewBuilder
    private func emptyState(searching: Bool) -> some View {
        if !searching, !model.hasLocation {
            SessionsEmptyState(
                L10n.string("discover.locationPromptHeading", table: .discovery),
                message: L10n.string("discover.locationPromptSubheading", table: .discovery),
                systemImage: "mappin.and.ellipse",
                compact: true
            ) {
                Button(L10n.string("discover.locationPromptAction", table: .discovery)) { showingLocation = true }
                    .buttonStyle(.sessions(.primary, fullWidth: false))
                    .padding(.top, SessionsSpacing.sm)
            }
        } else {
            let canClear = searching || model.activeFilterCount > 0
            SessionsEmptyState(
                emptyHeading(searching: searching),
                message: canClear
                    ? L10n.string("discover.emptySubtitle", table: .discovery)
                    : L10n.string("discover.emptyNearSubtitle", table: .discovery),
                systemImage: "magnifyingglass",
                compact: true
            ) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: SessionsSpacing.sm) { emptyButtons(canClear: canClear) }
                    VStack(alignment: .leading, spacing: SessionsSpacing.sm) { emptyButtons(canClear: canClear) }
                }
                .padding(.top, SessionsSpacing.sm)
            }
        }
    }

    @ViewBuilder
    private func emptyButtons(canClear: Bool) -> some View {
        if canClear {
            Button(L10n.string("discover.clearFilters", table: .discovery)) { model.clearFilters() }
                .buttonStyle(.sessions(.primary, fullWidth: false))
        }
        Button(L10n.string("discover.locationPromptAction", table: .discovery)) { showingLocation = true }
            .buttonStyle(.sessions(canClear ? .secondary : .primary, fullWidth: false))
    }

    private func emptyHeading(searching: Bool) -> String {
        if searching {
            return L10n.format("discover.searchEmpty", table: .discovery, model.trimmedSearch)
        }
        if model.allActivities.isEmpty {
            let location = model.locationLabel
            return location.isEmpty
                ? L10n.string("discover.empty", table: .discovery)
                : L10n.format("discover.emptyNear", table: .discovery, location)
        }
        return L10n.string("discover.emptyFiltered", table: .discovery)
    }

    // MARK: - Layout

    private func section<Header: View, Content: View>(_ header: Header, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
            header
            content()
        }
    }

    /// One column on a phone, as many as fit on a wider screen.
    private func grid<Content: View>(minimum: CGFloat, @ViewBuilder content: () -> Content) -> some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: minimum), spacing: SessionsSpacing.md, alignment: .top)],
            alignment: .leading,
            spacing: SessionsSpacing.md
        ) {
            content()
        }
    }
}

/// The hero's five activity emoji, on small tiles that lean in turn.
private struct HeroEmoji: View {
    let types: [String]

    @Environment(\.brandTheme) private var brand

    var body: some View {
        HStack(spacing: -SessionsSpacing.xs) {
            ForEach(Array(types.enumerated()), id: \.element) { index, type in
                Text(DiscoveryFormat.activityEmoji(type))
                    .font(.title3)
                    .frame(width: 40, height: 40)
                    .background(Color.sessionsSecondaryBackground, in: RoundedRectangle(cornerRadius: brand.radii.md, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: brand.radii.md, style: .continuous)
                            .stroke(Color.sessionsBackground, lineWidth: 2)
                    }
                    .rotationEffect(.degrees(index.isMultiple(of: 2) ? -6 : 6))
                    .offset(y: index.isMultiple(of: 2) ? 0 : 4)
            }
        }
        .padding(.bottom, SessionsSpacing.xs)
        .accessibilityHidden(true)
    }
}

/// A Discover card's long press, in the business's own colours: the peek,
/// then the tap's own destination, Book (its Schedule), the viewer's account
/// there when signed in, and the heart last.
struct DiscoveryPeekModifier: ViewModifier {
    let business: DiscoveryBusiness
    let primary: (title: String, systemImage: String, action: () -> Void)
    var alsoOpensBusiness = false
    let host: VerticalsHost
    let destination: (DiscoveryDestination) -> Void
    let preview: () -> DiscoveryBusinessPeek

    init(
        business: DiscoveryBusiness,
        open primary: (String, String, () -> Void),
        alsoOpensBusiness: Bool = false,
        host: VerticalsHost,
        navigate destination: @escaping (DiscoveryDestination) -> Void,
        preview: @escaping () -> DiscoveryBusinessPeek
    ) {
        self.business = business
        self.primary = (primary.0, primary.1, primary.2)
        self.alsoOpensBusiness = alsoOpensBusiness
        self.host = host
        self.destination = destination
        self.preview = preview
    }

    func body(content: Content) -> some View {
        content
            .sessionsPeek {
                Button(action: primary.action) {
                    Label(primary.title, systemImage: primary.systemImage)
                }
                Section {
                    if alsoOpensBusiness {
                        Button {
                            destination(.business(handle: business.handle, name: business.name, brand: business.brandTheme, preview: business.pagePreview))
                        } label: {
                            Label(L10n.format("sessionDetail.moreFromBusiness %@", business.name), systemImage: "storefront")
                        }
                    }
                    Button {
                        destination(.schedule(handle: business.handle, name: business.name, brand: business.brandTheme))
                    } label: {
                        Label(L10n.string("discover.favoriteBook", table: .discovery), systemImage: "calendar.badge.plus")
                    }
                    if host.isSignedIn {
                        Button {
                            destination(.account(handle: business.handle, name: business.name, brand: business.brandTheme))
                        } label: {
                            Label(L10n.string("discover.favoriteAccount", table: .discovery), systemImage: "person.crop.circle")
                        }
                    }
                }
                Section {
                    FavoriteMenuButton(.business(business.id), name: business.name)
                }
            } preview: {
                preview()
            }
            // The peek and its menu wear the business's colours, as its card.
            .discoveryBrand(business)
    }
}
