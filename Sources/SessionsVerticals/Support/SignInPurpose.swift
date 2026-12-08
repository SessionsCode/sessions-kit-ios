import Foundation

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

    public init(heading: String, reason: String) {
        self.heading = heading
        self.reason = reason
    }

    /// Booking an appointment, a session, or tickets.
    public static func book(_ what: String, on date: Date? = nil, with business: String?) -> SignInPurpose {
        var subject = what
        if let date {
            subject = String(
                format: L10n.string("signIn.purpose.on %@ %@"),
                subject,
                // "Tue, Sep 22, 2:00 PM" — no year, as the web's reads.
                date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute())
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
