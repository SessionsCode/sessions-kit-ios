import SwiftUI
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels
import SessionsVerticals

// MARK: - Model

/// The signed-in viewer's own summary at one business, for the home page's
/// "You at <business>" card. The web's `BusinessHomeAccount` document, sent
/// through the app's root client with the business named.
@MainActor
@Observable
public final class HomeAccountModel {
    public private(set) var status: LoadStatus<HomeAccountSummary> = .idle

    /// The nights the viewer holds a place on (the waitlist isn't one): a
    /// featured one offers their tickets, not "Get tickets" again.
    public var heldSessionIDs: Set<ID> {
        guard case .loaded(let summary) = status else { return [] }
        return summary.heldSessionIDs
    }

    private let client: GraphQLClient
    private let businessId: ID

    public init(client: GraphQLClient, businessId: ID) {
        self.client = client
        self.businessId = businessId
        // Opens on the card as it read last time, refreshed in place.
        if let cached = client.cached(BusinessHomeAccountQuery(variables: .init(business: businessId))),
           let me = cached.me {
            status = .loaded(HomeAccountSummary(me, business: cached.business, businessId: businessId))
        }
    }

    public func load() async {
        if case .loaded = status {} else { status = .loading }
        do {
            // A nested path that fails (a challenge elsewhere, a participant's
            // count) leaves the rest of the card standing.
            let result = try await client.runAllowingPartialData(BusinessHomeAccountQuery(variables: .init(business: businessId)))
            guard let me = result.me else {
                status = .idle
                return
            }
            status = .loaded(HomeAccountSummary(me, business: result.business, businessId: businessId))
        } catch {
            if case .loaded = status { return }
            status = error.isCancellation ? .idle : .failed(error.sessionsFriendlyMessage)
        }
    }
}

/// What the card draws, decoded from the document: who they are, their next
/// place, the pass they would use next, and the milestone in the corner.
public struct HomeAccountSummary: Sendable, Hashable {
    public struct Person: Sendable, Hashable {
        public let name: String
        public let avatarURL: URL?
        public let avatarThumbHash: String?
    }

    /// What the buyer holds on a place, drawn as small neutral chips.
    public enum Chip: Sendable, Hashable {
        /// A seat they picked ("B4", or "Spot 12" for a bare number).
        case spot(String)
        /// The seats past the first two.
        case more(Int)
        /// Unnamed admissions: "2 tickets".
        case tickets(Int)
        case waitlisted
    }

    public struct Booking: Sendable, Hashable {
        public let id: ID
        public let sessionId: ID
        public let title: String
        public let startAt: Date?
        public let instructor: String?
        /// The instructor's photo, beside their name on the row.
        public var instructorPhotoURL: URL?
        public var instructorThumbHash: String?
        public let chips: [Chip]
        public let coverURL: String?
        public let coverThumbHash: String?

        /// What the row knows of the session's page — its title, when, the
        /// photo and the viewer's place — for its first frame.
        public func preview(zoom: SessionZoomScope? = nil) -> SessionDetailPreview {
            SessionDetailPreview(
                id: sessionId,
                title: title,
                startAt: startAt,
                endAt: nil,
                booking: chips.contains(.waitlisted) ? .waitlisted(position: nil) : .confirmed,
                knowsDetails: false,
                // The card's document selects the activity's photo.
                cover: coverURL.flatMap(URL.init(string:)).map { BookingRowCard.Cover(url: $0, thumbHash: coverThumbHash) },
                knowsCover: true,
                zoom: zoom?.source(sessionId.rawValue)
            )
        }
    }

    public struct Holding: Sendable, Hashable, Identifiable {
        public enum Kind: Sendable, Hashable { case pass, membership, giftCard }
        public let id: ID
        public let kind: Kind
        public let name: String
        public let sessionCount: Int?
        public let creditsRemaining: Int?
        public let balanceRemaining: Int?
        public let expiresAt: Date?
        public let renewsAt: Date?
        public let endsAt: Date?
        /// A membership's hold, running or still to come: its line replaces
        /// "Renews …".
        public let hold: EntitlementHoldPeriod?
        public let imageURL: String?
        public let imageThumbHash: String?
        /// A declined renewal: the chip says so, and leads the strip.
        public var billingIssue = false

        /// A class pack, or a membership with an allowance: what is left of how
        /// many. A balance past the pass's size (credits added, or several packs
        /// pooled) counts against what it holds, so the pips fill, as Android's.
        public var counted: (left: Int, total: Int)? {
            guard kind != .giftCard, let total = sessionCount, total > 0, let credits = creditsRemaining else { return nil }
            let left = max(0, credits)
            return (left, max(total, left))
        }

        /// Whether "4 of 5" says anything about the count: not once the balance
        /// is past the pass's size, where "4 left, 4 of 1" would only confuse —
        /// then it's just "4 left".
        public var countIsOfTotal: Bool {
            guard let counted, let size = sessionCount else { return false }
            return counted.left <= size
        }

        /// An unlimited pass: read from what it holds (no balance), never
        /// from the product's current count, which can change after the sale.
        public var isUnlimitedPass: Bool {
            PassHolding.isUnlimited(isPass: kind == .pass, creditsRemaining: creditsRemaining)
        }
    }

    /// The milestone corner: a live challenge here, else the goal they set
    /// ([AttendanceGoal], kept on this device), else the next lifetime
    /// attendance milestone — the web's order.
    public struct Milestone: Sendable, Hashable {
        public enum Source: Sendable, Hashable {
            case challenge(id: ID, name: String, accentColor: String?)
            case goal(AttendanceGoal.Cadence)
            case lifetime
        }
        public let source: Source
        public let done: Int
        public let target: Int

        public var complete: Bool { target > 0 && done >= target }
        public var fraction: Double { target > 0 ? min(1, max(0, Double(done) / Double(target))) : 0 }
        public var toGo: Int { max(0, target - done) }
        /// Past the target the count stops at it ("3 of 3") and the extra rides beside it.
        public var shown: Int { min(done, target) }
        public var extra: Int { complete ? done - target : 0 }
    }

    /// A confirmed place, behind them or ahead, for counting a goal's period.
    public struct GoalPlace: Sendable, Hashable {
        public let id: ID
        public let startAt: Date
    }

    public let person: Person
    /// Who is signed in and where: the goal is kept under both.
    public var userId: ID?
    public var businessId: ID?
    /// Their next lifetime milestone, whatever the corner shows: the
    /// milestone sheet's ring and ladder. Nil where people don't practise.
    public var lifetime: Milestone?
    /// Their confirmed places here, recent and upcoming, for a goal's count.
    public var goalPlaces: [GoalPlace] = []
    /// The next place they hold here, cancelled ones and unscheduled ones left out.
    /// Every place they hold next here, soonest first: the card lists two
    /// and folds the rest into "+N more booked".
    public let upcoming: [Booking]
    /// The next place they hold here.
    public var next: Booking? { upcoming.first }
    /// What they hold to spend, the one they would book with next first:
    /// memberships, then passes, then gift cards. Physical goods never show.
    public let holdings: [Holding]
    /// The pass band shows when they hold something or the business sells something.
    public let showsPassBand: Bool
    /// Nil for a business people don't practise at (a theatre, a salon).
    public let milestone: Milestone?

    /// The nights held, waitlist places left out.
    public var heldSessionIDs: Set<ID> = []
}

/// Lifetime attended-session counts that earn a milestone — the web's
/// `SESSION_MILESTONES`.
public let sessionMilestones = [1, 5, 10, 25, 50, 100, 250, 500, 1000]

/// Seat chips before the rest fold into "+N".
private let maxSpotChips = 2

/// Places the card lists under "Next" before the rest fold into "+N more booked".
private let maxNextRows = 2

/// Pass art fanned behind the lead's: at most this many.
private let maxFannedArt = 3

