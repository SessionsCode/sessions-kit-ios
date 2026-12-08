#if canImport(UIKit)
import Foundation
import Observation
import SwiftUI
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels
import SessionsVerticals

/// Where the viewer's session stands.
public enum BuyerPhase: Sendable, Hashable {
    case launching
    case anonymous
    case signedIn(user: BuyerUser)

    public var isLaunching: Bool {
        if case .launching = self { return true }
        return false
    }
}

/// The signed-in person, as `MeSummaryQuery` reads them.
public struct BuyerUser: Hashable, Sendable {
    public let id: ID
    public let email: String
    public let name: String?
    public var photoURL: URL?
    public var photoThumbHash: String?

    public init(id: ID, email: String, name: String?, photoURL: URL? = nil, photoThumbHash: String? = nil) {
        self.id = id
        self.email = email
        self.name = name
        self.photoURL = photoURL
        self.photoThumbHash = photoThumbHash
    }

    /// `user` from a `MeSummary` answer, its photo resolved against `origin`.
    public init(_ user: MeSummaryQuery.Data.Me.User, origin: URL) {
        self.init(
            id: user.id,
            email: user.email ?? "",
            name: user.name.full,
            photoURL: user.avatar?.url.flatMap { URL(string: $0, relativeTo: origin)?.absoluteURL },
            photoThumbHash: user.avatar?.thumbhash
        )
    }
}

/// Describes what triggered a sign-in request so we can resume the flow
/// after the user is authenticated.
public enum BuyerSignInIntent: Identifiable, Hashable, Sendable {
    case browse
    case mySessions
    case register(sessionId: ID, handle: String, title: String)
    /// A purchase flow's own reason — "Sign in to book …" — which the
    /// sheet shows, since the button that raised it keeps its label.
    case purpose(SignInPurpose)

    public var id: String {
        switch self {
        case .browse: return "browse"
        case .mySessions: return "mySessions"
        case .register(let id, _, _): return "register-\(id.rawValue)"
        case .purpose(let purpose): return "purpose-\(purpose.heading)-\(purpose.reason)"
        }
    }

    /// What the sign-in sheet says it's for, if anything.
    public var purpose: SignInPurpose? {
        switch self {
        case .purpose(let purpose): return purpose
        case .register(_, _, let title): return .book(title, with: nil)
        case .browse, .mySessions: return nil
        }
    }
}

/// Everything the shared buyer screens need from the app that draws them —
/// the white label, or a business's own app through Sessions Kit: its
/// client, the business, who is signed in and how to sign them in or out.
///
/// The same shape as `VerticalsHost` and `AccountHost`: the app builds one,
/// injects it with `.environment(host)`, and the screens reach back through
/// it instead of importing app types. Every read is a closure over the app's
/// own observable session, so a view that reads it follows it.
@MainActor
@Observable
public final class BuyerHost {
    /// The public-schema client for `go.sessions.*/api/graphql`.
    public let client: GraphQLClient
    /// The Sessions Go origin, which host-relative photos and the session
    /// page's share link resolve against.
    public let origin: URL
    /// Whether the app keeps the Lock Screen and the next-booking widget in
    /// step with the account. Only an app with those surfaces does.
    public let updatesBookingSurfaces: Bool
    /// The app's Siri, Shortcuts and Spotlight hooks for the session page,
    /// or nil for an app that declares none.
    public let sessionIntents: SessionPageIntents?

    @ObservationIgnored private let readHandle: @MainActor () -> String
    @ObservationIgnored private let readPhase: @MainActor () -> BuyerPhase
    @ObservationIgnored private let signIn: @MainActor (BuyerSignInIntent, (@MainActor () -> Void)?) -> Void
    @ObservationIgnored private let makeSignInView: @MainActor (SignInPurpose?) -> AnyView
    @ObservationIgnored private let endSession: @MainActor () async -> Void
    @ObservationIgnored private let bookingsDidChange: @MainActor () -> Void
    @ObservationIgnored private let didBook: @MainActor (BuyerBookingEvent) -> Void
    @ObservationIgnored private let didPurchase: @MainActor (BuyerPurchaseEvent) -> Void

    public init(
        client: GraphQLClient,
        origin: URL,
        handle: @escaping @MainActor () -> String,
        phase: @escaping @MainActor () -> BuyerPhase,
        requestSignIn: @escaping @MainActor (BuyerSignInIntent, (@MainActor () -> Void)?) -> Void,
        signInView: @escaping @MainActor (SignInPurpose?) -> AnyView,
        signOut: @escaping @MainActor () async -> Void,
        bookingsChanged: @escaping @MainActor () -> Void = {},
        booked: @escaping @MainActor (BuyerBookingEvent) -> Void = { _ in },
        purchased: @escaping @MainActor (BuyerPurchaseEvent) -> Void = { _ in },
        updatesBookingSurfaces: Bool = false,
        sessionIntents: SessionPageIntents? = nil
    ) {
        self.client = client
        self.origin = origin
        self.readHandle = handle
        self.readPhase = phase
        self.signIn = requestSignIn
        self.makeSignInView = signInView
        self.endSession = signOut
        self.bookingsDidChange = bookingsChanged
        self.didBook = booked
        self.didPurchase = purchased
        self.updatesBookingSurfaces = updatesBookingSurfaces
        self.sessionIntents = sessionIntents
    }

