import Foundation
import SessionsDesignSystem
import SessionsModels
import SessionsVerticals

// Live records + business context the host app hands to `HomeBlocksView`
// alongside the decoded `[HomePageBlock]`. Carousels reference staff/activities
// by id and read the card's image/name/blurb from these records (matching the
// web page, which resolves cards live rather than snapshotting into the block).

/// A staff member referenced by a `staffCarousel`.
public struct HomeStaffMember: Sendable, Hashable, Identifiable {
    public let id: ID
    public let name: String
    public let pronouns: String?
    public let bio: String?
    public let imageURL: String?
    public let imageThumbhash: String?
    public let socialLinks: [SocialLink]

    public init(
        id: ID,
        name: String,
        pronouns: String? = nil,
        bio: String? = nil,
        imageURL: String? = nil,
        imageThumbhash: String? = nil,
        socialLinks: [SocialLink] = []
    ) {
        self.id = id
        self.name = name
        self.pronouns = pronouns
        self.bio = bio
        self.imageURL = imageURL
        self.imageThumbhash = imageThumbhash
        self.socialLinks = socialLinks
    }
}

/// An activity referenced by an `activityCarousel`.
public struct HomeActivity: Sendable, Hashable, Identifiable {
    public let id: ID
    public let name: String
    public let description: String?
    public let coverImageURL: String?
    public let coverImageThumbhash: String?

    public init(
        id: ID,
        name: String,
        description: String? = nil,
        coverImageURL: String? = nil,
        coverImageThumbhash: String? = nil
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.coverImageURL = coverImageURL
        self.coverImageThumbhash = coverImageThumbhash
    }
}

/// A single review card for the `reviews` block.
public struct HomeReview: Sendable, Hashable, Identifiable {
    public let id: ID
    public let authorName: String
    public let rating: Int
    public let body: String?

    public init(id: ID, authorName: String, rating: Int, body: String? = nil) {
        self.id = id
        self.authorName = authorName
        self.rating = rating
        self.body = body
    }
}

/// Default section titles / action labels for the blocks. The host app owns
/// its `.xcstrings` catalog, so it passes localized strings in; the English
/// defaults keep SwiftUI previews and tests readable.
public struct HomeBlockStrings: Sendable, Hashable {
    public var staffTitle: String
    public var activitiesTitle: String
    public var mediaTitle: String
    public var linksTitle: String
    public var productsTitle: String
    public var reviewsTitle: String
    public var scheduleTitle: String
    public var scheduleAction: String
    public var productsAction: String

    public init(
        staffTitle: String = "Meet the team",
        activitiesTitle: String = "Programs",
        mediaTitle: String = "Gallery",
        linksTitle: String = "Stay in the loop",
        productsTitle: String = "Shop",
        reviewsTitle: String = "Reviews",
        scheduleTitle: String = "Schedule",
        scheduleAction: String = "View schedule",
        productsAction: String = "View all"
    ) {
        self.staffTitle = staffTitle
        self.activitiesTitle = activitiesTitle
        self.mediaTitle = mediaTitle
        self.linksTitle = linksTitle
        self.productsTitle = productsTitle
        self.reviewsTitle = reviewsTitle
        self.scheduleTitle = scheduleTitle
        self.scheduleAction = scheduleAction
        self.productsAction = productsAction
    }
}