extension HomeAccountSummary {
    init(
        _ me: BusinessHomeAccountQuery.Data.Me,
        business: BusinessHomeAccountQuery.Data.Business?,
        businessId: ID,
        now: Date = Date()
    ) {
        let user = me.user
        person = Person(
            name: user?.name.full.nonEmpty ?? user?.email ?? "",
            avatarURL: user?.avatar.flatMap { URL(string: $0.url) },
            avatarThumbHash: user?.avatar?.thumbhash
        )

        upcoming = me.upcoming.nodes.compactMap(Self.booking)
        heldSessionIDs = Set(me.upcoming.nodes.compactMap { node in
            guard node.status != "cancelled", node.status != "waitlisted", node.status != "offered" else { return nil }
            return node.session?.id
        })

        let rank: (Holding.Kind) -> Int = { kind in
            switch kind {
            case .membership: 0
            case .pass: 1
            case .giftCard: 2
            }
        }
        holdings = me.entitlements
            .compactMap(Self.holding)
            .enumerated()
            // A declined renewal leads: it is the one thing that needs them.
            .sorted {
                ($0.element.billingIssue ? -1 : rank($0.element.kind), $0.offset)
                    < ($1.element.billingIssue ? -1 : rank($1.element.kind), $1.offset)
            }
            .map(\.element)

        let sells = business.map { $0.hasPasses || $0.hasMemberships || $0.hasGiftCards || $0.hasPhysicalProducts } ?? false
        showsPassBand = !holdings.isEmpty || sells

        let practises = PracticeActivities.practisedAt(
            activityTypes: business?.activityTypes ?? [],
            structures: business?.structures ?? []
        )
        let lifetime = practises ? Self.lifetimeMilestone(me) : nil
        milestone = practises
            ? Self.liveChallenge(me, businessId: businessId, now: now) ?? lifetime
            : nil
        self.lifetime = lifetime
        self.userId = user?.id
        self.businessId = businessId
        let confirmed = me.upcoming.nodes.map { ($0.id, $0.status, $0.session?.startAt?.date) }
            + (me.recent?.nodes ?? []).map { ($0.id, $0.status, $0.session?.startAt?.date) }
        var seen = Set<ID>()
        goalPlaces = confirmed.compactMap { id, status, startAt in
            guard status == "confirmed", let startAt, seen.insert(id).inserted else { return nil }
            return GoalPlace(id: id, startAt: startAt)
        }
    }

    /// The corner's milestone with their goal in it: a live challenge still
    /// leads, then the goal (counted over this week or month in the
    /// business's zone), then the lifetime milestone.
    public func milestone(goal: AttendanceGoal?, timeZone: TimeZone, now: Date = Date()) -> Milestone? {
        guard let milestone else { return nil }
        if case .challenge = milestone.source { return milestone }
        guard let goal else { return milestone }
        return Milestone(
            source: .goal(goal.cadence),
            done: AttendanceGoal.countInPeriod(goalPlaces, cadence: goal.cadence, timeZone: timeZone, now: now),
            target: goal.count
        )
    }

    private static func booking(_ node: BusinessHomeAccountQuery.Data.Me.Node) -> Booking? {
        guard node.status != "cancelled", let session = node.session else { return nil }
        let instructor = session.staff.first(where: { $0.role == "instructor" }) ?? session.staff.first
        var booking = Booking(
            id: node.id,
            sessionId: session.id,
            title: session.name ?? node.activity.name,
            startAt: session.startAt?.date,
            instructor: instructor?.staffMember.name.full,
            chips: chips(node),
            coverURL: node.activity.coverImage?.url,
            coverThumbHash: node.activity.coverImage?.thumbhash
        )
        booking.instructorPhotoURL = instructor?.staffMember.profileImage.flatMap { URL(string: $0.url) }
        booking.instructorThumbHash = instructor?.staffMember.profileImage?.thumbhash
        return booking
    }

    /// Each seat they picked (two, then "+N"), or a ticket count when the
    /// seats are unnamed, or that they are still waitlisted.
    static func chips(_ node: BusinessHomeAccountQuery.Data.Me.Node) -> [Chip] {
        if node.status == "waitlisted" || node.status == "offered" { return [.waitlisted] }
        var labels = (node.tickets ?? []).compactMap { $0.spot?.label.nonEmpty }
        if labels.isEmpty, let label = node.spot?.label.nonEmpty { labels.append(label) }
        if !labels.isEmpty {
            var chips = labels.prefix(maxSpotChips).map(Chip.spot)
            if labels.count > maxSpotChips { chips.append(.more(labels.count - maxSpotChips)) }
            return chips
        }
        let count = max(node.admissions ?? 1, node.tickets?.count ?? 0)
        return count > 1 ? [.tickets(count)] : []
    }

    private static func holding(_ entitlement: BusinessHomeAccountQuery.Data.Me.Entitlement) -> Holding? {
        if entitlement.product.typename == "PhysicalProduct" { return nil }
        let kind: Holding.Kind
        switch entitlement.kind {
        case "pass": kind = .pass
        case "membership": kind = .membership
        case "giftCard": kind = .giftCard
        default: return nil
        }
        var holding = Holding(
            id: entitlement.id,
            kind: kind,
            name: entitlement.product.name ?? "",
            sessionCount: entitlement.product.sessionCount,
            creditsRemaining: entitlement.creditsRemaining,
            balanceRemaining: entitlement.balanceRemaining,
            expiresAt: entitlement.expiresAt?.date,
            renewsAt: entitlement.currentPeriodEnd?.date,
            endsAt: entitlement.subscription?.cancelsAt?.date,
            hold: entitlement.hold,
            imageURL: entitlement.product.featuredImage?.url,
            imageThumbHash: entitlement.product.featuredImage?.thumbhash
        )
        holding.billingIssue = entitlement.subscription?.billingIssue != nil
        return holding
    }

    /// The challenge they are in here that is running and unfinished — the
    /// one ending soonest, when there are several.
    private static func liveChallenge(
        _ me: BusinessHomeAccountQuery.Data.Me,
        businessId: ID,
        now: Date
    ) -> Milestone? {
        let live = (me.challengeRegistrations?.nodes ?? []).filter { registration in
            registration.participant.business.id == businessId
                && registration.completedAt == nil
                && !registration.progress.completed
                && (registration.challenge.endAt?.date).map { $0 > now } ?? true
                && (registration.challenge.startAt?.date).map { $0.isAtOrBefore(now) } ?? true
        }
        let soonest = live.min { a, b in
            (a.challenge.endAt?.date ?? .distantFuture) < (b.challenge.endAt?.date ?? .distantFuture)
        }
        guard let soonest else { return nil }
        return Milestone(
            source: .challenge(id: soonest.challenge.id, name: soonest.challenge.name, accentColor: soonest.challenge.accentColor),
            done: soonest.progress.completedSessionCount,
            target: soonest.challenge.sessionCount
        )
    }

    /// Their next attendance milestone here, counted as the account page
    /// counts it: the highest lifetime total across the participant records
    /// their passes, bookings (upcoming and recent) and challenges carry.
    private static func lifetimeMilestone(_ me: BusinessHomeAccountQuery.Data.Me) -> Milestone? {
        var count = 0
        for entitlement in me.entitlements {
            count = max(count, entitlement.owner?.attendedSessionCount ?? 0)
        }
        for booking in me.upcoming.nodes {
            count = max(count, booking.participant?.attendedSessionCount ?? 0)
        }
        for booking in me.recent?.nodes ?? [] {
            count = max(count, booking.participant?.attendedSessionCount ?? 0)
        }
        for registration in me.challengeRegistrations?.nodes ?? [] {
            count = max(count, registration.participant.attendedSessionCount)
        }
        guard let next = sessionMilestones.first(where: { $0 > count }) else { return nil }
        return Milestone(source: .lifetime, done: count, target: next)
    }
}

