import Foundation
import SessionsModels
import SessionsVerticals

// Decodable mirror of the `HomePageBlock` GraphQL contract
// (`protocol/core/shared.graphql`). An app's `GraphQLOperation.Data` decodes a
// `homePageBlocks { … }` selection straight into `[HomePageBlock]`.
//
// Every enum carries an `.unknown` fallback so a server that ships a new block
// kind, CTA target, or product kind never crashes an older client — the block
// (or field) is simply skipped or rendered in its neutral form.

// MARK: - Forward-compatible enum decoding

/// A `String`-backed enum that decodes an unrecognized value to a designated
/// fallback case instead of throwing, so new server values are non-breaking.
public protocol ForwardCompatibleEnum: RawRepresentable, Decodable, Sendable
where RawValue == String {
    static var unknown: Self { get }
}

public extension ForwardCompatibleEnum {
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: raw) ?? Self.unknown
    }
}

// MARK: - Block

public struct HomePageBlock: Decodable, Sendable, Identifiable, Hashable {
    public enum Kind: String, ForwardCompatibleEnum {
        case hero
        case schedule
        case reviews
        case booking
        case staffCarousel
        case activityCarousel
        case mediaCarousel
        case linksGrid
        case productsGrid
        case showtimes
        case richText
        case callToAction
        case faq
        case location
        case leadCapture
        case video
        case stats
        case logoStrip
        case featuredLeague
        case challengeLeaderboard
        case challengesList
        case pricingTable
        case instagramFeed
        case goal
        case featuredSession
        case featuredActivity
        /// A brand's location finder: its franchises' studios by country and
        /// region. Only on an organization's page; the host draws it.
        case locationFinder
        /// The business's highlights (`Business.highlights`) as tiles or
        /// compact chips (``HomePageBlock/highlights``): the content is the
        /// business's own, read from the context.
        case highlights
        /// The business's amenities (`Business.amenities`), drawn like highlights.
        case amenities
        /// Every location's card (map, address, description, hours), from
        /// `Business.locations`.
        case locations
        case unknown
    }

    public let id: ID
    public let kind: Kind
    public let visible: Bool
    public let staffIds: [ID]
    /// The locations this block shows at on per-location pages
    /// (`BusinessPublicChannel.locationPages`); empty or absent means every
    /// location. Optional so a selection that predates the field still
    /// decodes. Read through ``HomeLocationScope``.
    public let locations: [LocationRef]?
    public let hero: HeroBlockConfig?
    public let staffCarousel: CarouselBlockConfig?
    public let activityCarousel: CarouselBlockConfig?
    public let schedule: ScheduleBlockConfig?
    public let reviews: ReviewsBlockConfig?
    public let mediaCarousel: MediaCarouselBlockConfig?
    public let linksGrid: LinksGridBlockConfig?
    public let productsGrid: ProductsGridBlockConfig?
    public let richText: RichTextBlockConfig?
    public let callToAction: CallToActionBlockConfig?
    public let faq: FaqBlockConfig?
    public let location: LocationBlockConfig?
    public let leadCapture: LeadCaptureBlockConfig?
    public let video: VideoBlockConfig?
    public let stats: StatsBlockConfig?
    public let logoStrip: LogoStripBlockConfig?
    public let featuredLeague: FeaturedLeagueBlockConfig?
    public let challengeLeaderboard: ChallengeLeaderboardBlockConfig?
    public let challengesList: ChallengesListBlockConfig?
    public let pricingTable: PricingTableBlockConfig?
    public let instagramFeed: InstagramFeedBlockConfig?
    public let goal: GoalBlockConfig?
    public let featuredSession: FeaturedEventBlockConfig?
    public let featuredActivity: FeaturedEventBlockConfig?
    public let locationFinder: LocationFinderBlockConfig?
    /// A highlights block's layout; nil for other kinds (and on a selection
    /// that predates it, which draws tiles).
    public let highlights: DetailsBlockConfig?
    /// An amenities block's layout; nil for other kinds.
    public let amenities: DetailsBlockConfig?