/// Business-level context needed to render the blocks: fallback text, socials,
/// currency, and the base URL used to resolve root-relative asset paths.
public struct HomeContext: Sendable, Hashable {
    public let businessName: String
    /// The hero's place line when it has no subheadline of its own. On a
    /// per-location page `HomeBlocksView` swaps in the chosen location's name.
    public var primaryLocationName: String?
    public let socialLinks: [SocialLink]
    public let currencyCode: String
    public let reviews: [HomeReview]
    public let strings: HomeBlockStrings
    /// Root origin (e.g. `https://go.sessions.website`) used to resolve
    /// root-relative image/video URLs to absolute ones.
    public let assetBaseURL: URL
    /// `business.emailMarketing`; the lead-capture block renders only while
    /// `collecting` is on. Nil hides it.
    public let emailMarketing: HomeEmailMarketing?
    /// `services.botChallenge.siteKey` — the challenge a signed-out visitor
    /// passes before the lead-capture block subscribes them. Nil = none armed.
    public let botChallengeSiteKey: String?
    /// The business's handle. Business-scoped mutations (the lead-capture
    /// subscribe) go to its `/@handle/api/graphql`, where the server pins the
    /// business; nil sends them to the host's root client.
    public let businessHandle: String?
    /// The business's zone, which a pass's or membership's validity is read
    /// in (a policy on its clock). Event and session times read in the
    /// device's own zone instead (#4086).
    public let timeZone: TimeZone
    /// The business's customer phone number, offered on its location card.
    public let phone: String?
    /// `Business.highlights`, the wire values the `highlights` block draws.
    public let highlights: [String]
    /// `Business.amenities`, the wire values the `amenities` block draws.
    public let amenities: [String]
    /// `Business.locations`, in the server's order, for the `locations` block.
    public let locations: [HomeBlockLocation]
    /// `Business.taxAddedAtCheckout`: the products block's prices read
    /// "+ tax" when checkout adds it.
    public var taxAddedAtCheckout = false
    /// `Business.kind` is `showcase`: an example business, where nothing is
    /// charged. The profile header says so in an "Example" tag beside the mark.
    public var isDemo = false
    /// `Business.kind` is `sample`: a business built to hand to its owner.
    /// Only its own team (and internal staff) read it as one, so only they see
    /// the header's "Sample" tag.
    public var isSample = false
    /// `Business.channels.public.privacy` is `private`: only its team (and,
    /// when it lets them in, the players on its rosters) can open it, so
    /// everyone who sees the header's "Private" tag is someone it admits.
    public var isPrivate = false
    /// `Business.stripe.paymentsMode` is `test`: the header's "Test mode"
    /// tag, unless the business is a demo (which is always in test mode).
    /// Everyone sees it, as everyone sees "Demo": a customer sent a test-mode
    /// link has to know that what they book isn't real.
    public var isTestMode = false
    /// The viewer is on the business's team: its Test mode sheet adds how to
    /// go live, which only the team can act on.
    public var viewerIsOnTeam = false
    /// What happens to the business's test bookings, from
    /// `BusinessStripe.testRecordClearing`, which its Test mode sheet says.
    public var testModeClearing: TestModeClearing = .kept

    /// The profile header's tag beside the mark, which explains itself in a
    /// sheet. The web's `HeroHelpTag`.
    public var statusTag: HomeStatusTag? {
        HomeStatusTag(isDemo: isDemo, isSample: isSample, isPrivate: isPrivate, isTestMode: isTestMode)
    }

    public init(
        businessName: String,
        primaryLocationName: String? = nil,
        socialLinks: [SocialLink] = [],
        currencyCode: String = "USD",
        reviews: [HomeReview] = [],
        strings: HomeBlockStrings = HomeBlockStrings(),
        assetBaseURL: URL,
        emailMarketing: HomeEmailMarketing? = nil,
        botChallengeSiteKey: String? = nil,
        businessHandle: String? = nil,
        timeZone: TimeZone = .current,
        phone: String? = nil,
        highlights: [String] = [],
        amenities: [String] = [],
        locations: [HomeBlockLocation] = []
    ) {
        self.phone = phone
        self.highlights = highlights
        self.amenities = amenities
        self.locations = locations
        self.businessName = businessName
        self.primaryLocationName = primaryLocationName
        self.socialLinks = socialLinks
        self.currencyCode = currencyCode
        self.reviews = reviews
        self.strings = strings
        self.assetBaseURL = assetBaseURL
        self.emailMarketing = emailMarketing
        self.botChallengeSiteKey = botChallengeSiteKey
        self.businessHandle = businessHandle
        self.timeZone = timeZone
    }
}

/// What happens to the test bookings at a business in test mode, which its
/// Test mode sheet says: `BusinessStripe.testRecordClearing`, the rule the
/// `testMode.clear` job follows. The web's `testModeClearingOf`.
public enum TestModeClearing: Sendable, Hashable {
    /// An agent sandbox or end-to-end fixture, deleted whole a day or two
    /// after it was made.
    case deleted
    /// Nothing clears them: a sample, or a business that has never started
    /// payments setup (it may only run free classes, for real).
    case kept
    /// A customer's own business that has started payments setup: test
    /// bookings, sign-ups and purchases are cleared a week after they're made.
    case cleared

    /// The Test mode sheet's line saying it, led by its symbol.
    var point: (symbol: String, text: String) {
        switch self {
        case .deleted: ("trash", L10n.string("statusTag.testMode.throwaway"))
        case .kept: ("clock", L10n.string("statusTag.testMode.kept"))
        case .cleared: ("clock", L10n.string("statusTag.testMode.cleared"))
        }
    }