/// Whether people come back to a business to practise — a studio, a gym, a
/// club — rather than a theatre or a salon, where "12 of 25" means nothing.
/// The web's `practisesHere` (`BusinessHomeAccountCard.tsx`).
public enum PracticeActivities {
    /// Every activity type in the web catalogue's fitness, mind & body,
    /// combat, team, racket, water, outdoor and winter categories. A web
    /// parity test holds this list to it.
    public static let types: Set<String> = [
        // Team
        "football.american", "football.australian", "baseball", "basketball", "volleyball.beach",
        "bowling", "cricket", "curling", "handball", "hockey", "lacrosse", "rugby", "soccer",
        "softball", "ultimate", "volleyball", "water_polo",
        // Racket
        "badminton", "tennis.paddle", "pickleball", "racquetball", "squash", "tennis.table", "tennis",
        // Water
        "canoeing", "kayaking", "swimming.open_water", "paddle_boarding", "rowing", "surfing", "swimming",
        // Outdoor
        "archery", "bouldering", "climbing", "cycling", "equestrian", "fishing", "golf", "hiking",
        "cycling.mountain", "running", "skateboarding", "running.trail", "walking",
        // Winter
        "skiing.cross_country", "skiing.downhill", "ice_skating", "snowboarding", "snowshoeing",
        // Combat
        "boxing", "fencing", "judo", "karate", "kickboxing", "martial_arts", "martial_arts.mixed", "wrestling",
        // Fitness
        "core_training", "cross_training", "elliptical", "flexibility", "functional_strength_training",
        "hiit", "jump_rope", "mixed_cardio", "cycling.indoor", "stair_climbing", "strength_training",
        // Mind & body
        "barre", "dance.cardio", "dance", "pilates.mat", "mind_and_body", "pilates.reformer",
        "dance.social", "tai_chi", "yoga",
    ]

    /// Any of the activity types the owner chose is a practice; a business
    /// that chose none counts when it runs classes.
    public static func practisedAt(activityTypes: [String], structures: [String]) -> Bool {
        if !activityTypes.isEmpty { return activityTypes.contains(where: types.contains) }
        return structures.contains("class")
    }
}

struct BusinessHomeAccountQuery: CachedGraphQLOperation {
    static let operationName = "BusinessHomeAccount"
    static let document = """
    query BusinessHomeAccount($business: ID!) {
      business(id: $business) {
        id activityTypes structures hasPasses hasMemberships hasGiftCards hasPhysicalProducts
      }
      me {
        user { id name { full } email avatar { url(width: 96, height: 96) thumbhash } }
        upcoming: bookings(first: 8, time: upcoming, businesses: [{id: $business}], sort: startAsc) {
          nodes {
            id status admissions
            participant { id attendedSessionCount }
            spot { label }
            tickets { id spot { label } }
            activity { id name coverImage { url(width: 224) thumbhash } }
            session { id name startAt endAt location { name } staff { role staffMember { name { full } profileImage { url(width: 64, height: 64) thumbhash } } } }
          }
        }
        recent: bookings(first: 31, time: past, businesses: [{id: $business}], sort: startDesc) {
          nodes { id status participant { id attendedSessionCount } session { id startAt } }
        }
        entitlements(business: {id: $business}) {
          id kind status creditsRemaining balanceRemaining expiresAt currentPeriodEnd
          owner { id attendedSessionCount }
          hold { from until }
          subscription { cancelsAt billingIssue }
          product {
            __typename featuredImage { url thumbhash }
            ... on Pass { name sessionCount }
            ... on Membership { name sessionCount }
            ... on GiftCard { name }
          }
        }
        challengeRegistrations(first: 20) {
          nodes {
            id completedAt
            participant { id attendedSessionCount business { id } }
            challenge { id name startAt endAt sessionCount accentColor }
            progress { completedSessionCount completed }
          }
        }
      }
    }
    """

    struct Variables: Encodable, Sendable { let business: ID }

    struct Data: Decodable, Sendable {
        struct Business: Decodable, Sendable {
            let activityTypes: [String]
            let structures: [String]
            let hasPasses: Bool
            let hasMemberships: Bool
            let hasGiftCards: Bool
            let hasPhysicalProducts: Bool
        }
        struct Me: Decodable, Sendable {
            struct Image: Decodable, Sendable { let url: String; let thumbhash: String? }
            struct Name: Decodable, Sendable { let full: String }
            struct Participant: Decodable, Sendable { let attendedSessionCount: Int }
            struct User: Decodable, Sendable {
                let id: ID?
                let name: Name
                let email: String?
                let avatar: Image?
            }
            struct Upcoming: Decodable, Sendable { let nodes: [Node] }
            struct Node: Decodable, Sendable {
                struct Spot: Decodable, Sendable { let label: String }
                struct Ticket: Decodable, Sendable { let spot: Spot? }
                struct Activity: Decodable, Sendable {
                    let id: ID
                    let name: String
                    let coverImage: Image?
                }
                struct Session: Decodable, Sendable {
                    struct Staff: Decodable, Sendable {
                        struct Member: Decodable, Sendable {
                            let name: Name
                            let profileImage: Image?
                        }
                        let role: String
                        let staffMember: Member
                    }
                    let id: ID
                    let name: String?
                    let startAt: DateTime?
                    let staff: [Staff]
                }
                let id: ID
                let status: String
                let admissions: Int?
                let participant: Participant?
                let spot: Spot?
                let tickets: [Ticket]?
                let activity: Activity
                let session: Session?
            }
            struct Entitlement: Decodable, Sendable {
                struct Subscription: Decodable, Sendable {
                    let cancelsAt: DateTime?
                    let billingIssue: String?
                }
                struct Product: Decodable, Sendable {
                    enum CodingKeys: String, CodingKey {
                        case typename = "__typename", featuredImage, name, sessionCount
                    }
                    let typename: String?
                    let featuredImage: Image?
                    let name: String?
                    let sessionCount: Int?
                }
                let id: ID
                let kind: String
                let creditsRemaining: Int?
                let balanceRemaining: Int?
                let expiresAt: DateTime?
                let currentPeriodEnd: DateTime?
                let owner: Participant?
                let hold: EntitlementHoldPeriod?
                let subscription: Subscription?
                let product: Product
            }
            struct ChallengeRegistrations: Decodable, Sendable { let nodes: [Registration] }
            struct Registration: Decodable, Sendable {
                struct RegistrationParticipant: Decodable, Sendable {
                    struct Business: Decodable, Sendable { let id: ID }
                    let attendedSessionCount: Int
                    let business: Business
                }
                struct Challenge: Decodable, Sendable {
                    let id: ID
                    let name: String
                    let startAt: DateTime?
                    let endAt: DateTime?
                    let sessionCount: Int
                    let accentColor: String?
                }
                struct Progress: Decodable, Sendable {
                    let completedSessionCount: Int
                    let completed: Bool
                }
                let completedAt: DateTime?
                let participant: RegistrationParticipant
                let challenge: Challenge
                let progress: Progress
            }
            /// Their places behind them here: the goal's count, and the
            /// lifetime count for a lapsed regular who holds nothing.
            struct Recent: Decodable, Sendable { let nodes: [RecentNode] }
            struct RecentNode: Decodable, Sendable {
                struct Session: Decodable, Sendable { let startAt: DateTime? }
                let id: ID
                let status: String
                let participant: Participant?
                let session: Session?
            }
            let user: User?
            let upcoming: Upcoming
            let recent: Recent?
            let entitlements: [Entitlement]
            let challengeRegistrations: ChallengeRegistrations?
        }
        let business: Business?
        let me: Me?
    }

    let variables: Variables
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

// MARK: - View

/// Where the card's rows lead; the host app owns navigation.
public struct HomeAccountCardActions {
    /// The next place's session (where the apps show the booking, its seats
    /// and tickets), with its title for the pushed page's bar.
    public var onOpenSession: (ID, String) -> Void
    /// The same, with what the row knew of the page (its photo, when, the
    /// viewer's place), for a host that draws it before the session loads.
    /// Called in place of `onOpenSession` when set.
    public var onOpenSessionPreview: ((SessionDetailPreview) -> Void)?
    public var onOpenSchedule: () -> Void
    /// Their account at this business: the name, and the menu's first item.
    /// Nil on the account itself, where it would lead nowhere new.
    public var onOpenAccount: (() -> Void)?
    /// Their purchases here, where a held pass's uses are.
    public var onOpenPurchases: () -> Void
    /// What the business sells, for the "Get a pass" invitation.
    public var onOpenProducts: () -> Void
    public var onOpenChallenge: (ID) -> Void
    /// Everything they have booked here ("+N more booked"); nil falls back to
    /// the schedule.
    public var onOpenBookings: (() -> Void)?
    /// The one thing they hold, when they hold just one: its own details.
    /// Nil (or several held) opens the purchases.
    public var onOpenHolding: ((ID) -> Void)?
    /// Account settings (profile, sign-in, payment): the menu's second item.
    /// Nil leaves it out.
    public var onOpenSettings: (() -> Void)?
    /// Signs out: the menu's last item. Nil leaves the menu off the card
    /// (a screen's skeleton).
    public var onSignOut: (() -> Void)?
    /// Set while the person has no passkey, where the host offers one (the
    /// white label's Account): a strip at the card's foot ("Sign in
    /// faster with a passkey", Add) and "Add a passkey" in the menu, as the
    /// web's account card offers it.
    public var onAddPasskey: (() -> Void)?

