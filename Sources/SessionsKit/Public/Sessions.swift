import Foundation
import Observation
import SwiftUI

/// Your app's connection to one Sessions business: who is signed in, and the
/// ways to sign them in or out.
///
/// Read it from any view inside `.sessions(…)`:
///
/// ```swift
/// @Environment(\.sessionsKit) private var kit
///
/// Button("Sign in") { kit.signIn() }
///     .disabled(kit.user != nil)
/// ```
///
/// A UIKit app configures the kit once at launch with
/// ``configure(business:theme:applePayMerchantID:)`` and shows its screens
/// through ``SessionsViewController``.
@MainActor
@Observable
public final class Sessions {
    /// The business handle, normalized: lowercased, without the `@`. Empty
    /// when no valid business is configured (the elements then draw nothing).
    public let business: String

    /// The signed-in person, or nil while signed out (and while the kit is
    /// still reading the keychain at launch).
    public var user: SessionsUser? {
        #if canImport(UIKit)
        account?.user
        #else
        nil
        #endif
    }

    /// The configuration this connection was made for: its theme dresses
    /// what ``handle(url:)`` opens.
    @ObservationIgnored let configuration: KitConfiguration

    #if canImport(UIKit)
    /// The business's session — tokens, sign-in, events — shared by every
    /// connection to it. Nil without a valid business.
    @ObservationIgnored let account: KitAccount?
    #endif

    #if canImport(UIKit)
    init(configuration: KitConfiguration, account: KitAccount?) {
        self.configuration = configuration
        self.account = account
        self.business = account?.business ?? ""
    }
    #else
    init(configuration: KitConfiguration) {
        self.configuration = configuration
        self.business = configuration.handle ?? ""
    }
    #endif

    /// Asks the person to sign in, with the kit's own sign-in sheet (an
    /// emailed code; no password, no passkey), over whatever is on screen.
    /// Does nothing when they already are.
    public func signIn() {
        #if canImport(UIKit)
        guard let account, account.user == nil else { return }
        account.requestSignIn(.browse, then: nil, theme: account.resolvedTheme(configuration.theme ?? .business))
        #endif
    }

    /// Signs the person out of Sessions in your app, ending the session on
    /// the server (or as soon as the device is next online). A session your
    /// app handed in with ``setAuthToken(_:)`` is only forgotten here: your
    /// app owns it.
    public func signOut() async {
        #if canImport(UIKit)
        await account?.signOut()
        #endif
    }

    /// Signs in with a Sessions session token your own backend obtained,
    /// for an app with its own login (the web embeds' `auth` attribute).
    ///
    /// The token stays yours: the kit sends it as it is and never renews it
    /// (a token renews only once, so renewing would spend your copy and sign
    /// the person out everywhere else). When it expires or the server refuses
    /// it, the kit forgets it and shows the person signed out; hand in a
    /// fresh one. The same token again changes nothing. Nil forgets it, and
    /// anything the kit kept for that person, on this device only, without
    /// asking the server to end it.
    public func setAuthToken(_ token: String?) async {
        #if canImport(UIKit)
        await account?.setAuthToken(token)
        #endif
    }

    /// Hands the kit a URL your app was opened with. Returns true when it
    /// opened something: a link to one of this business's sessions (in the
    /// session sheet), a team or family invite, or a page of the person's
    /// account with the business. Every URL's campaign labels (`utm_*`, ad
    /// click IDs) are kept either way, so a booking made afterwards is
    /// credited to that campaign.
    @discardableResult
    public func handle(url: URL) -> Bool {
        #if canImport(UIKit)
        guard let account else { return false }
        return account.handle(url, theme: configuration.theme ?? .business)
        #else
        return false
        #endif
    }

    // MARK: - Configuration

    /// Configures the kit for a UIKit app (or a SwiftUI app that prefers
    /// code at launch to the Info.plist). Call it once, before showing a
    /// ``SessionsViewController``; `.sessions(…)` on a view still overrides it.
    ///
    /// - Parameters:
    ///   - business: The business's Sessions handle, with or without `@`.
    ///     Nil reads `SessionsBusiness` from the Info.plist.
    ///   - theme: Where the screens take their look from.
    ///   - applePayMerchantID: Your Apple Pay merchant ID, to offer Apple Pay
    ///     at checkout. Nil reads `SessionsApplePayMerchantID`, else leaves
    ///     Apple Pay off.
    public static func configure(
        business: String? = nil,
        theme: SessionsTheme = .business,
        applePayMerchantID: String? = nil
    ) {
        configured = KitConfiguration(business: business, theme: theme, applePayMerchantID: applePayMerchantID)
    }