    /// From `BusinessStripe.testRecordClearing` as the wire sends it. An
    /// answer without it says the records stay, which the job never breaks.
    public init(testRecordClearing: String?) {
        switch testRecordClearing {
        case "deleted": self = .deleted
        case "cleared": self = .cleared
        default: self = .kept
        }
    }
}

/// The profile header's self-explaining tag: an example business, a sample
/// (shown to its own team), a private business, or one whose payments are in
/// test mode. The most telling wins, as the web's top bar orders them: an
/// example (always in test mode, and "Example" says more), then a sample,
/// then Private (whose sheet adds that payments are in test mode too); none,
/// no tag.
public enum HomeStatusTag: Sendable, Hashable {
    case demo
    case sample
    /// `private` is a keyword.
    case privateBusiness
    case testMode

    public init?(isDemo: Bool, isSample: Bool = false, isPrivate: Bool = false, isTestMode: Bool) {
        if isDemo {
            self = .demo
        } else if isSample {
            self = .sample
        } else if isPrivate {
            self = .privateBusiness
        } else if isTestMode {
            self = .testMode
        } else {
            return nil
        }
    }

    /// `Business.kind` as the wire sends it: a demo is a `showcase`.
    public static func isDemo(kind: String?) -> Bool { kind == "showcase" }

    /// `Business.kind` as the wire sends it: a sample is a `sample` (read as
    /// `standard` by anyone outside its team).
    public static func isSample(kind: String?) -> Bool { kind == "sample" }

    /// `BusinessPublicChannel.privacy` as the wire sends it.
    public static func isPrivate(privacy: String?) -> Bool { privacy == "private" }

    /// The tag's mark, leading its word: an eye for an example ("look
    /// around"), a key for a sample (handed to its owner), the eye closed for
    /// a private business, and checkout's flask for test mode.
    var symbol: String {
        switch self {
        case .demo: "eye"
        case .sample: "key"
        case .privateBusiness: "eye.slash"
        case .testMode: "flask"
        }
    }

    /// `BusinessStripe.paymentsMode` as the wire sends it.
    public static func isTestMode(paymentsMode: String?) -> Bool { paymentsMode == "test" }

    /// The sheet's picture, from the shared spot illustration set.
    var illustration: ConfirmIllustrationKind {
        switch self {
        case .demo: .demo
        case .sample: .sample
        case .privateBusiness: .privateBusiness
        case .testMode: .testMode
        }
    }

    /// The sheet's points, each led by its symbol, as the web lists them. The
    /// middle one says what happens to test bookings: deleted with a throwaway
    /// test business, cleared after a week, or kept until cancelled.
    func points(clearing: TestModeClearing, viewerIsOnTeam: Bool = false, isTestMode: Bool = false) -> [(symbol: String, text: String)] {
        switch self {
        case .demo:
            [
                ("ticket", L10n.string("statusTag.demo.free")),
                ("clock", L10n.string("statusTag.demo.cleared")),
                ("person", L10n.string("statusTag.demo.account")),
            ]
        case .sample:
            [
                ("person.2", L10n.string("statusTag.sample.team")),
                ("gearshape", L10n.string("statusTag.sample.change")),
                ("key", L10n.string("statusTag.sample.keys")),
            ]
        case .privateBusiness:
            [
                ("magnifyingglass", L10n.string("statusTag.private.hidden")),
            ]
                // Usually still rehearsing, payments too: its one tag says so.
                + (isTestMode ? [("flask", L10n.string("statusTag.private.testMode"))] : [])
                + (viewerIsOnTeam ? [("gearshape", L10n.string("statusTag.private.goPublic"))] : [])
                // Its one tag hides Test mode's, so it carries how to go live too.
                + (viewerIsOnTeam && isTestMode ? [("wallet.bifold", L10n.string("statusTag.testMode.goLive"))] : [])
        case .testMode:
            [
                // Every way to pay, not just cards.
                ("wallet.bifold", L10n.string("statusTag.testMode.noCharge")),
                clearing.point,
            ] + (viewerIsOnTeam ? [("gearshape", L10n.string("statusTag.testMode.goLive"))] : [])
        }
    }

    var label: String {
        switch self {
        case .demo: L10n.string("statusTag.demo.label")
        case .sample: L10n.string("statusTag.sample.label")
        case .privateBusiness: L10n.string("statusTag.private.label")
        case .testMode: L10n.string("statusTag.testMode.label")
        }
    }

    var title: String {
        switch self {
        case .demo: L10n.string("statusTag.demo.title")
        case .sample: L10n.string("statusTag.sample.title")
        case .privateBusiness: L10n.string("statusTag.private.title")
        case .testMode: L10n.string("statusTag.testMode.title")
        }
    }

