import SwiftUI
import SessionsDesignSystem
import SessionsModels
import SessionsVerticals

/// Renders a business's configured public home page: the visible `blocks` in
/// order, each switched on its `kind`. Presentation-only — every interaction
/// routes back through `actions`. Both buyer apps put `HomeScheduleSlot` in
/// `scheduleContent` (bookable times, leagues and the next sessions, with a
/// way to the full Schedule), and a theatre's productions in
/// `showtimesContent`, which the shared ticket flow renders for each
/// `showtimes` block. Reads brand colours from `@Environment(\.brandTheme)`,
/// which each app injects at its business scope.
///
/// When `blocks` is empty the page falls back to the web default order
/// (hero → schedule → reviews), so an operator who never touched the builder
/// still gets a sensible page.
public struct HomeBlocksView<ScheduleContent: View, HeroAccessory: View, ShowtimesContent: View>: View {
    private let blocks: [HomePageBlock]
    private let staff: [HomeStaffMember]
    private let activities: [HomeActivity]
    private let context: HomeContext
    private let actions: HomeBlockActions
    private let scheduleContent: ScheduleContent
    private let heroAccessory: HeroAccessory
    private let showtimesContent: (HomePageBlock) -> ShowtimesContent
    private let locationScope: HomeLocationScope
    /// The page's place switcher, drawn in the hero's secondary line given
    /// whether the hero's text is dark.
    private var heroPlaceContent: ((Bool) -> AnyView)? = nil
    /// Drawn at the opening hero's top-trailing corner (Go's favourite
    /// heart, as the web's hero carries it), given whether the hero's text
    /// is dark.
    private var heroCornerContent: ((Bool) -> AnyView)? = nil
    /// How a `locationFinder` block draws: the brand page's own picker.
    private var locationFinderContent: ((HomePageBlock) -> AnyView)? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Puts the page's place switcher (`PublicPlaceSwitcher` with the
    /// `.hero(dark:)` style) in the hero's secondary line, followed by the
    /// chosen location's street — the page's own header, where the web draws
    /// it (`HeroPlaceLine`). It replaces the hero's location-name fallback;
    /// an operator's subheadline still shows, above it.
    ///
    /// Nothing changes while `switcher` is nil: the hero keeps its
    /// location-name fallback and spends no stack gap on an empty line.
    public func heroPlaceSwitcher<Switcher, Content: View>(
        _ switcher: Switcher?,
        @ViewBuilder _ content: @escaping (_ switcher: Switcher, _ darkText: Bool) -> Content
    ) -> Self {
        guard let switcher else { return self }
        var copy = self
        copy.heroPlaceContent = { AnyView(content(switcher, $0)) }
        return copy
    }

    /// Puts `content` at the top-trailing corner of the page's opening hero,
    /// just under the bar — where the web's hero carries the favourite
    /// heart. `darkText` is whether the hero's text is dark, so the control
    /// can take the hero's own foreground.
    public func heroCorner<Content: View>(@ViewBuilder _ content: @escaping (_ darkText: Bool) -> Content) -> Self {
        var copy = self
        copy.heroCornerContent = { AnyView(content($0)) }
        return copy
    }

    /// Draws a brand page's `locationFinder` block — the host's picker of the
    /// brand's studios. Without it the block draws nothing.
    public func locationFinder<Content: View>(@ViewBuilder _ content: @escaping (HomePageBlock) -> Content) -> Self {
        var copy = self
        copy.locationFinderContent = { AnyView(content($0)) }
        return copy
    }