    public init(
        id: ID,
        kind: Kind,
        visible: Bool = true,
        staffIds: [ID] = [],
        locations: [LocationRef]? = nil,
        hero: HeroBlockConfig? = nil,
        staffCarousel: CarouselBlockConfig? = nil,
        activityCarousel: CarouselBlockConfig? = nil,
        schedule: ScheduleBlockConfig? = nil,
        reviews: ReviewsBlockConfig? = nil,
        mediaCarousel: MediaCarouselBlockConfig? = nil,
        linksGrid: LinksGridBlockConfig? = nil,
        productsGrid: ProductsGridBlockConfig? = nil,
        richText: RichTextBlockConfig? = nil,
        callToAction: CallToActionBlockConfig? = nil,
        faq: FaqBlockConfig? = nil,
        location: LocationBlockConfig? = nil,
        leadCapture: LeadCaptureBlockConfig? = nil,
        video: VideoBlockConfig? = nil,
        stats: StatsBlockConfig? = nil,
        logoStrip: LogoStripBlockConfig? = nil,
        featuredLeague: FeaturedLeagueBlockConfig? = nil,
        challengeLeaderboard: ChallengeLeaderboardBlockConfig? = nil,
        challengesList: ChallengesListBlockConfig? = nil,
        pricingTable: PricingTableBlockConfig? = nil,
        instagramFeed: InstagramFeedBlockConfig? = nil,
        goal: GoalBlockConfig? = nil,
        featuredSession: FeaturedEventBlockConfig? = nil,
        featuredActivity: FeaturedEventBlockConfig? = nil,
        locationFinder: LocationFinderBlockConfig? = nil,
        highlights: DetailsBlockConfig? = nil,
        amenities: DetailsBlockConfig? = nil
    ) {
        self.id = id
        self.kind = kind
        self.visible = visible
        self.staffIds = staffIds
        self.locations = locations
        self.hero = hero
        self.staffCarousel = staffCarousel
        self.activityCarousel = activityCarousel
        self.schedule = schedule
        self.reviews = reviews
        self.mediaCarousel = mediaCarousel
        self.linksGrid = linksGrid
        self.productsGrid = productsGrid
        self.richText = richText
        self.callToAction = callToAction
        self.faq = faq
        self.location = location
        self.leadCapture = leadCapture
        self.video = video
        self.stats = stats
        self.logoStrip = logoStrip
        self.featuredLeague = featuredLeague
        self.challengeLeaderboard = challengeLeaderboard
        self.challengesList = challengesList
        self.pricingTable = pricingTable
        self.instagramFeed = instagramFeed
        self.goal = goal
        self.featuredSession = featuredSession
        self.featuredActivity = featuredActivity
        self.locationFinder = locationFinder
        self.highlights = highlights
        self.amenities = amenities
    }
}

/// A highlights or amenities block's config: only how its items are laid out
/// (the items are the business's own).
public struct DetailsBlockConfig: Decodable, Sendable, Hashable {
    /// `HomeBlockDetailsLayout`. An unknown value draws as tiles.
    public enum Layout: String, ForwardCompatibleEnum {
        /// A grid of cards, the emoji in a tinted well over the label.
        case tiles
        /// A tight wrapping row of pill chips, emoji and label on one line.
        case compact
        case unknown
    }

    public let layout: Layout

    public init(layout: Layout = .tiles) {
        self.layout = layout
    }
}

public extension DetailsBlockConfig? {
    /// The layout to draw: compact only when the block asks for it.
    var resolvedLayout: DetailsBlockConfig.Layout {
        self?.layout == .compact ? .compact : .tiles
    }
}

/// A brand page's location finder: only its heading (null: "Find a location").
public struct LocationFinderBlockConfig: Decodable, Sendable, Hashable {
    public let title: String?

    public init(title: String? = nil) {
        self.title = title
    }
}

/// A `locations { id }` selection on a block.
public struct LocationRef: Decodable, Sendable, Hashable {
    public let id: ID

