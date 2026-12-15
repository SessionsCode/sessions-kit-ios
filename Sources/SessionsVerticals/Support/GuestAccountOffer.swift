import Foundation
import Observation
import SwiftUI
import SessionsDesignSystem

/// The Sessions account a guest is offered once they have paid: on the
/// confirmation of a purchase, a booking, a waitlist place or an appointment
/// made without signing in. One tap sends a code to the address they checked
/// out with, and the app's sign-in sheet opens already on its code step, in
/// create-account mode. An address that already has an account gets a
/// sign-in code instead; the step reads the same either way. Signed in, the
/// sheet closes and the offer goes. The native port of the web's
/// `CreateAccountOffer` (`startCreateAccount` on its purchase and session
/// sheet models).
///
/// It replaces the checkout's old "we'll make you a Sessions account" line,
/// which promised an account nothing made. Offered here, it does what it
/// says, and only when the guest asks.
@MainActor
@Observable
public final class GuestAccountOffer {
    /// What was just done, which picks the card's sentence.
    public enum Context: Sendable, Hashable {
        case purchase
        case booking
        case waitlist
    }

    /// The sign-in to stack over the confirmation, once the code is on its
    /// way. Its own identity, so a second tap raises a fresh sheet.
    public struct PresentedSignIn: Identifiable {
        public let id = UUID()
        public let purpose: SignInPurpose
    }

    /// The address and name the guest checked out with: never a made-up name.
    public let email: String
    public let name: String?
    public let businessName: String
    public let businessIconURL: URL?
    public let businessIconThumbHash: String?
    public let context: Context

    /// True while the code is on its way: the card's strip spins.
    public private(set) var isSending = false
    /// Set once the code is sent, for the confirmation to present the app's
    /// sign-in over itself (`VerticalsHost.signInView(for:)`).
    public var presentedSignIn: PresentedSignIn?

    private let host: VerticalsHost

    /// An offer for the guest who checked out as `buyer`, or nil when the
    /// host sends no create-account codes or there's no address to send to.
    public static func make(
        host: VerticalsHost,
        buyer: BuyerInput?,
        businessName: String,
        businessIconURL: URL?,
        businessIconThumbHash: String? = nil,
        context: Context
    ) -> GuestAccountOffer? {
        guard host.offersGuestAccounts, let buyer else { return nil }
        let email = buyer.email.trimmingCharacters(in: .whitespaces)
        guard email.contains("@") else { return nil }
        return GuestAccountOffer(
            host: host,
            email: email,
            name: buyer.name?.nilIfBlank,
            businessName: businessName,
            businessIconURL: businessIconURL,
            businessIconThumbHash: businessIconThumbHash,
            context: context
        )
    }

    init(
        host: VerticalsHost,
        email: String,
        name: String?,
        businessName: String,
        businessIconURL: URL?,
        businessIconThumbHash: String?,
        context: Context
    ) {
        self.host = host
        self.email = email
        self.name = name
        self.businessName = businessName
        self.businessIconURL = businessIconURL
        self.businessIconThumbHash = businessIconThumbHash
        self.context = context
    }

    /// Offered while the guest is still signed out: gone once they have made
    /// the account, or signed in some other way.
    public var isShown: Bool { !host.isSignedIn }

    /// On screen: offered, or holding the sign-in it raised until that sheet
    /// has gone.
    public var isVisible: Bool { isShown || presentedSignIn != nil }

    public var heading: String { L10n.string("createAccountOffer.heading", table: .commerce) }
    public var actionLabel: String { L10n.string("createAccountOffer.action", table: .commerce) }

    /// What the account is for, after what was just done.
    public var body: String {
        switch context {
        case .purchase: L10n.string("createAccountOffer.body.purchase", table: .commerce)
        case .booking: L10n.string("createAccountOffer.body.booking", table: .commerce)
        case .waitlist: L10n.string("createAccountOffer.body.waitlist", table: .commerce)
        }
    }

    /// "Create account": sends the code, then opens the sign-in on its code
    /// step — stacked over the confirmation when the host can, else through
    /// the host's own sign-in. A refused code opens the sheet on its
    /// create-account form with the reason, to fix or retry from there.
    public func start() async {
        guard !isSending, isShown else { return }
        isSending = true
        defer { isSending = false }
        guard let purpose = await host.startCreateAccount(email: email, name: name, business: businessName) else { return }
        // Signed in some other way while the code travelled: nothing to open.
        guard isShown else { return }
        if host.stacksSignIn {
            presentedSignIn = PresentedSignIn(purpose: purpose)
        } else {
            host.requestSignIn(for: purpose)
        }
    }
}

/// The offer on a confirmation: an invite card led by the business with the
/// Sessions badge on its corner, the whole card the press — the same card as
/// the passkey offer on the code step it opens. It stays while the sign-in it
/// raised is up (so the sheet isn't torn down under the guest), and folds
/// away once they are signed in and it has gone. Put
/// `.sessionsAnimation(value: offer.isVisible)` on the stack it sits in.
public struct GuestAccountOfferCard: View {
    @Bindable var offer: GuestAccountOffer
    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @Environment(\.sessionsAssetOrigin) private var assetOrigin

    public init(offer: GuestAccountOffer) {
        self.offer = offer
    }

    public var body: some View {
        if offer.isVisible {
            SessionsInviteCard(
                heading: offer.heading,
                description: offer.body,
                actionLabel: offer.actionLabel,
                isBusy: offer.isSending
            ) {
                Task { await offer.start() }
            } media: {
                SessionsAccountMedallion(
                    name: offer.businessName,
                    iconURL: offer.businessIconURL,
                    iconThumbHash: offer.businessIconThumbHash
                )
            }
            .sheet(item: $offer.presentedSignIn) { presented in
                host.signInView(for: presented.purpose)
                    .brandTheme(brand)
                    .tint(brand.accentTextColor)
                    // A sheet doesn't inherit the origin, and the business
                    // icon comes back host-relative.
                    .environment(\.sessionsAssetOrigin, assetOrigin ?? host.webOrigin)
            }
            .transition(.sessionsCollapse)
        }
    }
}