    /// `locationScope` is the page's place on a per-location page
    /// (`PublicLocationPages.scope(_:)`): blocks scoped to other locations
    /// leave, a location block on the primary follows the chosen location,
    /// and the hero names it. `.none` keeps every block, as before.
    public init(
        blocks: [HomePageBlock],
        staff: [HomeStaffMember],
        activities: [HomeActivity],
        context: HomeContext,
        actions: HomeBlockActions,
        locationScope: HomeLocationScope = .none,
        @ViewBuilder scheduleContent: () -> ScheduleContent,
        @ViewBuilder heroAccessory: () -> HeroAccessory,
        @ViewBuilder showtimesContent: @escaping (HomePageBlock) -> ShowtimesContent
    ) {
        self.blocks = blocks
        self.staff = staff
        self.activities = activities
        self.context = context
        self.actions = actions
        self.locationScope = locationScope
        self.scheduleContent = scheduleContent()
        self.heroAccessory = heroAccessory()
        self.showtimesContent = showtimesContent
    }

    private var renderedBlocks: [HomePageBlock] {
        let visible = blocks.filter(\.visible)
        guard visible.isEmpty else {
            // A block with nothing to show is left out entirely, as the web's
            // `BlockReveal hasContent` collapses it — so no stack gap is
            // spent on it either.
            // On a per-location page, a block scoped to other locations
            // leaves too (after the default-page check, so a page of only
            // scoped blocks never falls back to the default one).
            let shown = visible.filter {
                locationScope.shows($0)
                    && HomeBlockContent.hasContent($0, context: context, locationScope: locationScope)
            }
            // Every home page opens on a cover: one that doesn't lead with a
            // hero gets the brand's gradient under its name, as the web does.
            guard shown.first?.kind == .hero else {
                return [HomePageBlock(id: ID("cover"), kind: .hero)] + shown
            }
            return shown
        }
        // Default page for a business that never configured the builder.
        return [
            HomePageBlock(id: ID("hero"), kind: .hero),
            HomePageBlock(id: ID("schedule"), kind: .schedule),
            HomePageBlock(id: ID("reviews"), kind: .reviews, reviews: ReviewsBlockConfig(title: nil, maxCount: nil)),
        ]
    }

