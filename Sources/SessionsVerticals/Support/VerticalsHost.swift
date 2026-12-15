import Foundation
import Observation
import SwiftUI
import SessionsGraphQL
import SessionsModels

/// What Stripe's payment sheet reported once it was dismissed.
public enum PaymentPresentation: Sendable, Equatable {
    case completed
    case canceled
    case failed(String)
}

/// A server-minted intent to confirm. Every charge is a direct charge on the
/// business's connected account in the business's own Stripe mode, so the key
/// is the one carried on what is being bought — never the platform key — and
/// the account is the one `checkout` minted the intent on.
public struct PaymentRequest: Sendable, Equatable {
    public let clientSecret: String
    public let publishableKey: String
    public let stripeAccountId: String?
    /// Under a test key, the test card the buyer chose to pay with. The app
    /// then confirms with it instead of presenting a card form; ignored
    /// under a live key.
    public var testCard: TestCard = .success
}

/// A server-minted SetupIntent to confirm — a new card collected without a
/// charge, on the business's connected account with its own key.
public struct SetupRequest: Sendable, Equatable {
    public let clientSecret: String
    public let publishableKey: String
    public let stripeAccountId: String?
}

/// Everything the per-business-type flows need from the app that hosts them.
///
/// The leagues, appointments and showtimes screens are shared by
/// `swift-blueprint` and `swift-go`, but each app owns its own session,
/// sign-in sheet and Stripe integration (the package does not link Stripe).
/// The app builds one host, injects it with `.environment(host)`, and the
/// shared screens reach back through it instead of importing app types.
@MainActor
@Observable
public final class VerticalsHost {
    /// The public-schema client for `go.sessions.*/api/graphql`.
    public let client: GraphQLClient
    /// The Sessions Go origin (`https://go.sessions.website`), used to build
    /// share links — a team invite is a web URL the invitee opens anywhere.
    public let webOrigin: URL
    /// ISO currency the business prices in. The public schema does not expose
    /// a business currency yet, so the apps pass the same `CAD` default their
    /// own cost formatting uses.
    public let currencyCode: String

    private let signedIn: @MainActor () -> Bool
    private let signIn: @MainActor (_ purpose: SignInPurpose?, _ then: @escaping @MainActor () -> Void) -> Void
    private let payment: @MainActor (PaymentRequest) async -> PaymentPresentation
    private let makeBusinessClient: (@MainActor (String) -> GraphQLClient)?
    private let setup: @MainActor (SetupRequest) async -> PaymentPresentation
    private let pushReminders: PushReminders?
    private let sendCreateAccount: (@MainActor (_ email: String, _ name: String?) async -> SignInAccountStart)?
    private let makeSignInView: (@MainActor (SignInPurpose) -> AnyView)?

    /// `pushReminders` is how the app's notification permission stands, and
    /// the one way to ask for it: the booked page's "Remind me before class"
    /// step reads the one and its Turn on runs the other. Nothing asks on its
    /// own — never at launch, never as a booking lands. Nil (the default, and
    /// the kit's) offers no such step.
    ///
    /// `sendCreateAccountCode` sends the code a confirmation's "Create
    /// account" asks for (`AuthClient.sendCreateAccountCode`): a host without
    /// it offers a guest no account. `signInView` is the app's sign-in sheet,
    /// for a confirmation to stack over itself — the app's own sheet hangs off
    /// its root and can't present while the confirmation's is up. Without it
    /// (Sessions Kit, which raises its sign-in over whatever is on screen),
    /// the offer goes through `requestSignIn`.
    public init(
        client: GraphQLClient,
        webOrigin: URL,
        currencyCode: String = "CAD",
        isSignedIn: @escaping @MainActor () -> Bool,
        requestSignIn: @escaping @MainActor (_ purpose: SignInPurpose?, _ then: @escaping @MainActor () -> Void) -> Void,
        presentPayment: @escaping @MainActor (PaymentRequest) async -> PaymentPresentation,
        presentSetup: (@MainActor (SetupRequest) async -> PaymentPresentation)? = nil,
        businessClient: (@MainActor (String) -> GraphQLClient)? = nil,
        pushReminders: PushReminders? = nil,
        sendCreateAccountCode: (@MainActor (_ email: String, _ name: String?) async -> SignInAccountStart)? = nil,
        signInView: (@MainActor (SignInPurpose) -> AnyView)? = nil
    ) {
        self.client = client
        self.webOrigin = webOrigin
        self.currencyCode = currencyCode
        self.signedIn = isSignedIn
        self.signIn = requestSignIn
        self.payment = presentPayment
        self.setup = presentSetup ?? { _ in .failed(L10n.string("checkout.error.generic")) }
        self.makeBusinessClient = businessClient
        self.pushReminders = pushReminders
        self.sendCreateAccount = sendCreateAccountCode
        self.makeSignInView = signInView
    }