    public init(
        onOpenSession: @escaping (ID, String) -> Void,
        onOpenSchedule: @escaping () -> Void,
        onOpenAccount: (() -> Void)?,
        onOpenPurchases: @escaping () -> Void,
        onOpenProducts: @escaping () -> Void,
        onOpenChallenge: @escaping (ID) -> Void,
        onOpenBookings: (() -> Void)? = nil,
        onOpenHolding: ((ID) -> Void)? = nil,
        onOpenSettings: (() -> Void)? = nil,
        onSignOut: (() -> Void)? = nil,
        onAddPasskey: (() -> Void)? = nil,
        onOpenSessionPreview: ((SessionDetailPreview) -> Void)? = nil
    ) {
        self.onAddPasskey = onAddPasskey
        self.onOpenSessionPreview = onOpenSessionPreview
        self.onOpenBookings = onOpenBookings
        self.onOpenHolding = onOpenHolding
        self.onOpenSession = onOpenSession
        self.onOpenSchedule = onOpenSchedule
        self.onOpenAccount = onOpenAccount
        self.onOpenPurchases = onOpenPurchases
        self.onOpenProducts = onOpenProducts
        self.onOpenChallenge = onOpenChallenge
        self.onOpenSettings = onOpenSettings
        self.onSignOut = onSignOut
    }
}

/// "You at <business>": the account identifier in full — the signed-in
/// buyer's own small window into the business, the same on its home page
/// (riding over the foot of its cover) and at the head of its Account tab:
///
/// - who they are here: their photo with the business's mark pinned on,
///   their name, one quiet line under it (their challenge or next milestone,
///   else "Sessions account"), and a small round menu holding the account's
///   actions with Sign out last,
/// - their next place, with the seats or tickets they hold, and a round "+"
///   to book more,
/// - everything they hold, each pass a small chip in a row that scrolls.
///
/// An empty band asks at the same size ("Find a time", "Get a pass"). The
/// web's `BuyerAccountCard`.
public struct HomeAccountCard: View {
    let model: HomeAccountModel
    let businessName: String
    let businessIconURL: URL?
    let assetBaseURL: URL
    let timeZone: TimeZone
    let currencyCode: String
    let actions: HomeAccountCardActions
    let showsIdentity: Bool
    let showsNext: Bool

    /// `showsIdentity` off leaves out the "You at <business>" row.
    /// `showsNext` off leaves out the next place, for an account screen whose
    /// own Upcoming list starts right under the card with the same booking.
    public init(
        model: HomeAccountModel,
        businessName: String,
        businessIconURL: URL? = nil,
        assetBaseURL: URL,
        timeZone: TimeZone,
        currencyCode: String,
        showsIdentity: Bool = true,
        showsNext: Bool = true,
        actions: HomeAccountCardActions
    ) {
        self.showsIdentity = showsIdentity
        self.showsNext = showsNext
        self.model = model
        self.businessName = businessName
        self.businessIconURL = businessIconURL
        self.assetBaseURL = assetBaseURL
        self.timeZone = timeZone
        self.currencyCode = currencyCode
        self.actions = actions
    }

    public var body: some View {
        // A failed read leaves the card out, as on the web and Android: the
        // page reads the same without it.
        if !model.status.isFailed {
            HomeAccountCardContent(
                summary: model.status.loadedValue,
                businessName: businessName,
                businessIconURL: businessIconURL,
                assetBaseURL: assetBaseURL,
                timeZone: timeZone,
                currencyCode: currencyCode,
                showsIdentity: showsIdentity,
                showsNext: showsNext,
                actions: actions
            )
        }
    }
}

/// The account card's shape while its summary loads, for a screen's own
/// skeleton (the Account tab's): the same bands, in skeleton ink.
public struct HomeAccountCardPlaceholder: View {
    private let businessName: String
    private let showsIdentity: Bool
    private let showsNext: Bool

    public init(businessName: String, showsIdentity: Bool = true, showsNext: Bool = true) {
        self.businessName = businessName
        self.showsIdentity = showsIdentity
        self.showsNext = showsNext
    }

