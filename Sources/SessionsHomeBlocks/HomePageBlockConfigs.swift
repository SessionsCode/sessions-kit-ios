import Foundation
import SessionsModels
import SessionsVerticals

// Decodable mirrors of the newer `HomePageBlock` configs in
// `protocol/core/shared.graphql` (rich text, banner, FAQ, location, lead
// capture, video, stats, logo strip, featured league, challenge leaderboard,
// challenges list, pricing table, Instagram feed, featured event). Only the fields a renderer
// reads are mirrored; the `*Translations` lists are editor-only.

// MARK: - Rich text

public struct RichTextBlockConfig: Decodable, Sendable, Hashable {
    public enum ImageSide: String, ForwardCompatibleEnum {
        case start, end, unknown
    }

    public let title: String?
    /// Markdown body; null (or empty) renders nothing.
    public let body: String?
    public let image: HomeBlockImage?
    public let imageSide: ImageSide
    public let cta: HeroCta?
}

// MARK: - Call to action banner

public struct CallToActionBlockConfig: Decodable, Sendable, Hashable {
    /// Banner headline; null (or empty) renders nothing.
    public let heading: String?
    public let body: String?
    public let cta: HeroCta?
    /// Live countdown target; hidden once passed.
    public let countdownTo: DateTime?
}

// MARK: - FAQ

public struct FaqBlockConfig: Decodable, Sendable, Hashable {
    public let title: String?
    public let items: [FaqItem]
}

public struct FaqItem: Decodable, Sendable, Hashable {
    public let question: String
    /// Markdown answer.
    public let answer: String
}

// MARK: - Location

public struct LocationBlockConfig: Decodable, Sendable, Hashable {
    public let title: String?
    public let location: HomeBlockLocation?
    /// Custom description shown in place of the location's own.
    public let blurb: String?
    public let showMap: Bool
    /// Whether the operator chose this block's location. False when it shows
    /// the primary by default, and then a location's page shows that location
    /// instead. Nil (a selection that predates the field) keeps the block's
    /// own location, as before.
    public var pinned: Bool? = nil

    /// The block on the page for `current` (nil: the business-wide page): a
    /// block left on the primary follows the page's location, as the web's
    /// `followCurrentLocation`; one the operator pointed somewhere keeps it.
    func following(_ current: HomeBlockLocation?) -> LocationBlockConfig {
        guard let current, pinned == false else { return self }
        return LocationBlockConfig(title: title, location: current, blurb: blurb, showMap: showMap, pinned: pinned)
    }
}

public struct HomeBlockLocation: Decodable, Sendable, Hashable {
    public let id: ID
    public let name: String
    public let address: String
    public let latitude: Double?
    public let longitude: Double?
    public let description: String?
    public let hours: [WeeklyHoursDay]?

    public init(
        id: ID,
        name: String,
        address: String,
        latitude: Double? = nil,
        longitude: Double? = nil,
        description: String? = nil,
        hours: [WeeklyHoursDay]? = nil
    ) {
        self.id = id
        self.name = name
        self.address = address
        self.latitude = latitude
        self.longitude = longitude
        self.description = description
        self.hours = hours
    }
}

public struct WeeklyHoursDay: Decodable, Sendable, Hashable {
    public enum Day: String, ForwardCompatibleEnum {
        case monday, tuesday, wednesday, thursday, friday, saturday, sunday, unknown
    }

    public struct Range: Decodable, Sendable, Hashable {
        /// `"HH:mm"`, 24-hour.
        public let open: String
        public let close: String

        public init(open: String, close: String) {
            self.open = open
            self.close = close
        }
    }

    public let day: Day
    public let ranges: [Range]

    public init(day: Day, ranges: [Range]) {
        self.day = day
        self.ranges = ranges
    }
}

// MARK: - Lead capture

public struct LeadCaptureBlockConfig: Decodable, Sendable, Hashable {
    public let title: String?
    public let body: String?
    public let buttonLabel: String?
    public let successMessage: String?
}

// MARK: - Video

