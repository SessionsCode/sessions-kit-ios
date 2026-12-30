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
    /// The opening hero's control (Go's favourite heart, as the web's hero
    /// carries it): beside a profile header's mark, else on the cover's
    /// top-trailing corner.
    private var heroCornerContent: ((HeroCornerPlacement) -> AnyView)? = nil
    /// How a `locationFinder` block draws: the brand page's own picker.
    private var locationFinderContent: ((HomePageBlock) -> AnyView)? = nil
    /// The business's mark and name, drawn large on the opening cover.
    private var identity: HeroIdentity? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Staggers blocks that scroll into view together (``HomeBlockRiseIn``).
    @State private var revealClock = HomeBlockRevealClock()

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

    /// Puts `content` on the page's opening hero where the web's hero
    /// carries the favourite heart: on a profile header, beside the mark
    /// after its status tag (`.profileHeader`); else at the cover's
    /// top-trailing corner, just under the bar (`.cover(darkText:)`, so the
    /// control can take the hero's own foreground).
    public func heroCorner<Content: View>(@ViewBuilder _ content: @escaping (_ placement: HeroCornerPlacement) -> Content) -> Self {
        var copy = self
        copy.heroCornerContent = { AnyView(content($0)) }
        return copy
    }

    /// Puts the business's mark and name on the page's opening cover, large,
    /// above its headline — the page's own header — and sets `collapsed`
    /// while the name sits under the navigation bar, so the host can bring
    /// ``BusinessBrandTitle`` into the bar only then
    /// (``SwiftUI/View/businessBarTitleReveal(_:)``). The cover also takes
    /// its scroll effects with it: it stretches when the page is pulled
    /// down, and drifts, softens and fades as it scrolls away.
    ///
    /// `barInset` is the status bar and navigation bar's height — the
    /// page's top safe area, which the host reads before its scroll view
    /// ignores it so the cover can run up under the bars.
    public func heroIdentity(
        iconURL: URL?,
        thumbHash: String? = nil,
        barInset: CGFloat,
        collapsed: Binding<Bool>
    ) -> Self {
        var copy = self
        copy.identity = HeroIdentity(
            iconURL: iconURL,
            thumbHash: thumbHash,
            barInset: barInset,
            collapsed: collapsed
        )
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
                        // Every block after the cover rises into place once,
                        // as it comes up from the foot of the screen.
                        .modifier(HomeBlockRiseIn(enabled: block.kind != .hero, clock: revealClock))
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
            // The header as it drew, for the next open's skeleton.
            .task(id: savedPreview) {
                if let savedPreview, let handle = context.businessHandle, !handle.isEmpty {
                    BusinessPagePreviewStore.save(savedPreview, handle: handle)
                }
            }
        }
    }

    /// What the page's profile header shows, once it has one.
    private var savedPreview: BusinessPagePreview? {
        guard let identity else { return nil }
        return .page(blocks: renderedBlocks, context: heroContext, iconURL: identity.iconURL, iconThumbHash: identity.thumbHash)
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
    /// A `scheduleToday` CTA scrolls to the page's own schedule surface too,
    /// and a `products` CTA to the page's price board, as the web's do; each
    /// falls through to the host's page only when this one has none.
    private func resolvedActions(_ proxy: ScrollViewProxy) -> HomeBlockActions {
        var resolved = actions
        let hostCta = actions.onCta
        let reduceMotion = reduceMotion
        let scheduleBlock = scheduleTodayBlockID
        let productsBlock = renderedBlocks.first { $0.kind == .productsGrid }?.id.rawValue
        resolved.onCta = { cta in
            let target: String?
            switch cta.targetKind {
            case .block: target = cta.targetValue
            case .scheduleToday where scheduleBlock != nil: target = scheduleBlock
            case .products where productsBlock != nil: target = productsBlock
            default: return hostCta(cta)
            }
            guard let target else { return }
            withAnimation(reduceMotion ? nil : .default) {
                proxy.scrollTo(ID(target), anchor: .top)
            }
        }
        return resolved
    }

    /// The first schedule surface on the page (the web's
    /// `scheduleTodayBlockId`): a schedule, booking or showtimes block.
    private var scheduleTodayBlockID: String? {
        renderedBlocks.first { [.schedule, .booking, .showtimes].contains($0.kind) }?.id.rawValue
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
                corner: block.id == renderedBlocks.first?.id ? heroCornerContent : nil,
                identity: block.id == renderedBlocks.first?.id ? identity : nil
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
                    production: event.inBusiness(timeZone: .autoupdatingCurrent, currencyCode: context.currencyCode)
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

/// The business's mark and name for the opening cover, and the host's flag
/// for whether they've scrolled under the bar.
struct HeroIdentity {
    let iconURL: URL?
    let thumbHash: String?
    /// The status bar and navigation bar's height over the cover.
    let barInset: CGFloat
    let collapsed: Binding<Bool>
}

/// The home page's scroll reveal, the same on web (`HomeBlockScrollReveal`)
/// and Android (`Modifier.homeBlockRiseIn`): a block below the fold when the
/// page opens waits, hidden, until its top edge comes up over the foot of the
/// screen, then fades and rises ``rise`` points into place over
/// ``duration`` on an ease-out — once. Blocks on screen when the page opens
/// never animate, and a revealed block never animates again, not on
/// scrolling back and not when its data reloads.
///
/// Time-based, not scrubbed by the scroll offset: the geometry read only
/// flips a `Bool` (so the body is invalidated twice per block, not every
/// scroll frame), and the motion is `opacity` + `offset`, which never move
/// layout. Reduce Motion keeps a short fade and drops the rise.
private struct HomeBlockRiseIn: ViewModifier {
    let enabled: Bool
    let clock: HomeBlockRevealClock

    /// Web 14px, Android 14dp.
    nonisolated static let rise: CGFloat = 14
    /// Web and Android 360 ms.
    static let duration: Double = 0.36
    /// `--qui-motion-ease-out`, cubic-bezier(0.22, 1, 0.36, 1).
    static let easeOut = Animation.timingCurve(0.22, 1, 0.36, 1, duration: duration)

    private enum Phase { case undecided, waiting, shown }
    @State private var phase = Phase.undecided
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// SwiftUI leaves a view at zero opacity out of the accessibility tree,
    /// so a waiting block would end VoiceOver's swipe through the page at the
    /// last block on screen. Under VoiceOver every block shows as is.
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled

    func body(content: Content) -> some View {
        if enabled {
            let hidden = phase == .waiting && !voiceOverEnabled
            content
                .opacity(hidden ? 0 : 1)
                .offset(y: hidden && !reduceMotion ? Self.rise : 0)
                .onGeometryChange(for: Bool.self) { proxy in
                    // Whether the block's top edge is above the screen's foot.
                    let top = proxy.frame(in: .scrollView(axis: .vertical)).minY
                    let viewport = proxy.bounds(of: .scrollView(axis: .vertical))?.height ?? .infinity
                    return top < viewport
                } action: { inView in
                    switch phase {
                    case .undecided:
                        // The first reading: on screen as the page opens
                        // shows as is; below the fold waits.
                        phase = inView ? .shown : .waiting
                    case .waiting where inView:
                        let animation = reduceMotion
                            ? SessionsMotion.animation(Self.easeOut, reduceMotion: true)
                            : Self.easeOut.delay(clock.nextDelay())
                        withAnimation(animation) { phase = .shown }
                    default:
                        break
                    }
                }
        } else {
            content
        }
    }
}

/// Spaces out blocks that come into view in the same moment (a fling, a jump
/// to a block): 50 ms apart, at most three steps, as on web and Android.
@MainActor
final class HomeBlockRevealClock {
    private var batchStart = Date.distantPast
    private var index = 0

    func nextDelay() -> Double {
        let now = Date()
        if now.timeIntervalSince(batchStart) > 0.032 {
            batchStart = now
            index = 0
        } else {
            index += 1
        }
        return Double(min(index, 3)) * 0.05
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