    public var body: some View {
        HomeAccountCardContent(
            summary: nil,
            businessName: businessName,
            businessIconURL: nil,
            assetBaseURL: URL(string: "https://go.sessions.website")!,
            timeZone: .current,
            currencyCode: "USD",
            showsIdentity: showsIdentity,
            showsNext: showsNext,
            actions: HomeAccountCardActions(
                onOpenSession: { _, _ in },
                onOpenSchedule: {},
                onOpenAccount: {},
                onOpenPurchases: {},
                onOpenProducts: {},
                onOpenChallenge: { _ in },
                // Its "⋯" holds the place the loaded card's takes.
                onSignOut: {}
            )
        )
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The card drawn from a summary (nil while it loads), apart from its model
/// so previews and snapshot shots can feed it any state.
struct HomeAccountCardContent: View {
    @Environment(\.productCardIssuer) private var appIssuer
    @Environment(\.brandTheme) private var brand
    @Environment(\.businessVocabulary) private var vocabulary
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The list's zoom into the session's page, where the host has one.
    @Environment(\.sessionZoomScope) private var zoomScope
    @ScaledMetric(relativeTo: .body) private var band: CGFloat = 46
    @ScaledMetric(relativeTo: .body) private var scaledMedia: CGFloat = 40
    /// The photo grows with the text, up to a point, so the lines beside it keep their room.
    private var media: CGFloat { min(scaledMedia, 56) }
    @ScaledMetric(relativeTo: .body) private var scaledPhoto: CGFloat = 44
    /// The photo grows with the text, up to a point.
    private var photoSize: CGFloat { min(scaledPhoto, 56) }
    @ScaledMetric(relativeTo: .body) private var menuSize: CGFloat = 34
    @ScaledMetric(relativeTo: .body) private var chipHeight: CGFloat = 44
    @ScaledMetric(relativeTo: .body) private var milestoneRing: CGFloat = 18

    let summary: HomeAccountSummary?
    let businessName: String
    let businessIconURL: URL?
    let assetBaseURL: URL
    let timeZone: TimeZone
    let currencyCode: String
    var showsIdentity = true
    var showsNext = true
    let actions: HomeAccountCardActions

    /// The attendance-milestone tile's sheet (a challenge's tile opens the
    /// challenge instead).
    @State private var showsMilestone = false
    /// Their goal here, kept on this device.
    private var goalStore: AttendanceGoalStore { .shared }
    private var goal: AttendanceGoal? {
        goalStore.goal(userId: summary?.userId, businessId: summary?.businessId)
    }
    /// The corner's milestone: a live challenge, else their goal, else the
    /// next lifetime milestone.
    private var shownMilestone: HomeAccountSummary.Milestone? {
        summary?.milestone(goal: goal, timeZone: timeZone)
    }

    private var neutralFill: Color { brand.surfacePrimaryText.opacity(0.06) }
    private var tileRadius: CGFloat { brand.radii.nested.sm }
    /// A chip's or a wallet card's corner: the brand's smallest, nested.
    private var chipRadius: CGFloat { brand.radii.nested.xs }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            bands
            // No passkey yet: the offer at the foot, under the bands (wide
            // too, as a row of its own). It waits on their passkeys, so it
            // lands after the card and pops in.
            if summary != nil, let add = actions.onAddPasskey {
                SessionsPasskeyOfferStrip(onAdd: add)
                    .padding(.top, SessionsSpacing.sm)
                    .sessionsPopIn()
                    .transition(.opacity)
            }
        }
        // Through the shared motion, so Reduce Motion fades it instead.
        .sessionsAnimation(value: actions.onAddPasskey == nil)
        .padding(.horizontal, SessionsSpacing.md)
        .padding(.top, SessionsSpacing.md)
        .padding(.bottom, SessionsSpacing.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { surface }
        .sessionsAnimation(value: summary)
        .sheet(isPresented: $showsMilestone) {
            if let summary, let milestone = summary.lifetime {
                AttendanceMilestoneSheet(
                    milestone: milestone,
                    goal: goal,
                    onSaveGoal: summary.userId.flatMap { userId in
                        summary.businessId.map { businessId in
                            { goal in goalStore.setGoal(goal, userId: userId, businessId: businessId) }
                        }
                    },
                    onBookNext: actions.onOpenSchedule
                )
            }
        }
    }

    /// Who | next | what they hold: side by side when wide, stacked on a phone.
    private var bands: some View {
        Group {
            if sizeClass == .regular {
                // Wide: one summary strip — who | next | what they hold.
                HStack(spacing: SessionsSpacing.lg) {
                    if showsIdentity {
                        header.frame(minWidth: 180, maxWidth: 300, alignment: .leading)
                        Divider().frame(height: band)
                    }
                    if showsNext { nextBand.frame(maxWidth: .infinity) }
                    if showsFooter {
                        Divider().frame(height: band)
                        footer.frame(maxWidth: .infinity)
                            .id(summary == nil)
                            .transition(rowReveal(min(summary?.upcoming.count ?? 0, maxNextRows)))
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                    if showsIdentity { header }
                    if showsNext { nextBand }
                    if showsFooter {
                        Divider()
                        // Skeleton to loaded: the foot fades in after the
                        // places above it.
                        footer
                            .id(summary == nil)
                            .transition(rowReveal(min(summary?.upcoming.count ?? 0, maxNextRows)))
                    }
                }
            }
        }
    }

    /// A quiet identity surface: the page's own card colour with the
    /// faintest wash of the accent from the top corner, and a neutral
    /// hairline the accent touches there. No shadow: it rides over the
    /// cover as the last layer of the header.
    private var surface: some View {
        let shape = RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
        return shape
            .fill(brand.surfacePrimaryBackground)
            .overlay {
                shape.fill(
                    LinearGradient(
                        colors: [brand.accentColor.opacity(0.06), brand.accentColor.opacity(0)],
                        startPoint: .topLeading,
                        endPoint: UnitPoint(x: 0.5, y: 0.6)
                    )
                )
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        stops: [
                            .init(color: brand.accentColor.opacity(0.3), location: 0),
                            .init(color: brand.surfacePrimaryText.opacity(0.1), location: 0.45),
                            .init(color: brand.surfacePrimaryText.opacity(0.08), location: 1),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
            }
    }

    // MARK: Who

    /// The account identifier: their photo ringed in the business's colours
    /// with its mark pinned on, their name, one quiet line, and the menu.
    private var header: some View {
        HStack(spacing: SessionsSpacing.md) {
            accountLink { photo }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                accountLink {
                    // While it loads, a stand-in the redaction draws as a bar.
                    Text(verbatim: summary?.person.name ?? String(repeating: "X", count: 14))
                        .font(SessionsTypography.rowTitleStrong)
                        .foregroundStyle(brand.surfacePrimaryText)
                        .lineLimit(1)
                        .redacted(reason: summary == nil ? .placeholder : [])
                        .contentShape(Rectangle().inset(by: -4))
                }
                .accessibilityLabel(L10n.homeAccountTitle(businessName))
                .accessibilityValue(summary?.person.name ?? "")
                .accessibilityAddTraits(.isHeader)
                detailLine
            }
            Spacer(minLength: 0)
            if actions.onSignOut != nil { menu }
        }
    }

    /// Leads to their account when there is one to go to; on the account
    /// itself, the same content, plain — not a greyed-out disabled button.
    @ViewBuilder
    private func accountLink(@ViewBuilder _ content: () -> some View) -> some View {
        if let open = actions.onOpenAccount {
            Button(action: open, label: content).buttonStyle(.plain)
        } else {
            content()
        }
    }

    /// Their photo, plain, with the business's mark pinned to its foot:
    /// this is them, at this business. No ring — at this size it read as a
    /// stray crescent of colour.
    private var photo: some View {
        Group {
            if let person = summary?.person {
                Avatar(name: person.name, url: person.avatarURL, thumbHash: person.avatarThumbHash, size: photoSize - 4)
            } else {
                // Loading: the photo's place in skeleton ink, not a "?".
                SkeletonView(cornerRadius: \.nested.sm)
                    .frame(width: photoSize - 4, height: photoSize - 4)
                    .clipShape(Circle())
            }
        }
        .overlay(alignment: .bottomTrailing) {
            Avatar(name: businessName, url: businessIconURL, size: 16, rounded: true, brandFill: true)
                .padding(1.5)
                .background(brand.surfacePrimaryBackground, in: RoundedRectangle(cornerRadius: brand.radii.nested.xs, style: .continuous))
                .offset(x: SessionsSpacing.xs, y: SessionsSpacing.xs)
        }
        .accessibilityHidden(true)
    }

    /// Whose account this is: Sessions, by its mark.
    private var detailLine: some View {
        HStack(spacing: SessionsSpacing.xs) {
            SessionsMarkTile(size: 12)
                .grayscale(1)
                .opacity(0.7)
                .accessibilityHidden(true)
            Text(L10n.string("homeAccount.accountLink"))
                .font(SessionsTypography.caption.weight(.semibold))
                .foregroundStyle(brand.surfacePrimaryTextSubdued)
                .lineLimit(1)
        }
        .redacted(reason: summary == nil ? .placeholder : [])
    }

    /// The account's actions, Sign out last: small and round, so the way out
    /// is one tap further than their own name.
    private var menu: some View {
        Menu {
            // The same on every identifier: Account settings, Add a passkey
            // while they have none, then Sign out.
            // Their account itself is the name the menu sits beside.
            if let settings = actions.onOpenSettings {
                Button(action: settings) {
                    Label(L10n.string("homeAccount.menu.settings"), systemImage: "gearshape")
                }
            }
            if let addPasskey = actions.onAddPasskey {
                Button(action: addPasskey) {
                    Label(SessionsPasskeyOfferStrip.menuTitle, systemImage: "person.badge.key")
                }
            }
            Divider()
            if let signOut = actions.onSignOut {
                Button(role: .destructive, action: signOut) {
                    Label(L10n.string("homeAccount.menu.signOut"), systemImage: "rectangle.portrait.and.arrow.right")
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.bold))
                .foregroundStyle(brand.surfacePrimaryText)
                .frame(width: menuSize, height: menuSize)
                .background(neutralFill, in: Circle())
                // A 44pt target around the smaller circle.
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(L10n.string("homeAccount.menu"))
    }

    // MARK: Next

    /// "Next" with Book more at its end, then a place or two, then "+N more
    /// booked".
    private var nextBand: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.xxs) {
            HStack {
                Text(L10n.string("homeAccount.nextEyebrow"))
                    .font(SessionsTypography.captionSmall.weight(.bold))
                    .textCase(.uppercase)
                    .tracking(0.6)
                    .foregroundStyle(brand.surfacePrimaryTextSubdued)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                // Everything booked, counted, when there is more than the
                // card lists: a link of its own in the heading.
                if let summary, summary.upcoming.count > maxNextRows {
                    Button(action: actions.onOpenBookings ?? actions.onOpenSchedule) {
                        HStack(spacing: 2) {
                            Text(L10n.homeAccountAllBooked(summary.upcoming.count))
                            Image(systemName: "chevron.right")
                                .imageScale(.small)
                                .foregroundStyle(brand.surfacePrimaryTextSubdued)
                        }
                        .font(SessionsTypography.caption.weight(.semibold))
                        .foregroundStyle(brand.surfacePrimaryText)
                        .contentShape(Rectangle().inset(by: -10))
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, SessionsSpacing.sm)
                }
                // Not in the skeleton: it pops in once the card has loaded.
                if let summary {
                    Button(action: actions.onOpenSchedule) {
                        HStack(spacing: SessionsSpacing.xxs) {
                            Image(systemName: "plus").imageScale(.small)
                            Text(L10n.string(summary.next == nil ? "homeAccount.emptyAction" : "homeAccount.book"))
                        }
                        .font(SessionsTypography.caption.weight(.bold))
                        .foregroundStyle(brand.surfacePrimaryText)
                        .padding(.horizontal, SessionsSpacing.sm)
                        .padding(.vertical, SessionsSpacing.xxs)
                        .background(neutralFill, in: Capsule())
                        .contentShape(Capsule().inset(by: -8))
                    }
                    .buttonStyle(.plain)
                    .sessionsPopIn()
                    .transition(.opacity)
                }
            }
            if let summary {
                if summary.upcoming.isEmpty {
                    Button(action: actions.onOpenSchedule) {
                        bandRow(
                            leading: inviteTile(systemImage: "calendar.badge.plus"),
                            // A performance's buyer holds tickets: "No upcoming
                            // tickets", as its account schedule says.
                            title: vocabulary.saysTickets ? vocabulary.accountEmptyHeading : L10n.string("homeAccount.emptyTitle"),
                            detail: vocabulary.saysTickets ? vocabulary.accountEmptySubheading : L10n.string("homeAccount.emptyBody")
                        )
                    }
                    .buttonStyle(.plain)
                    .frame(height: band)
                    .transition(rowReveal(0))
                } else {
                    // Each place rises in after the one before as the card
                    // grows from its skeleton to fit them.
                    ForEach(Array(summary.upcoming.prefix(maxNextRows).enumerated()), id: \.element.id) { index, booking in
                        Button {
                            if let open = actions.onOpenSessionPreview {
                                open(booking.preview(zoom: zoomScope))
                            } else {
                                actions.onOpenSession(booking.sessionId, booking.title)
                            }
                        } label: { nextRow(booking) }
                            .buttonStyle(.plain)
                            .sessionZoomSource(booking.sessionId.rawValue)
                            .frame(height: band)
                            .transition(rowReveal(index))
                    }
                }
            } else {
                // As many rows as the card lists at most: most accounts have
                // two places booked, so the card holds its height through
                // the swap to the loaded one (and shrinks smoothly if not).
                ForEach(0..<maxNextRows, id: \.self) { _ in
                    HStack(spacing: SessionsSpacing.sm) {
                        SkeletonView(cornerRadius: \.nested.sm).frame(width: media, height: media)
                        VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                            SkeletonText(characters: 14, font: SessionsTypography.rowTitleStrong)
                            SkeletonText(characters: 20, font: SessionsTypography.caption)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(height: band)
                    .transition(.opacity)
                }
            }
        }
    }

    /// A loaded row's way in: a fade and a short rise, staggered by its
    /// place in the list; a plain fade under Reduce Motion.
    private func rowReveal(_ index: Int) -> AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(y: 6))
                .animation(SessionsMotion.reveal.delay(0.04 + Double(index) * 0.07)),
            removal: .opacity
        )
    }