public struct VideoBlockConfig: Decodable, Sendable, Hashable {
    public let title: String?
    /// An uploaded clip; mutually exclusive with `embedUrl`.
    public let video: HomeBlockVideo?
    /// Canonical YouTube (nocookie) / Vimeo player URL.
    public let embedUrl: String?
    public let caption: String?
}

// MARK: - Stats

public struct StatsBlockConfig: Decodable, Sendable, Hashable {
    public let title: String?
    public let items: [StatsItem]
}

public struct StatsItem: Decodable, Sendable, Hashable {
    public let value: String
    public let label: String
}

// MARK: - Goal

/// Live progress toward a headcount target ("42 of 60 riders"). The
/// server sends only the count and the target, never who signed up.
public struct GoalBlockConfig: Decodable, Sendable, Hashable {
    public let heading: String?
    public let subheading: String?
    public let target: Int
    public let current: Int
    /// What is counted ("riders"); nil reads the default "booked".
    public let unitLabel: String?
    public let showPercent: Bool

    public init(
        heading: String? = nil,
        subheading: String? = nil,
        target: Int,
        current: Int,
        unitLabel: String? = nil,
        showPercent: Bool = true
    ) {
        self.heading = heading
        self.subheading = subheading
        self.target = target
        self.current = current
        self.unitLabel = unitLabel
        self.showPercent = showPercent
    }
}

// MARK: - Logo strip

public struct LogoStripBlockConfig: Decodable, Sendable, Hashable {
    public let title: String?
    public let items: [LogoStripItem]
}

public struct LogoStripItem: Decodable, Sendable, Hashable {
    public let image: HomeBlockImage?
    /// Destination; null renders a plain logo.
    public let url: String?
    /// Accessible name for the logo.
    public let label: String?
}

// MARK: - Instagram feed

public struct InstagramFeedBlockConfig: Decodable, Sendable, Hashable {
    public enum Layout: String, ForwardCompatibleEnum {
        case grid, row, unknown
    }

    public let title: String?
    public let layout: Layout
    /// Connected account's username; null when none is connected.
    public let username: String?
    public let items: [InstagramFeedItem]
}

public struct InstagramFeedItem: Decodable, Sendable, Hashable, Identifiable {
    public let image: HomeBlockImage
    public let permalink: String
    public let caption: String?

    public var id: String { permalink }
}

// MARK: - Featured league

public struct FeaturedLeagueBlockConfig: Decodable, Sendable, Hashable {
    public let title: String?
    public let league: HomeBlockLeague?
    /// Custom pitch shown in place of the league's own description.
    public let blurb: String?
    public let showStandings: Bool
}

public struct HomeBlockLeague: Decodable, Sendable, Hashable {
    public let id: ID
    public let name: String
    public let description: String?
    public let startDate: DateTime?
    public let endDate: DateTime?
    public let registrationOpen: Bool
    public let registrationClosesAt: DateTime?
    public let spotsRemaining: Int?
    public let standings: [HomeBlockLeagueStanding]
}

/// One teaser row, ranked as the server sends them.
public struct HomeBlockLeagueStanding: Decodable, Sendable, Hashable {
    public let teamName: String
    /// The shared place: teams the tiebreakers can't separate read "6, 6".
    public let rank: Int
    public let wins: Int
    public let losses: Int
    public let draws: Int
    public let played: Int
    public let points: Int
}

// MARK: - Featured event

/// The `featuredSession` and `featuredActivity` blocks: one event pinned to
/// the page. For a session, `event.showtimes` holds just it; for an activity,
/// its next showtimes, with `upcomingShowtimeCount` saying how many in all.
public struct FeaturedEventBlockConfig: Decodable, Sendable, Hashable {
    /// Small eyebrow over the event's name; nil shows none.
    public let title: String?
    /// Custom pitch in place of the event's synopsis.
    public let blurb: String?
    public let sessionId: ID?
    public let activityId: ID?
    /// The event; nil (never chosen, gone, private or started) renders nothing.
    public let event: Production?