    /// The business the screens are for, normalized.
    public var handle: String { readHandle() }
    public var phase: BuyerPhase { readPhase() }

    public var currentUser: BuyerUser? {
        if case .signedIn(let user) = phase { return user }
        return nil
    }

    public var isSignedIn: Bool { currentUser != nil }

    /// Presents the app's sign-in sheet, then runs `then` once the viewer is
    /// signed in and the sheet has gone — never if they dismiss it instead.
    public func requestSignIn(_ intent: BuyerSignInIntent = .browse, then: (@MainActor () -> Void)? = nil) {
        signIn(intent, then)
    }

    /// The app's sign-in sheet, for a flow that presents its own.
    public func signInView(purpose: SignInPurpose?) -> AnyView {
        makeSignInView(purpose)
    }

    public func signOut() async {
        await endSession()
    }

    /// Something booked or cancelled: the app re-reads what it keeps of the
    /// viewer's bookings (Spotlight, Siri).
    public func bookingsChanged() {
        bookingsDidChange()
    }

    /// A place was booked (or a waitlist joined) on a session.
    public func booked(_ event: BuyerBookingEvent) {
        didBook(event)
    }

    /// A product was bought.
    public func purchased(_ event: BuyerPurchaseEvent) {
        didPurchase(event)
    }
}

/// A place booked from a buyer screen.
public struct BuyerBookingEvent: Sendable, Hashable {
    /// The booking, once the session's page has re-read it.
    public let bookingID: ID?
    public let sessionID: ID
    public let title: String
    public let startAt: Date?
    /// Joined the waitlist rather than holding a place.
    public let waitlisted: Bool
}

/// A product bought from a buyer screen.
public struct BuyerPurchaseEvent: Sendable, Hashable {
    public let productID: ID
    public let productName: String
}

/// What the session page tells Siri, Shortcuts and Spotlight, for an app that
/// declares the shared App Intents. Sessions Kit leaves it out: a business's
/// own app declares none of Sessions' intents.
@MainActor
public struct SessionPageIntents {
    /// Marks the page's session as on screen (a `userActivity`), drawn
    /// behind the page.
    public var onscreen: @MainActor (SessionPageIntentInfo?) -> AnyView
    /// The session loaded and was seen.
    public var viewed: @MainActor (SessionPageIntentInfo) -> Void
    /// Whether a Siri "book" intent asked for this session's booking flow,
    /// taking the request.
    public var consumeBookingRequest: @MainActor (ID) -> Bool
    /// Whether the Lock Screen's QR button asked for this session's check-in
    /// code, taking the request.
    public var consumeCheckInRequest: @MainActor (ID) -> Bool
    /// The booking flow opened.
    public var startedBooking: @MainActor (SessionPageIntentInfo) -> Void
    /// The viewer's place was cancelled.
    public var cancelled: @MainActor (SessionPageIntentInfo, SessionPageCancelledBooking) -> Void

    public init(
        onscreen: @escaping @MainActor (SessionPageIntentInfo?) -> AnyView,
        viewed: @escaping @MainActor (SessionPageIntentInfo) -> Void,
        consumeBookingRequest: @escaping @MainActor (ID) -> Bool,
        consumeCheckInRequest: @escaping @MainActor (ID) -> Bool = { _ in false },
        startedBooking: @escaping @MainActor (SessionPageIntentInfo) -> Void,
        cancelled: @escaping @MainActor (SessionPageIntentInfo, SessionPageCancelledBooking) -> Void
    ) {
        self.onscreen = onscreen
        self.viewed = viewed
        self.consumeBookingRequest = consumeBookingRequest
        self.consumeCheckInRequest = consumeCheckInRequest
        self.startedBooking = startedBooking
        self.cancelled = cancelled
    }
}

/// The loaded session, as the app's intents describe it.
public struct SessionPageIntentInfo: Sendable, Hashable {
    public let id: String
    public let title: String
    /// The class it is a date of; nil when the session didn't say.
    public let activityName: String?
    public let startDate: Date
    public let endDate: Date?
    public let businessName: String
    public let businessHandle: String
    public let locationName: String?
    /// `Session.availability`: open, fewLeft, lastSpot or soldOut.
    public let availability: String?
    public let cost: Int
    public let currencyCode: String?
    public let waitlistEnabled: Bool
    public let timeZone: TimeZone?
    public let url: URL
}

/// The place a cancel gave up.
public struct SessionPageCancelledBooking: Sendable, Hashable {
    public let id: ID
    public let waitlisted: Bool
    public let waitlistPosition: Int?
    public let places: Int
}
#endif