    /// What ``configure(business:theme:applePayMerchantID:)`` set.
    static var configured: KitConfiguration?

    /// One connection per configuration, sharing one session per business.
    private static var connections: [KitConfiguration: Sessions] = [:]
    /// Configurations already reported as missing or invalid, so each is
    /// logged once.
    private static var reported: Set<String> = []

    /// The connection for `configuration` — `.sessions(…)` layers over
    /// `configure(…)` over the Info.plist.
    static func connection(for configuration: KitConfiguration?) -> Sessions {
        let resolved = resolve(configuration)
        if let existing = connections[resolved] { return existing }
        reportIfUnusable(resolved)
        #if canImport(UIKit)
        let account = resolved.handle.map { KitAccount.shared(business: $0, environment: .launch()) }
        let connection = Sessions(configuration: resolved, account: account)
        #else
        let connection = Sessions(configuration: resolved)
        #endif
        connections[resolved] = connection
        return connection
    }

    /// The layers in force, innermost first.
    static func resolve(_ configuration: KitConfiguration?) -> KitConfiguration {
        (configuration ?? KitConfiguration())
            .over(configured)
            .over(KitConfiguration.mainBundle)
    }

    /// Says once, in the console, why the elements draw nothing. Never
    /// throws: a host app must not crash over its configuration.
    private static func reportIfUnusable(_ configuration: KitConfiguration) {
        let message: String
        switch configuration.business {
        case .handle: return
        case .invalid(let raw):
            message = "Sessions Kit: \"\(raw)\" is not a business handle, so its elements draw nothing."
        case nil:
            message = "Sessions Kit: no business, so its elements draw nothing. Add SessionsBusiness to your Info.plist or pass .sessions(business:)."
        }
        guard reported.insert(message).inserted else { return }
        print(message)
    }
}

/// The person signed in to Sessions in your app.
public struct SessionsUser: Hashable, Sendable, Identifiable {
    /// Their Sessions user ID.
    public let id: String
    /// The email they sign in with, when their account has one.
    public let email: String?
    /// Their full name, when they've given one.
    public let name: String?
}

/// A place booked through the kit on a class or event, or its waitlist
/// joined — reported by the `.sessions(…)` business it was booked with.
public struct SessionsBooking: Hashable, Sendable, Identifiable {
    /// The session (class or event) booked.
    public let sessionID: String
    /// The booking's ID, once the kit has read it back.
    public let bookingID: String?
    /// What it's called, as the person saw it.
    public let title: String
    /// When it starts.
    public let startsAt: Date?
    /// Joined the waitlist rather than holding a place.
    public let isWaitlisted: Bool

    /// The booking's ID, else the session's.
    public var id: String { bookingID ?? sessionID }
}

/// A product bought through the kit: a pass, membership, gift card or item.
public struct SessionsPurchase: Hashable, Sendable, Identifiable {
    /// The product's ID.
    public let productID: String
    /// What it's called, as the person saw it.
    public let productName: String

    /// The product's ID.
    public var id: String { productID }
}

// MARK: - Environment

public extension EnvironmentValues {
    /// The Sessions connection this view is inside: the business of the
    /// nearest `.sessions(…)`, else ``Sessions/configure(business:theme:applePayMerchantID:)``'s,
    /// else the Info.plist's `SessionsBusiness`.
    var sessionsKit: Sessions {
        get {
            if let kit = self[SessionsKitKey.self] { return kit }
            // Views read the environment on the main actor.
            let configuration = kitConfiguration
            return MainActor.assumeIsolated { Sessions.connection(for: configuration) }
        }
        set { self[SessionsKitKey.self] = newValue }
    }
}

private struct SessionsKitKey: EnvironmentKey {
    static let defaultValue: Sessions? = nil
}