    public var body: some View {
        // Inside the host's scroll view, so a `block` CTA can scroll the page
        // to the block it names (every block carries `.id(block.id)`).
        ScrollViewReader { proxy in
            let actions = resolvedActions(proxy)
            VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
                ForEach(renderedBlocks) { block in
                    view(for: block, actions: actions)
                        .id(block.id)
                        .transition(.sessionsCollapse)
                    // Anything the host injects sits directly beneath the hero.
                    // Without one there is no slot at all, so the blocks keep
                    // their normal spacing.
                    if block.kind == .hero, HeroAccessory.self != EmptyView.self {
                        heroAccessory
                    }
                }
            }
            // A location swap folds scoped blocks in and out rather than
            // popping them.
            .sessionsAnimation(value: locationScope)
        }
    }

    /// The hero's context, naming the chosen (else primary) location.
    private var heroContext: HomeContext {
        guard let name = locationScope.featuredName else { return context }
        var context = context
        context.primaryLocationName = name
        return context
    }

    /// The host's actions, with `block` CTAs handled here: they scroll to a
    /// sibling block rather than navigating, so no host has to know the ids.
    private func resolvedActions(_ proxy: ScrollViewProxy) -> HomeBlockActions {
        var resolved = actions
        let hostCta = actions.onCta
        let reduceMotion = reduceMotion
        resolved.onCta = { cta in
            guard cta.targetKind == .block else { return hostCta(cta) }
            guard let target = cta.targetValue else { return }
            withAnimation(reduceMotion ? nil : .default) {
                proxy.scrollTo(ID(target), anchor: .top)
            }
        }
        return resolved
    }

    @ViewBuilder
    private func view(for block: HomePageBlock, actions: HomeBlockActions) -> some View {
        switch block.kind {
        case .hero:
            HeroBlockView(
                config: block.hero,
                context: heroContext,
                actions: actions,
                placeSwitcher: heroPlaceContent,
                // At a location, the street's first part ("100 Harbour
                // St"); on one page for the whole business, its address
                // (`HomeLocationScope.heroStreet`).
                placeStreet: locationScope.heroStreet(subheadline: block.hero?.subheadline),
                corner: block.id == renderedBlocks.first?.id ? heroCornerContent : nil
            )

        case .schedule:
            scheduleContent

        case .booking:
            ScheduleCtaBlock(
                title: context.strings.scheduleTitle,
                action: context.strings.scheduleAction
            ) { actions.onOpenSchedule(nil) }

        case .staffCarousel:
            if let config = block.staffCarousel {
                StaffCarouselView(config: config, staff: staff, context: context, onSelect: actions.onSelectStaff)
            }

        case .activityCarousel:
            if let config = block.activityCarousel {
                ActivityCarouselView(config: config, activities: activities, context: context, onSelect: actions.onSelectActivity)
            }

        case .mediaCarousel:
            if let config = block.mediaCarousel {
                MediaCarouselView(config: config, context: context)
            }

        case .linksGrid:
            if let config = block.linksGrid {
                LinksGridView(config: config, context: context, onOpenURL: actions.onOpenURL)
            }

        case .productsGrid:
            if let config = block.productsGrid {
                ProductsGridView(config: config, context: context, onOpenProducts: actions.onOpenProducts, onSelectProduct: actions.onSelectProduct)
            }

        case .reviews:
            ReviewsBlockView(config: block.reviews ?? ReviewsBlockConfig(title: nil, maxCount: nil), context: context, entry: actions.onWriteReview)

        case .showtimes:
            showtimesContent(block)

        case .richText:
            if let config = block.richText {
                RichTextBlockView(config: config, context: context, actions: actions)
            }

        case .callToAction:
            if let config = block.callToAction {
                CallToActionBlockView(config: config, actions: actions)
            }

        case .faq:
            if let config = block.faq {
                FaqBlockView(config: config)
            }

        case .location:
            if let config = block.location {
                LocationBlockView(config: locationScope.locationConfig(config), actions: actions, phone: context.phone)
            }

        case .leadCapture:
            if let config = block.leadCapture {
                LeadCaptureView(config: config, context: context)
            }

        case .video:
            if let config = block.video {
                VideoBlockView(config: config, context: context)
            }

        case .stats:
            if let config = block.stats {
                StatsBlockView(config: config)
            }

        case .goal:
            if let config = block.goal {
                GoalBlockView(config: config)
            }

        case .logoStrip:
            if let config = block.logoStrip {
                LogoStripView(config: config, context: context, actions: actions)
            }

        case .featuredLeague:
            if let config = block.featuredLeague {
                FeaturedLeagueView(config: config, actions: actions)
            }

        case .challengeLeaderboard:
            if let config = block.challengeLeaderboard {
                ChallengeLeaderboardView(config: config, context: context, actions: actions)
            }

        case .challengesList:
            if let config = block.challengesList {
                ChallengesListView(config: config, context: context, actions: actions)
            }

        case .pricingTable:
            if let config = block.pricingTable {
                PricingTableView(config: config, context: context, actions: actions)
            }

        case .instagramFeed:
            if let config = block.instagramFeed {
                InstagramFeedView(config: config, context: context, actions: actions)
            }

        case .featuredSession, .featuredActivity:
            if let config = block.kind == .featuredSession ? block.featuredSession : block.featuredActivity,
               let event = config.event {
                FeaturedEventView(
                    production: event.inBusiness(timeZone: context.timeZone, currencyCode: context.currencyCode)
                        .resolvingAssets(against: context.assetBaseURL),
                    eyebrow: config.title,
                    blurb: config.blurb,
                    pinnedSession: block.kind == .featuredSession
                )
                .padding(.horizontal, SessionsSpacing.lg)
            }

        case .locationFinder:
            if let locationFinderContent {
                locationFinderContent(block)
            }

        case .highlights:
            BusinessTagGridView(
                title: L10n.string("highlights.title"),
                tags: BusinessTags.highlights(context.highlights),
                layout: block.highlights.resolvedLayout
            )

        case .amenities:
            BusinessTagGridView(
                title: L10n.string("amenities.title"),
                tags: BusinessTags.amenities(context.amenities),
                layout: block.amenities.resolvedLayout
            )

        case .locations:
            LocationsBlockView(
                locations: LocationsBlockView.shown(context.locations, scope: locationScope),
                phone: context.phone,
                actions: actions
            )

        case .unknown:
            EmptyView()
        }
    }
}