    var body: String {
        switch self {
        case .demo: L10n.string("statusTag.demo.body")
        case .sample: L10n.string("statusTag.sample.body")
        case .privateBusiness: L10n.string("statusTag.private.body")
        case .testMode: L10n.string("statusTag.testMode.body")
        }
    }

    /// "Demo: what this means", the tag's VoiceOver label.
    var accessibilityLabel: String {
        String(localized: "statusTag.help \(label)", table: "HomeBlocks", bundle: .module)
    }
}

/// Navigation callbacks the host app supplies. The block renderer is
/// presentation-only; every tap routes back through these so each app wires it
/// to its own navigation (swift-go pushes routes; white-label switches tabs).
public struct HomeBlockActions: Sendable {
    public var onSelectStaff: @MainActor (ID) -> Void
    public var onSelectActivity: @MainActor (ID) -> Void
    public var onOpenSchedule: @MainActor (ScheduleBlockConfig.View?) -> Void
    public var onOpenProducts: @MainActor () -> Void
    public var onCta: @MainActor (HeroCta) -> Void
    public var onOpenURL: @MainActor (URL) -> Void
    /// A pricing-table tier's "Select": open that pass / membership's purchase.
    public var onOpenProduct: @MainActor (ID) -> Void = { _ in }
    /// A challenge card or leaderboard: open that challenge (join / progress).
    public var onOpenChallenge: @MainActor (ID) -> Void = { _ in }
    /// The featured league's CTA: open the league (id, name).
    public var onOpenLeague: @MainActor (ID, String) -> Void = { _, _ in }
    /// The reviews block's "Write a review" / "Update your review" entry, or
    /// nil when the viewer has none (the block then shows no button, and no
    /// empty state). The host presents the sheet — this module can't.
    public var onWriteReview: HomeReviewEntry?
    /// Opens one product from a products-grid tile. Nil keeps every tile on
    /// `onOpenProducts`, for an app whose products live on their own tab.
    public var onSelectProduct: (@MainActor (ID) -> Void)?
    public init(
        onSelectStaff: @MainActor @escaping (ID) -> Void = { _ in },
        onSelectActivity: @MainActor @escaping (ID) -> Void = { _ in },
        onOpenSchedule: @MainActor @escaping (ScheduleBlockConfig.View?) -> Void = { _ in },
        onOpenProducts: @MainActor @escaping () -> Void = {},
        onCta: @MainActor @escaping (HeroCta) -> Void = { _ in },
        onOpenURL: @MainActor @escaping (URL) -> Void = { _ in },
        onWriteReview: HomeReviewEntry? = nil,
        onSelectProduct: (@MainActor (ID) -> Void)? = nil
    ) {
        self.onSelectStaff = onSelectStaff
        self.onSelectActivity = onSelectActivity
        self.onOpenSchedule = onOpenSchedule
        self.onOpenProducts = onOpenProducts
        self.onCta = onCta
        self.onOpenURL = onOpenURL
        self.onSelectProduct = onSelectProduct
        self.onWriteReview = onWriteReview
    }
}

/// The reviews block's way into the host's review sheet. The host owns the
/// copy (it knows whether the viewer already has a review) and the action
/// (sign in first, then present the sheet).
public struct HomeReviewEntry: Sendable {
    /// "Write a review" or "Update your review".
    public var label: String
    /// The empty block's heading and line, shown when the business has no
    /// reviews yet but the viewer may write the first.
    public var emptyHeading: String
    public var emptyMessage: String
    public var perform: @MainActor () -> Void

    public init(
        label: String,
        emptyHeading: String,
        emptyMessage: String,
        perform: @MainActor @escaping () -> Void
    ) {
        self.label = label
        self.emptyHeading = emptyHeading
        self.emptyMessage = emptyMessage
        self.perform = perform
    }
}

/// The businesses the signed-in viewer works at (`me { businesses { id } }`):
/// the home's "Test mode" tag is for the business's own team only, as the
/// web's public page shows it (a customer reads it as "not real", and
/// checkout explains test cards where it matters).
public struct ViewerBusinesses: Decodable, Sendable, Hashable {
    public struct Business: Decodable, Sendable, Hashable {
        public let id: ID
    }

    public let businesses: [Business]

    /// Whether `viewer` (nil signed out) works at `businessID`.
    public static func isOnTeam(_ viewer: ViewerBusinesses?, businessID: ID) -> Bool {
        viewer?.businesses.contains { $0.id == businessID } ?? false
    }
}