    public init(id: ID) {
        self.id = id
    }
}

// MARK: - Shared media projections

public struct HomeBlockImage: Decodable, Sendable, Hashable {
    /// May be root-relative (uploaded) or absolute (static bucket); resolve
    /// against the app's asset base before loading. `id` is absent in some
    /// selections, so it's optional here.
    public let id: ID?
    public let url: String
    public let thumbhash: String?
    public let width: Int?
    public let height: Int?
    public let aspectRatio: Double?
    /// Average relative luminance (0–1) for `auto` hero text colour. Null when
    /// not sampled (e.g. local dev without CF Image Resizing).
    public let brightness: Double?

    public init(
        id: ID? = nil,
        url: String,
        thumbhash: String? = nil,
        width: Int? = nil,
        height: Int? = nil,
        aspectRatio: Double? = nil,
        brightness: Double? = nil
    ) {
        self.id = id
        self.url = url
        self.thumbhash = thumbhash
        self.width = width
        self.height = height
        self.aspectRatio = aspectRatio
        self.brightness = brightness
    }
}

public struct HomeBlockVideo: Decodable, Sendable, Hashable {
    public let id: ID?
    public let url: String
    public let contentType: String
    public let width: Int?
    public let height: Int?
    public let aspectRatio: Double?
    public let durationMs: Int?
    public let poster: HomeBlockImage?
}

// MARK: - Hero

public struct HeroBlockConfig: Decodable, Sendable, Hashable {
    public enum TextTheme: String, ForwardCompatibleEnum {
        case auto, light, dark, unknown
    }
    public enum ScrimLevel: String, ForwardCompatibleEnum {
        case none, light, medium, heavy, unknown
    }
    /// A local backdrop behind the text block, on top of the band-wide
    /// ``ScrimLevel``. Mirrors the web `HeroTextBackdrop`.
    public enum TextBackdrop: String, ForwardCompatibleEnum {
        case none, wash, panel, unknown
    }
    public enum BackgroundKind: String, ForwardCompatibleEnum {
        case gradient, image, video, unknown
    }
    public enum AlignX: String, ForwardCompatibleEnum {
        case leading = "left", center, trailing = "right", unknown
    }
    public enum AlignY: String, ForwardCompatibleEnum {
        case top, middle, bottom, unknown
    }

    public struct Background: Decodable, Sendable, Hashable {
        public let kind: BackgroundKind
        public let image: HomeBlockImage?
        public let video: HomeBlockVideo?
    }

    public struct Align: Decodable, Sendable, Hashable {
        public let x: AlignX
        public let y: AlignY
    }

    public let background: Background
    public let textTheme: TextTheme
    public let scrim: ScrimLevel
    /// Optional so a selection that predates the field (or an older cached
    /// payload) still decodes; ``resolvedTextBackdrop`` applies the same
    /// media-only default as the web renderer.
    public let textBackdrop: TextBackdrop?
    public let align: Align
    public let headline: String?
    public let subheadline: String?
    public let ctas: [HeroCta]
}

public struct HeroCta: Decodable, Sendable, Hashable, Identifiable {
    public enum Variant: String, ForwardCompatibleEnum {
        case primary, secondary, unknown
    }
    public enum TargetKind: String, ForwardCompatibleEnum {
        case schedule, scheduleToday, products, signUp, url, activity, block, unknown
    }

    public let label: String
    public let variant: Variant
    public let targetKind: TargetKind
    /// For `url` targets: the external href. For `activity` targets: the
    /// Activity (Global) ID to filter the schedule to. For `block` targets:
    /// the target `HomePageBlock.id` on the same page. Null otherwise.
    public let targetValue: String?

    // CTAs have no server id; a stable identity for `ForEach` is derived from
    // its contents (labels are operator-authored and effectively unique).
    public var id: String { "\(label)-\(targetKind.rawValue)-\(targetValue ?? "")" }
}

// MARK: - Carousels (staff / activity)