public extension HomeBlocksView where HeroAccessory == EmptyView {
    /// Convenience initializer for hosts that don't inject a personalization
    /// strip beneath the hero (e.g. swift-go's multi-business landing).
    init(
        blocks: [HomePageBlock],
        staff: [HomeStaffMember],
        activities: [HomeActivity],
        context: HomeContext,
        actions: HomeBlockActions,
        locationScope: HomeLocationScope = .none,
        @ViewBuilder scheduleContent: () -> ScheduleContent,
        @ViewBuilder showtimesContent: @escaping (HomePageBlock) -> ShowtimesContent
    ) {
        self.init(
            blocks: blocks,
            staff: staff,
            activities: activities,
            context: context,
            actions: actions,
            locationScope: locationScope,
            scheduleContent: scheduleContent,
            heroAccessory: { EmptyView() },
            showtimesContent: showtimesContent
        )
    }
}

/// A titled CTA card standing in for a native schedule/booking surface.
private struct ScheduleCtaBlock: View {
    let title: String
    let action: String
    let onTap: @MainActor () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            Text(title)
                .brandHeadingFont(SessionsTypography.sectionTitle, style: .title3, weight: .semibold)
            Button(action, action: onTap)
                .buttonStyle(.sessions(.secondary))
        }
        .padding(.horizontal, SessionsSpacing.lg)
    }
}

/// Which blocks have anything to render.
public enum HomeBlockContent {
    /// Whether a block has anything to render (web `BlockReveal hasContent`).
    /// The original kinds always render their frame; the newer ones collapse
    /// when their content is empty.
    public static func hasContent(
        _ block: HomePageBlock,
        context: HomeContext,
        locationScope: HomeLocationScope = .none
    ) -> Bool {
        switch block.kind {
        case .richText: RichTextBlockView.hasContent(block.richText)
        case .callToAction: CallToActionBlockView.hasContent(block.callToAction)
        case .faq: FaqBlockView.hasContent(block.faq)
        case .location: LocationBlockView.hasContent(block.location.map(locationScope.locationConfig))
        case .leadCapture: LeadCaptureView.hasContent(block.leadCapture, context: context)
        case .video: VideoBlockView.hasContent(block.video)
        case .stats: StatsBlockView.hasContent(block.stats)
        case .goal: GoalBlockView.hasContent(block.goal)
        case .logoStrip: LogoStripView.hasContent(block.logoStrip)
        case .featuredLeague: FeaturedLeagueView.hasContent(block.featuredLeague)
        case .challengeLeaderboard: ChallengeLeaderboardView.hasContent(block.challengeLeaderboard)
        case .challengesList: ChallengesListView.hasContent(block.challengesList)
        case .pricingTable: PricingTableView.hasContent(block.pricingTable)
        case .instagramFeed: InstagramFeedView.hasContent(block.instagramFeed)
        case .featuredSession: block.featuredSession?.event != nil
        case .featuredActivity: block.featuredActivity?.event != nil
        case .highlights: !BusinessTags.highlights(context.highlights).isEmpty
        case .amenities: !BusinessTags.amenities(context.amenities).isEmpty
        case .locations: !LocationsBlockView.shown(context.locations, scope: locationScope).isEmpty
        case .unknown: false
        case .hero, .locationFinder, .schedule, .reviews, .booking, .staffCarousel, .activityCarousel,
             .mediaCarousel, .linksGrid, .productsGrid, .showtimes:
            true
        }
    }
}