    /// How the app's notification permission stands; nil in an app that
    /// sends no push, and nil with no viewer signed in: the device registers
    /// for push only with an account, so a buyer who checked out signed out
    /// is neither offered reminders nor told they're on.
    public func pushReminderStatus() async -> PushReminderStatus? {
        guard isSignedIn else { return nil }
        return await pushReminders?.status()
    }

    /// Shows the system's notification prompt — only ever from a tap on
    /// Turn on — and registers the device for push once it is allowed.
    /// Answers how the permission stands afterwards.
    public func requestPushReminders() async -> PushReminderStatus {
        await pushReminders?.request() ?? .declined
    }

    /// A client for one business's `/@handle/api/graphql`, for the mutations
    /// whose resolver reads the business from the route (marketing-email
    /// subscribe). Falls back to ``client`` for a host that supplies none.
    public func businessClient(handle: String) -> GraphQLClient {
        makeBusinessClient?(handle) ?? client
    }

    /// Whether a viewer is signed in. Reads the app's observable session, so a
    /// view that asks re-renders when the viewer signs in or out.
    public var isSignedIn: Bool { signedIn() }

    /// Presents the app's sign-in sheet — saying what it's for, when there's a
    /// `purpose` — then runs `then` once the viewer has signed in and the sheet
    /// has gone; never if they dismiss it instead.
    public func requestSignIn(for purpose: SignInPurpose? = nil, then: @escaping @MainActor () -> Void = {}) {
        signIn(purpose, then)
    }

    /// Whether a confirmation can offer a guest their Sessions account: the
    /// app sends create-account codes.
    public var offersGuestAccounts: Bool { sendCreateAccount != nil }

    /// A confirmation's "Create account", for a guest who just checked out
    /// with `email`: sends that address a create-account code (a sign-in code,
    /// when it already has an account), and answers the sign-in to open,
    /// already on its code step — or on its create-account form with the
    /// reason, when the code didn't go. Nil from a host that sends no codes.
    public func startCreateAccount(email: String, name: String?, business: String?) async -> SignInPurpose? {
        guard let sendCreateAccount else { return nil }
        let start = await sendCreateAccount(email, name)
        return .createAccount(continuingWith: business, start: start)
    }

    /// The app's sign-in sheet, for a flow to stack over its own sheet; nil
    /// from a host that raises its sign-in over whatever is on screen.
    public func signInView(for purpose: SignInPurpose) -> AnyView? {
        makeSignInView?(purpose)
    }

    /// Whether a flow stacks the app's sign-in over its own sheet
    /// (``signInView(for:)``) rather than asking the host to raise it.
    public var stacksSignIn: Bool { makeSignInView != nil }

    /// Runs `action` for a signed-in viewer — straight away, or after the
    /// sign-in sheet for one who isn't. The gate every purchase flow puts in
    /// front of its checkout: sign in *before* the price and payment form, and
    /// land in it afterwards with the selection intact, rather than tapping
    /// "Sign in to book" and then the button again.
    public func whenSignedIn(for purpose: SignInPurpose? = nil, _ action: @escaping @MainActor () -> Void) {
        if isSignedIn {
            action()
        } else {
            signIn(purpose, action)
        }
    }

    /// True while Stripe's own payment sheet stands over the app — never for
    /// a test-mode business, whose test card confirms without one. A
    /// checkout's progress steps aside while it does: the buyer is in
    /// Stripe's sheet, not waiting on ours.
    public private(set) var isPresentingPayment = false

    /// Presents Stripe for a server-minted intent.
    public func presentPayment(_ request: PaymentRequest) async -> PaymentPresentation {
        let showsSheet = !TestCard.isTestMode(publishableKey: request.publishableKey)
        if showsSheet { isPresentingPayment = true }
        defer { if showsSheet { isPresentingPayment = false } }
        return await payment(request)
    }

    /// Presents Stripe to collect a card against a server-minted SetupIntent.
    public func presentSetup(_ request: SetupRequest) async -> PaymentPresentation {
        let showsSheet = !TestCard.isTestMode(publishableKey: request.publishableKey)
        if showsSheet { isPresentingPayment = true }
        defer { if showsSheet { isPresentingPayment = false } }
        return await setup(request)
    }

    /// Formats an amount in subunits (cents) in the business currency.
    public func money(_ subunits: Int) -> String {
        Money.format(subunits, currencyCode: currencyCode)
    }

    /// Formats an amount, reading zero as "Free".
    public func moneyOrFree(_ subunits: Int) -> String {
        subunits == 0 ? L10n.string("common.free") : money(subunits)
    }
}