    private func nextRow(_ booking: HomeAccountSummary.Booking) -> some View {
        HStack(spacing: SessionsSpacing.sm) {
            Group {
                if let cover = booking.coverURL {
                    RemoteImage(path: cover, base: assetBaseURL, thumbHash: booking.coverThumbHash)
                } else {
                    dateTile(booking.startAt)
                }
            }
            .frame(width: media, height: media)
            .clipShape(RoundedRectangle(cornerRadius: tileRadius, style: .continuous))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: SessionsSpacing.xxs) {
                Text(booking.title)
                    .font(SessionsTypography.rowTitleStrong)
                    .foregroundStyle(brand.surfacePrimaryText)
                    .lineLimit(1)
                // When, in the accent (it is what "up next" means), then the
                // seats they hold, on one line: what doesn't fit drops off,
                // the instructor first, then the seats.
                // When, then who teaches it (their face and name), then the
                // seats: what doesn't fit drops off, the seats first, then
                // the name (the face stays).
                ViewThatFits(in: .horizontal) {
                    meta(booking, chips: true, instructorName: true)
                    meta(booking, chips: false, instructorName: true)
                    meta(booking, chips: false, instructorName: false)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(nextAccessibilityLabel(booking))
        .accessibilityAddTraits(.isButton)
    }

    private func meta(_ booking: HomeAccountSummary.Booking, chips: Bool, instructorName: Bool) -> some View {
        HStack(spacing: SessionsSpacing.xs) {
            if let start = booking.startAt {
                Text(when(start))
                    .font(SessionsTypography.caption.weight(.bold))
                    .foregroundStyle(brand.accentTextColor)
                    .lineLimit(1)
            }
            if let name = booking.instructor {
                HStack(spacing: SessionsSpacing.xxs) {
                    Avatar(name: name, url: booking.instructorPhotoURL, thumbHash: booking.instructorThumbHash, size: 16)
                    if instructorName {
                        Text(name)
                            .font(SessionsTypography.caption)
                            .foregroundStyle(brand.surfacePrimaryTextSubdued)
                            .lineLimit(1)
                    }
                }
            }
            if chips {
                ForEach(Array(booking.chips.enumerated()), id: \.offset) { _, chip in
                    chipView(chip)
                }
            }
        }
        .fixedSize()
    }

    private func nextAccessibilityLabel(_ booking: HomeAccountSummary.Booking) -> String {
        var parts = [L10n.string("homeAccount.upNext"), booking.title]
        if let start = booking.startAt { parts.append(when(start)) }
        parts += booking.chips.map { chip in
            if case .more(let count) = chip { L10n.homeAccountMoreSeats(count) } else { chipLabel(chip) }
        }
        if let instructor = booking.instructor { parts.append(instructor) }
        return parts.joined(separator: ", ")
    }

    /// "Fri 4:30 PM", "ven. 16 h 30": the weekday and the time, on the
    /// device's clock (#4086), as the page's session rows below the card read,
    /// and in the app's language.
    private func when(_ start: Date) -> String {
        "\(start.formatted(onDeviceClock(SessionsDateFormat.style().weekday(.abbreviated)))) \(SessionsDateFormat.time(start, timeZone: .autoupdatingCurrent))"
    }

    /// A pass's or membership's dates read in the business's own time zone:
    /// they are policies on its clock.
    private func zoned(_ style: Date.FormatStyle) -> Date.FormatStyle {
        var style = style
        style.timeZone = timeZone
        return style
    }

    /// A booking's day and time read in the device's own zone, as every
    /// session time does (#4086).
    private func onDeviceClock(_ style: Date.FormatStyle) -> Date.FormatStyle {
        var style = style
        style.timeZone = .autoupdatingCurrent
        return style
    }

    /// No photo: the weekday over the day, neutral, so the accent stays on the time.
    private func dateTile(_ date: Date?) -> some View {
        VStack(spacing: 0) {
            if let date {
                Text(date.formatted(onDeviceClock(SessionsDateFormat.style().weekday(.abbreviated))).uppercased(with: SessionsDateFormat.locale))
                    .font(SessionsTypography.captionSmall.weight(.bold))
                Text(date.formatted(onDeviceClock(SessionsDateFormat.style().day())))
                    .font(SessionsTypography.rowTitleStrong.weight(.heavy))
            }
        }
        .foregroundStyle(brand.surfacePrimaryText)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(neutralFill)
    }

    private func chipLabel(_ chip: HomeAccountSummary.Chip) -> String {
        switch chip {
        case .spot(let label):
            label.allSatisfy(\.isNumber) ? L10n.homeAccountSpot(label) : label
        case .more(let count): L10n.homeAccountMore(count)
        case .tickets(let count): L10n.homeAccountTickets(count)
        case .waitlisted: L10n.string("homeAccount.waitlisted")
        }
    }

    private func chipView(_ chip: HomeAccountSummary.Chip) -> some View {
        HStack(spacing: SessionsSpacing.xxs) {
            if case .tickets = chip {
                Image(systemName: "ticket").imageScale(.small)
            }
            Text(chipLabel(chip))
        }
        .font(SessionsTypography.captionSmall.weight(.semibold))
        .foregroundStyle(brand.surfacePrimaryText)
        .padding(.horizontal, SessionsSpacing.xs)
        .padding(.vertical, SessionsSpacing.xxs / 2)
        .background(neutralFill, in: RoundedRectangle(cornerRadius: chipRadius, style: .continuous))
    }

    // MARK: What they hold

    /// Everything they hold, the one they would book with next first: each a
    /// small wallet chip, in one row that scrolls sideways once they outrun
    /// the card. Quieter than the next place above it. With nothing held,
    /// one dashed chip asks.
    /// The card's foot: what they hold, and their milestone beside it.
    private var showsFooter: Bool {
        guard let summary else { return true }
        return summary.showsPassBand || summary.milestone != nil
    }

    /// What they hold and their milestone on one line, so the card's right
    /// is never empty and the foot takes a single row.
    private var footer: some View {
        HStack(spacing: SessionsSpacing.md) {
            if summary?.showsPassBand ?? true {
                wallet
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .layoutPriority(1)
            }
            if let milestone = shownMilestone {
                if summary?.showsPassBand ?? false {
                    Divider().frame(height: 28)
                }
                // Its words are short and come whole: they take their room
                // before the pass's name, which trims instead (a long
                // challenge name stops at a third of the row).
                milestoneTile(milestone)
                    .frame(maxWidth: 150, alignment: .leading)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(2)
            }
        }
    }

    /// Their challenge or next milestone, in the foot's corner: a small
    /// ring, the count ("0/1", "3/5", "Goal met") and what it counts
    /// ("class", the challenge's name) — whole words, never a cut-off
    /// "Next milesto…". A lifetime milestone is named on a line above.
    private func milestoneTile(_ milestone: HomeAccountSummary.Milestone) -> some View {
        let ring: Color
        let label: String
        let unit: String
        switch milestone.source {
        case .challenge(_, let name, let accent):
            ring = CSSColor.parse(accent) ?? brand.accentColor
            label = name
            unit = name
        case .goal(let cadence):
            ring = brand.accentColor
            label = L10n.string(cadence == .week ? "goal.thisWeek" : "goal.thisMonth")
            unit = label
        case .lifetime:
            ring = brand.accentColor
            label = L10n.string("homeAccount.nextMilestone")
            unit = L10n.string(milestone.target == 1 ? "homeAccount.milestoneUnit.one" : "homeAccount.milestoneUnit.other")
        }
        let title: String = if milestone.complete {
            L10n.string("homeAccount.goalMet")
        } else {
            L10n.homeAccountFraction(done: milestone.shown, target: milestone.target)
        }
        return Button {
            if case .challenge(let id, _, _) = milestone.source {
                actions.onOpenChallenge(id)
            } else {
                showsMilestone = true
            }
        } label: {
            HStack(spacing: SessionsSpacing.xs) {
                ZStack {
                    Circle().stroke(ring.opacity(0.2), lineWidth: 3)
                    Circle()
                        .trim(from: 0, to: milestone.complete ? 1 : milestone.fraction)
                        .stroke(ring, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    if milestone.complete {
                        Circle().fill(ring)
                        Image(systemName: "checkmark")
                            .font(.system(size: 8, weight: .heavy))
                            .foregroundStyle(brand.accentOnColor)
                    }
                }
                .frame(width: milestoneRing, height: milestoneRing)
                VStack(alignment: .leading, spacing: 0) {
                    // A lifetime milestone says what it is above its count,
                    // so "0/1 class" beside a pass never reads as the
                    // pass's own count. (A challenge's count already
                    // carries its name.)
                    if case .lifetime = milestone.source {
                        Text(label)
                            .font(SessionsTypography.captionSmall)
                            .foregroundStyle(brand.surfacePrimaryTextSubdued)
                            .lineLimit(1)
                    }
                    // The count, then what it counts, on one line; a long
                    // challenge name trims at its end, the count never does.
                    (Text(title)
                        .fontWeight(.bold)
                        .foregroundStyle(brand.surfacePrimaryText)
                     + Text(verbatim: " ")
                     + Text(unit)
                        .foregroundStyle(brand.surfacePrimaryTextSubdued))
                        .font(SessionsTypography.caption)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
            .contentShape(Rectangle().inset(by: -6))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(progressAccessibilityLabel(milestone, label: label))
        .accessibilityAddTraits(.isButton)
    }

    private var wallet: some View {
        Group {
            if let summary {
                if let lead = summary.holdings.first {
                    // Everything they hold as one row: the lead, the rest
                    // fanned behind its art and counted as "+N more".
                    Button {
                        // One held: its own details. Several: the purchases.
                        if summary.holdings.count == 1, let open = actions.onOpenHolding {
                            open(lead.id)
                        } else {
                            actions.onOpenPurchases()
                        }
                    } label: {
                        passChip(lead, fanned: Array(summary.holdings.prefix(maxFannedArt)), more: summary.holdings.count - 1)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.string("homeAccount.wallet"))
                } else {
                    Button(action: actions.onOpenProducts) {
                        HStack(spacing: SessionsSpacing.sm) {
                            Image(systemName: "ticket")
                                .font(SessionsTypography.rowSubtitle)
                                .foregroundStyle(brand.accentTextColor)
                                .accessibilityHidden(true)
                            Text(L10n.string("homeAccount.passesTitle"))
                                .font(SessionsTypography.rowSubtitle.weight(.semibold))
                                .foregroundStyle(brand.surfacePrimaryText)
                            Text(L10n.string("homeAccount.passesBody"))
                                .font(SessionsTypography.caption)
                                .foregroundStyle(brand.surfacePrimaryTextSubdued)
                            Spacer(minLength: 0)
                        }
                        .lineLimit(1)
                        .padding(.horizontal, SessionsSpacing.sm)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .overlay {
                            RoundedRectangle(cornerRadius: tileRadius, style: .continuous)
                                .strokeBorder(brand.surfacePrimaryText.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        }
                        .contentShape(Rectangle())
                        .accessibilityElement(children: .combine)
                    }
                    .buttonStyle(.plain)
                }
            } else {
                SkeletonView(cornerRadius: \.nested.sm)
            }
        }
        .frame(height: chipHeight)
    }

    /// One thing they hold: its wallet card, its name, and what is left of it
    /// (or when it renews, ends or expires).
    private func passChip(_ holding: HomeAccountSummary.Holding, fanned: [HomeAccountSummary.Holding], more: Int) -> some View {
        HStack(spacing: SessionsSpacing.sm) {
            // The lead's wallet card, the next ones fanned out behind it
            // like cards in a wallet: each peeks a little higher and
            // smaller over the top edge, quieter, so the stack reads as one
            // object in a fixed box.
            ZStack(alignment: .top) {
                ForEach(Array(fanned.enumerated().reversed()), id: \.element.id) { index, card in
                    Group {
                        if index == 0 {
                            walletCard(card)
                        } else {
                            // Behind: the card's colours only, no mark.
                            walletCard(card).overlay(brand.surfacePrimaryText.opacity(0.08 * Double(index)))
                                .blur(radius: 0.6)
                        }
                    }
                    // The whole small card, scaled to the chip — never cropped,
                    // so its mark and meter stay as every other card has them.
                    .scaleEffect(36.0 / ProductMiniCard.Size.row.width)
                    .frame(width: 36, height: 23)
                    .clipShape(RoundedRectangle(cornerRadius: chipRadius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: chipRadius, style: .continuous)
                            .strokeBorder(brand.surfacePrimaryBackground, lineWidth: 1)
                    )
                    .scaleEffect(1 - CGFloat(index) * 0.12, anchor: .top)
                    .offset(y: -CGFloat(index) * 3)
                }
            }
            .frame(width: 36, height: 23)
            .padding(.top, CGFloat(max(0, fanned.count - 1)) * 3)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(holding.name)
                    .font(SessionsTypography.caption.weight(.semibold))
                    .foregroundStyle(brand.surfacePrimaryText)
                    .lineLimit(1)
                if holding.billingIssue {
                    Text(L10n.string("homeAccount.billingIssue"))
                        .font(SessionsTypography.captionSmall.weight(.semibold))
                        .foregroundStyle(Color.sessionsCriticalText)
                        .lineLimit(1)
                } else if let counted = holding.counted {
                    (Text(L10n.homeAccountLeft(counted.left))
                        .foregroundStyle(brand.accentTextColor)
                        .fontWeight(.bold)
                     + Text(holdingDetail(holding).map { " · \($0)" } ?? ""))
                        .font(SessionsTypography.captionSmall)
                        .foregroundStyle(brand.surfacePrimaryTextSubdued)
                        .monospacedDigit()
                        .lineLimit(1)
                        .accessibilityLabel(
                            ([holding.countIsOfTotal
                                ? "\(L10n.homeAccountLeft(counted.left)), \(L10n.homeAccountProgress(done: counted.left, target: counted.total))"
                                : L10n.homeAccountLeft(counted.left)]
                             + [holdingDetail(holding)].compactMap { $0 })
                                .joined(separator: ", ")
                        )
                } else if let detail = holdingDetail(holding) {
                    Text(detail)
                        .font(SessionsTypography.captionSmall)
                        .foregroundStyle(brand.surfacePrimaryTextSubdued)
                        .lineLimit(1)
                }
            }
            // "+2 more" right after the name and what is left, the room
            // after it is the row's slack — never the name's.
            if more > 0 {
                Text(L10n.homeAccountMore(more))
                    .accessibilityLabel(L10n.homeAccountMorePasses(more))
                    .font(SessionsTypography.captionSmall.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(brand.surfacePrimaryTextSubdued)
                    .padding(.horizontal, SessionsSpacing.xs)
                    .padding(.vertical, SessionsSpacing.xxs / 2)
                    .background(neutralFill, in: RoundedRectangle(cornerRadius: chipRadius, style: .continuous))
                    .fixedSize()
            }
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// A band's row: a fixed-size leading mark and two short lines.
    private func bandRow(leading: some View, title: String, detail: String) -> some View {
        HStack(spacing: SessionsSpacing.sm) {
            leading.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: SessionsSpacing.xxs) {
                Text(title)
                    .font(SessionsTypography.rowSubtitle.weight(.semibold))
                    .foregroundStyle(brand.surfacePrimaryText)
                    .lineLimit(1)
                Text(detail)
                    .font(SessionsTypography.caption)
                    .foregroundStyle(brand.surfacePrimaryTextSubdued)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// Nothing booked: a dashed tile holding the place the class would take.
    private func inviteTile(systemImage: String) -> some View {
        Image(systemName: systemImage)
            .font(SessionsTypography.rowTitleStrong)
            .foregroundStyle(brand.accentTextColor)
            .frame(width: media, height: media)
            .overlay {
                RoundedRectangle(cornerRadius: tileRadius, style: .continuous)
                    .strokeBorder(brand.surfacePrimaryText.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
    }

    /// The product as its small card: its own art or the business's accent,
    /// the business's mark at its leading edge, and a meter of what's left.
    private func walletCard(_ holding: HomeAccountSummary.Holding) -> some View {
        let kind: ProductCardKind = switch holding.kind {
        case .pass: .pass
        case .membership: .membership
        case .giftCard: .giftCard
        }
        return ProductMiniCard(
            kind: kind,
            issuer: ProductCardIssuer(name: businessName, iconURL: businessIconURL ?? appIssuer?.iconURL),
            artURL: HomeAssetURL.resolve(holding.imageURL, base: assetBaseURL),
            remaining: holding.counted.map { Double($0.left) / Double(max(1, $0.total)) },
            total: holding.counted.map(\.total)
        )
    }

    private func holdingDetail(_ holding: HomeAccountSummary.Holding) -> String? {
        let style = zoned(SessionsDateFormat.style().month(.abbreviated).day())
        switch holding.kind {
        case .giftCard:
            return holding.balanceRemaining.map { L10n.homeAccountGiftBalance(Money.format($0, currencyCode: currencyCode)) }
        case .membership:
            // A hold is the membership's state while it runs or is still to
            // come: it says so instead of the renewal it has already moved.
            let date: String? = if let hold = holding.hold {
                switch hold.state() {
                case .running(let lastDay):
                    String(localized: "homeAccount.onHoldUntil \(lastDay.formatted(style))", table: "HomeBlocks", bundle: .module)
                case .scheduled(let from, let lastDay):
                    String(localized: "homeAccount.holdScheduled \(from.formatted(style)) \(lastDay.formatted(style))", table: "HomeBlocks", bundle: .module)
                case .openEnded:
                    String(localized: "homeAccount.onHold", table: "HomeBlocks", bundle: .module)
                }
            } else if let ends = holding.endsAt {
                L10n.homeAccountEnds(ends.formatted(style))
            } else if let renews = holding.renewsAt {
                L10n.homeAccountRenews(renews.formatted(style))
            } else {
                nil
            }
            // Reached only without a count: an unlimited membership says so.
            let unlimited = L10n.string("homeAccount.unlimited")
            return date.map { "\(unlimited) · \($0)" } ?? unlimited
        case .pass:
            let expires = holding.expiresAt.map { L10n.homeAccountExpires($0.formatted(style)) }
            // An unlimited pass says so, as an unlimited membership does.
            guard holding.isUnlimitedPass else { return expires }
            let unlimited = L10n.string("homeAccount.unlimited")
            return expires.map { "\(unlimited) · \($0)" } ?? unlimited
        }
    }

    private func progressAccessibilityLabel(_ milestone: HomeAccountSummary.Milestone, label: String) -> String {
        var parts = [label, L10n.homeAccountProgress(done: milestone.done, target: milestone.target)]
        parts.append(milestone.complete ? L10n.string("homeAccount.goalMet") : L10n.homeAccountToGo(milestone.toGo))
        return parts.joined(separator: ", ")
    }
}

public extension View {
    /// Seats the home account card under the business's profile header: in
    /// by the page gutter, in the blocks' own rhythm, just below the header's
    /// calls to action (the header's words sit on the page, so there is no
    /// cover foot for it to ride over).
    func homeAccountCardSeat() -> some View {
        padding(.horizontal, SessionsSpacing.lg)
    }
}

private extension LoadStatus {
    var loadedValue: Value? {
        if case .loaded(let value) = self { return value }
        return nil
    }

    var isFailed: Bool {
        if case .failed = self { return true }
        return false
    }
}

// MARK: - Copy

extension L10n {
    static func homeAccountTitle(_ business: String) -> String {
        String(localized: "homeAccount.title \(business)", table: "HomeBlocks", bundle: .module)
    }

    static func homeAccountSpot(_ label: String) -> String {
        String(localized: "homeAccount.spot \(label)", table: "HomeBlocks", bundle: .module)
    }

    static func homeAccountMore(_ count: Int) -> String {
        String(localized: "homeAccount.more \(count)", table: "HomeBlocks", bundle: .module)
    }

    /// "+2", spoken: what the more are.
    static func homeAccountMoreSeats(_ count: Int) -> String {
        String(localized: "homeAccount.moreSeats \(count)", table: "HomeBlocks", bundle: .module)
    }

    static func homeAccountAllBooked(_ count: Int) -> String {
        String(localized: "homeAccount.allBooked \(count)", table: "HomeBlocks", bundle: .module)
    }

    static func homeAccountMorePasses(_ count: Int) -> String {
        String(localized: "homeAccount.morePasses \(count)", table: "HomeBlocks", bundle: .module)
    }

    static func homeAccountTickets(_ count: Int) -> String {
        String(localized: "homeAccount.tickets \(count)", table: "HomeBlocks", bundle: .module)
    }

    static func homeAccountLeft(_ count: Int) -> String {
        String(localized: "homeAccount.left \(count)", table: "HomeBlocks", bundle: .module)
    }

    static func homeAccountToGo(_ count: Int) -> String {
        String(localized: "homeAccount.toGo \(count)", table: "HomeBlocks", bundle: .module)
    }

    /// "Next milestone: 5" — under the milestone sheet's headline.
    static func milestoneNextAt(_ target: Int) -> String {
        String(localized: "milestone.nextAt \(target)", table: "HomeBlocks", bundle: .module)
    }

    /// "3/5": the milestone's count, compact.
    static func homeAccountFraction(done: Int, target: Int) -> String {
        String(localized: "homeAccount.fraction \(done) \(target)", table: "HomeBlocks", bundle: .module)
    }

    static func homeAccountProgress(done: Int, target: Int) -> String {
        String(localized: "homeAccount.progress \(done) \(target)", table: "HomeBlocks", bundle: .module)
    }

    static func homeAccountGiftBalance(_ amount: String) -> String {
        String(localized: "homeAccount.giftBalance \(amount)", table: "HomeBlocks", bundle: .module)
    }

    static func homeAccountRenews(_ date: String) -> String {
        String(localized: "homeAccount.renews \(date)", table: "HomeBlocks", bundle: .module)
    }

    static func homeAccountEnds(_ date: String) -> String {
        String(localized: "homeAccount.ends \(date)", table: "HomeBlocks", bundle: .module)
    }

    static func homeAccountExpires(_ date: String) -> String {
        String(localized: "homeAccount.expires \(date)", table: "HomeBlocks", bundle: .module)
    }
}