    public init(title: String? = nil, blurb: String? = nil, sessionId: ID? = nil, activityId: ID? = nil, event: Production? = nil) {
        self.title = title
        self.blurb = blurb
        self.sessionId = sessionId
        self.activityId = activityId
        self.event = event
    }
}

// MARK: - Challenges

/// A challenge's colour pair — `oklch(L C H)` or `#rrggbb` strings.
public struct HomeChallengeColors: Decodable, Sendable, Hashable {
    public let accentColor: String
    public let secondaryColor: String?
}

public struct ChallengeLeaderboardBlockConfig: Decodable, Sendable, Hashable {
    public let title: String?
    public let challenge: HomeBlockChallenge?
    public let maxCount: Int?
}

public struct HomeBlockChallenge: Decodable, Sendable, Hashable {
    public let id: ID
    public let name: String
    public let description: String?
    public let startAt: DateTime
    public let endAt: DateTime
    public let sessionCount: Int
    public let registrationCount: Int
    public let accentColor: String?
    public let secondaryColor: String?
    public let coverImage: HomeBlockImage?
    public let entries: [HomeBlockChallengeEntry]
}

public struct HomeBlockChallengeEntry: Decodable, Sendable, Hashable {
    public let rank: Int
    public let displayName: String
    public let completedSessionCount: Int
    public let completed: Bool
    /// An alias board's un-aliased row; render the localized label.
    public let anonymous: Bool
    /// Optional so a selection that leaves it out still decodes.
    public let isViewer: Bool?
}

public struct ChallengesListBlockConfig: Decodable, Sendable, Hashable {
    public let title: String?
    public let maxCount: Int?
    public let items: [HomeBlockChallengeSummary]
}

public struct HomeBlockChallengeSummary: Decodable, Sendable, Hashable, Identifiable {
    public let id: ID
    public let name: String
    public let description: String?
    public let startAt: DateTime
    public let endAt: DateTime
    public let sessionCount: Int
    public let registrationCount: Int
    public let accentColor: String?
    public let secondaryColor: String?
    public let coverImage: HomeBlockImage?
}

// MARK: - Pricing table

public struct PricingTableBlockConfig: Decodable, Sendable, Hashable {
    public let title: String?
    public let columns: [PricingTableColumn]
    public let features: [PricingTableFeature]
}

/// A membership's billing cadence (`BillingCycle`).
public struct HomeBillingCycle: Decodable, Sendable, Hashable {
    public enum Interval: String, ForwardCompatibleEnum {
        case weeks, months, years, unknown
    }

    public let interval: Interval
    public let count: Int
}

public struct PricingTableColumn: Decodable, Sendable, Hashable, Identifiable {
    public enum Kind: String, ForwardCompatibleEnum {
        case pass, membership, unknown
    }

    public let id: ID
    public let name: String
    public let kind: Kind
    /// List price in cents.
    public let priceCents: Int
    /// Price after any rule that applies to the viewer.
    public let effectivePriceCents: Int
    public let introOffer: Bool
    /// A pass's total or a membership's per-cycle allowance; null = unlimited.
    public let sessionCount: Int?
    public let billingCycle: HomeBillingCycle?
    /// How long a pass stays usable once bought ("Use within 30 days"); nil
    /// when it never expires, for a membership, and from a server that
    /// predates it. An unlimited pass always has one.
    public var expiration: ProductExpiration? = nil
    public let highlight: Bool
    public let blurb: String?
}

public struct PricingTableFeature: Decodable, Sendable, Hashable {
    public let label: String
    /// Aligned by index with the block's `columns`.
    public let cells: [PricingTableCell]
}

public struct PricingTableCell: Decodable, Sendable, Hashable {
    public let included: Bool
    public let text: String?
}

// MARK: - Visitor-facing email marketing context

/// `business.emailMarketing` — whether the lead-capture block can record a
/// subscription, and the descriptor woven into its consent disclosure.
public struct HomeEmailMarketing: Sendable, Hashable {
    public let collecting: Bool
    public let descriptor: String?

    public init(collecting: Bool, descriptor: String? = nil) {
        self.collecting = collecting
        self.descriptor = descriptor
    }
}
