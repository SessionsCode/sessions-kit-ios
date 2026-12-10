import Foundation
import SessionsDesignSystem

/// The named test cards a test-mode checkout offers in place of a card form —
/// the native twin of the web's `stripeTestCards.ts` (and Android's
/// `data/TestCard.kt`), the same cards in the same order, each a
/// Stripe shared test PaymentMethod. `stripeTestCards.native-parity.test.ts`
/// fails if the three tables drift.
///
/// A business takes card payments in its own Stripe mode, and the server
/// hands every purchase the publishable key of that mode
/// (the server's `stripePublishableKey(env, mode)`), so a
/// test key on what is being bought *is* the web's `CardPaymentOption.mode ==
/// 'test'`. A demo business is always in test mode (it can never connect a
/// live account), so it never shows a field for a real card: the buyer picks
/// an outcome here and the app confirms the intent with that card.
public enum TestCard: String, CaseIterable, Identifiable, Sendable, Hashable {
    case success
    case successMastercard
    case successAmex
    case declined
    case insufficientFunds
    case authenticationRequired

    public var id: String { rawValue }

    /// Stripe's shared test PaymentMethod — resolves only under a test key.
    public var paymentMethod: String {
        switch self {
        case .success: "pm_card_visa"
        case .successMastercard: "pm_card_mastercard"
        case .successAmex: "pm_card_amex"
        case .declined: "pm_card_chargeDeclined"
        case .insufficientFunds: "pm_card_chargeDeclinedInsufficientFunds"
        case .authenticationRequired: "pm_card_authenticationRequired"
        }
    }

    /// The test card's last four, shown beside the outcome as the web does.
    public var last4: String {
        switch self {
        case .success: "4242"
        case .successMastercard: "4444"
        case .successAmex: "8431"
        case .declined: "0002"
        case .insufficientFunds: "9995"
        case .authenticationRequired: "3155"
        }
    }

    /// The card's network, a Stripe `card.brand`: drawn as its art on the
    /// card row and beside the last four, so picking the Amex turns the
    /// row's card into an Amex.
    public var brand: String {
        switch self {
        case .successMastercard: "mastercard"
        case .successAmex: "amex"
        case .success, .declined, .insufficientFunds, .authenticationRequired: "visa"
        }
    }

    /// What VoiceOver reads for the card: "Visa ending in 4242".
    public var spokenCardLine: String {
        PaymentCardLabel.spoken(brand: brand, last4: last4)
    }

    /// What paying with it does — "Card declined". Every successful card
    /// reads "Successful payment"; its brand tells them apart.
    public var outcome: String {
        switch self {
        case .success, .successMastercard, .successAmex:
            L10n.string(forKey: "payment.testCard.success")
        case .declined, .insufficientFunds, .authenticationRequired:
            L10n.string(forKey: "payment.testCard.\(rawValue)")
        }
    }

    /// Whether a business-mode publishable key is a test key: the one signal
    /// for the Test mode tag, the test-card chooser and confirming without a
    /// card form.
    public static func isTestMode(publishableKey: String?) -> Bool {
        publishableKey?.hasPrefix("pk_test_") == true
    }
}