public struct CarouselBlockConfig: Decodable, Sendable, Hashable {
    public let title: String?
    public let items: [CarouselItem]
    /// Cards visible at once; null = responsive default.
    public let columns: Int?
}

public struct CarouselItem: Decodable, Sendable, Hashable, Identifiable {
    /// A `StaffMember` (staff carousel) or `Activity` (activity carousel) id.
    public let id: ID
    /// Optional copy override; falls back to the record's bio/description.
    public let blurb: String?
}

// MARK: - Schedule / reviews

public struct ScheduleBlockConfig: Decodable, Sendable, Hashable {
    public enum View: String, ForwardCompatibleEnum {
        case day = "DAY", week = "WEEK", month = "MONTH", unknown
    }
    public let defaultView: View?
}

public struct ReviewsBlockConfig: Decodable, Sendable, Hashable {
    public let title: String?
    public let maxCount: Int?
}

// MARK: - Media carousel

public struct MediaCarouselBlockConfig: Decodable, Sendable, Hashable {
    public let title: String?
    public let items: [MediaCarouselItem]
}

public struct MediaCarouselItem: Decodable, Sendable, Hashable, Identifiable {
    public let image: HomeBlockImage?
    public let heading: String?
    public let subheading: String?

    /// Stable identity for `ForEach`: the image URL (operator images are
    /// distinct) with a caption tiebreaker, so reordering never reuses a cell.
    public var id: String { "\(image?.url ?? "no-image")|\(heading ?? "")" }
}

// MARK: - Links grid

public struct LinksGridBlockConfig: Decodable, Sendable, Hashable {
    public let title: String?
    public let items: [LinkGridItem]
    /// Also surface the business's social links as tiles.
    public let showSocialLinks: Bool
}

public struct LinkGridItem: Decodable, Sendable, Hashable, Identifiable {
    public let icon: HomeBlockImage?
    public let heading: String
    public let subheading: String?
    public let url: String

    public var id: String { "\(url)|\(heading)" }
}

// MARK: - Products grid

public struct ProductsGridBlockConfig: Decodable, Sendable, Hashable {
    /// How each product kind's section is headed (SDL `ProductsGridHeadingStyle`).
    public enum HeadingStyle: String, ForwardCompatibleEnum {
        case standard, display, unknown
    }

    public let title: String?
    /// Nil on a selection that predates it; anything but `display` draws the
    /// standard heading.
    public var headingStyle: HeadingStyle? = nil
    public let items: [ProductsGridItem]
    /// Every intro offer, including those `items` leaves out for a buyer who
    /// has bought here before; nil on a server that predates it.
    public var introOffers: [ProductsGridItem]? = nil
    /// Photos for the shop's section headings, in section order; nil on a
    /// selection that predates it. Fewer than the sections shown → plain
    /// headings for all of them.
    public var sectionImages: [HomeBlockImage]? = nil
}

public struct ProductsGridItem: Decodable, Sendable, Hashable, Identifiable {
    public enum Kind: String, ForwardCompatibleEnum {
        case pass, membership, giftCard, physicalProduct, unknown
    }

    public let id: ID
    public let name: String
    public let kind: Kind
    /// Price in cents (in the business's currency).
    public let priceCents: Int
    /// The viewer's price after any rule; nil on a selection that predates it.
    public var effectivePriceCents: Int? = nil
    public var introOffer: Bool? = nil
    /// A pass's total or a membership's per-cycle allowance; nil = unlimited.
    public var sessionCount: Int? = nil
    public var billingCycle: HomeBillingCycle? = nil
    /// A membership's minimum commitment in billing intervals; nil = none.
    public var minimumBillingIntervals: Int? = nil
    /// How long a pass or membership stays usable; nil = never expires.
    public var expiration: HomeProductExpiration? = nil
    public var soldOut: Bool? = nil
    /// The product's featured photo.
    public var featuredImage: HomeBlockImage? = nil
}

/// `ProductExpiration`: usable for a while after purchase, or until a date —
/// the same type the price board and the booking sheet word as "Use within …".
public typealias HomeProductExpiration = ProductExpiration
