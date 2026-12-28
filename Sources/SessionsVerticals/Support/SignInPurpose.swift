import Foundation
import SessionsDesignSystem

/// Why the viewer is being asked to sign in — shown in the sign-in sheet, the
/// way the web's sheet names its purpose ("Sign in to book") and says what it
/// is for ("Sign in with your Sessions account to book Hair Appointments on
/// Tue, Sep 22 with Golden Hour Salon"). The buttons that raise it keep their
/// own label (Continue, Sign up), so this is the only place that says why.
public struct SignInPurpose: Sendable, Hashable {
    /// The sheet's title: "Sign in to book" / "…to join" / "…to buy".
    public let heading: String
    /// One sentence naming the account, the thing, and the business.
    public let reason: String
    /// An account a confirmation already asked for: the sheet opens on its
    /// code step, in create-account mode, for that address (or on its
    /// create-account form, when the code didn't go). Nil for every other
    /// sign-in.
    public let accountStart: SignInAccountStart?

    public init(heading: String, reason: String, accountStart: SignInAccountStart? = nil) {
        self.heading = heading
        self.reason = reason
        self.accountStart = accountStart
    }

    /// A guest who has just checked out tapped the confirmation's "Create
    /// account": the code went to the address they paid with (`start`), and
    /// the sheet says "Create a Sessions account to continue with Harbour
    /// Yoga." — the web's `continueBusinessCreateAccount`.
    public static func createAccount(continuingWith business: String?, start: SignInAccountStart) -> SignInPurpose {
        let reason: String
        if let business, !business.isEmpty {
            reason = String(format: L10n.string("signIn.purpose.createAccount %@"), business)
        } else {
            reason = L10n.string("signIn.purpose.createAccount")
        }
        return SignInPurpose(
            heading: L10n.string("signIn.purpose.createAccount.heading"),
            reason: reason,
            accountStart: start
        )
    }

    /// Booking an appointment, a session, or tickets.
    public static func book(_ what: String, on date: Date? = nil, with business: String?) -> SignInPurpose {
        var subject = what
        if let date {
            subject = String(
                format: L10n.string("signIn.purpose.on %@ %@"),
                subject,
                // "Tue, Sep 22, 2:00 PM" — no year, as the web's reads; a
                // comma, not a row's "·", inside the sentence.
                SessionsDateFormat.shortDayAndTimeInSentence(date)
            )
        }
        if let business, !business.isEmpty {
            subject = String(format: L10n.string("signIn.purpose.with %@ %@"), subject, business)
        }
        return SignInPurpose(
            heading: L10n.string("signIn.purpose.book.heading"),
            reason: String(format: L10n.string("signIn.purpose.book %@"), subject)
        )
    }

    /// Signing up for a league.
    public static func join(_ league: String, with business: String?) -> SignInPurpose {
        var subject = league
        if let business, !business.isEmpty {
            subject = String(format: L10n.string("signIn.purpose.with %@ %@"), subject, business)
        }
        return SignInPurpose(
            heading: L10n.string("signIn.purpose.join.heading"),
            reason: String(format: L10n.string("signIn.purpose.join %@"), subject)
        )
    }

    /// Buying a pass, membership, gift card, or product.
    public static func buy(_ product: String, from business: String?) -> SignInPurpose {
        var subject = product
        if let business, !business.isEmpty {
            subject = String(format: L10n.string("signIn.purpose.from %@ %@"), subject, business)
        }
        return SignInPurpose(
            heading: L10n.string("signIn.purpose.buy.heading"),
            reason: String(format: L10n.string("signIn.purpose.buy %@"), subject)
        )
    }
}

/// The account a guest asked for from a confirmation, and how asking went:
/// the address they checked out with, the name they gave (if the checkout
/// asked; never made up), and why the code didn't go, if it didn't.
public struct SignInAccountStart: Sendable, Hashable {
    public let email: String
    public let name: String?
    /// The server's (or the network's) reason the code wasn't sent; nil once
    /// it is on its way.
    public let error: String?

    public init(email: String, name: String?, error: String? = nil) {
        self.email = email
        self.name = name
        self.error = error
    }
}
