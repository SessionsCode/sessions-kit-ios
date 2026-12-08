// The buyer apps' shared screens are iPhone-only (UIKit, Stripe, passkeys);
// the package still builds on macOS for its tests, so they compile away there.
#if canImport(UIKit)
import Foundation
import SessionsDesignSystem
import Observation
import SessionsGraphQL
import SessionsModels
import SessionsVerticals
import StripePaymentSheet
import StripePayments

#if canImport(UIKit)
import UIKit
#endif

/// Orchestrates a native Stripe checkout end to end:
/// mint the order (`checkout`) → present `PaymentSheet` with the returned
/// `clientSecret` → on success fulfil it with `completePurchase`. A free or
/// fully credit-funded basket (no `checkoutSession`) and server-validation
/// errors are handled without ever presenting Stripe.
///
/// Every charge is a direct charge on the business's connected account, in the
/// business's own Stripe mode. So the publishable key is the one carried on
/// what is being bought (`Product.stripePublishableKey`, or the session's
/// `CardPaymentOption.stripePublishableKey`), never the platform key the app
/// reads at launch, and the connected account is the one the server minted the
/// intent on (`CheckoutSession.stripeAccountId`). A business in test mode on a
/// live platform would otherwise confirm with the wrong key and on the wrong
/// account, and Stripe answers "No such payment_intent".
@MainActor
@Observable
public final class CheckoutCoordinator {
    public enum Phase: Equatable {
        case idle
        case working
        case succeeded
        case canceled
        case failed(String)
    }

    public enum Outcome: Equatable {
        /// The order as it stands once nothing is owed on it — the fulfilled
        /// one, not the pending row `checkout` first returned, so the places it
        /// booked are actually on it.
        case completed(PurchaseData)
        case canceled
        case failed(String)
    }

    public private(set) var phase: Phase = .idle

    private let client: GraphQLClient
    /// The purchase's business-mode publishable key — see the type's note.
    private let publishableKey: String?
    private let merchantName: String
    /// Apple Pay in the payment sheet: the host app's merchant ID and the
    /// country the business sells from. Nil leaves Apple Pay off — every
    /// Sessions app, which holds no merchant ID; Sessions Kit passes the
    /// business app's own.
    private let applePay: ApplePay?

    /// The merchant ID an app registered with Apple and with Sessions'
    /// Stripe, and the business's country (ISO 3166, "CA").
    public struct ApplePay: Sendable, Hashable {
        public let merchantID: String
        public let countryCode: String

        public init(merchantID: String, countryCode: String) {
            self.merchantID = merchantID
            self.countryCode = countryCode
        }
    }

    public init(client: GraphQLClient, publishableKey: String?, merchantName: String, applePay: ApplePay? = nil) {
        self.client = client
        self.publishableKey = publishableKey
        self.merchantName = merchantName
        self.applePay = applePay
    }

    /// Settles a `CheckoutResult` produced here or by a booking: presents
    /// Stripe when money is owed, then fulfils the order.
    public func settle(_ result: CheckoutResultData) async -> Outcome {
        phase = .working
        if let message = result.errors.combinedMessage {
            return finish(.failed(message))
        }
        guard let purchase = result.purchase else {
            return finish(.failed(L10n.string("checkout.error.generic")))
        }
        // Nothing owing: the server already completed the order.
        guard let session = result.checkoutSession else {
            return finish(.completed(purchase))
        }
        guard let publishableKey, !publishableKey.isEmpty else {
            return finish(.failed(L10n.string("checkout.error.noKey")))
        }
        let presentation = await presentPaymentSheet(
            clientSecret: session.clientSecret,
            publishableKey: publishableKey,
            stripeAccount: session.stripeAccountId
        )
        switch presentation {
        case .canceled:
            phase = .canceled
            return .canceled
        case .failed(let message):
            return finish(.failed(message))
        case .completed:
            break
        }
        // Stripe confirmed the payment; fulfil the order it paid for.
        do {
            let completed = try await client.run(
                CompleteCheckoutMutation(variables: .init(purchase: purchase.id))
            )
            let payload = completed.completePurchase
            if let message = payload.errors.combinedMessage {
                return finish(.failed(message))
            }
            guard let fulfilled = payload.purchase else {
                return finish(.failed(L10n.string("checkout.error.generic")))
            }
            return finish(.completed(fulfilled))
        } catch {
            return finish(.failed(error.sessionsFriendlyMessage))
        }
    }

    /// Presents Stripe for an intent another flow minted — the leagues,
    /// appointments and showtimes screens in `SessionsVerticals`, which run
    /// their own `checkout` / `completePurchase` pair but can't link Stripe.
    public func presentPayment(_ request: PaymentRequest) async -> PaymentPresentation {
        switch await presentPaymentSheet(
            clientSecret: request.clientSecret,
            publishableKey: request.publishableKey,
            stripeAccount: request.stripeAccountId,
            testCard: request.testCard
        ) {
        case .completed: return .completed
        case .canceled: return .canceled
        case .failed(let message): return .failed(message)
        }
    }

    /// Collects a card against a SetupIntent another flow minted — a
    /// membership's new renewal card (`SessionsVerticals` purchases). On the
    /// connected account, with the business-mode key the mutation handed back.
    public func presentSetup(_ request: SetupRequest) async -> PaymentPresentation {
        #if canImport(UIKit)
        let apiClient = STPAPIClient(publishableKey: request.publishableKey)
        apiClient.stripeAccount = request.stripeAccountId

        // A test-mode business (only a business's membership card update
        // comes here; the add-card wallet has its own sheet) saves the
        // success test card, with no card form.
        if TestCard.isTestMode(publishableKey: request.publishableKey) {
            let params = STPSetupIntentConfirmParams(clientSecret: request.clientSecret)
            params.paymentMethodID = TestCard.success.paymentMethod
            return await Self.confirmTestCard(apiClient: apiClient) { handler, context, done in
                handler.confirmSetupIntent(params, with: context) { status, _, error in done(status, error) }
            }
        }

        var configuration = PaymentSheet.Configuration()
        configuration.apiClient = apiClient
        configuration.merchantDisplayName = merchantName
        configuration.allowsDelayedPaymentMethods = false
        if let applePay {
            configuration.applePay = .init(merchantId: applePay.merchantID, merchantCountryCode: applePay.countryCode)
        }

        let sheet = PaymentSheet(setupIntentClientSecret: request.clientSecret, configuration: configuration)
        guard let presenter = Self.topViewController() else {
            return .failed(L10n.string("checkout.error.generic"))
        }
        return await withCheckedContinuation { continuation in
            sheet.present(from: presenter) { result in
                switch result {
                case .completed: continuation.resume(returning: .completed)
                case .canceled: continuation.resume(returning: .canceled)
                case .failed(let error): continuation.resume(returning: .failed(error.localizedDescription))
                }
            }
        }
        #else
        return .failed("Payments are only available on iOS.")
        #endif
    }

    private func finish(_ outcome: Outcome) -> Outcome {
        switch outcome {
        case .completed: phase = .succeeded
        case .canceled: phase = .canceled
        case .failed(let message): phase = .failed(message)
        }
        return outcome
    }

    // MARK: - Stripe presentation

    private enum PresentationResult {
        case completed
        case canceled
        case failed(String)
    }

    private func presentPaymentSheet(
        clientSecret: String,
        publishableKey: String,
        stripeAccount: String?,
        testCard: TestCard = .success
    ) async -> PresentationResult {
        #if canImport(UIKit)
        // A client of its own rather than `STPAPIClient.shared`: the add-card
        // wallet configures the shared one with the platform key and no
        // connected account, and neither should leak into the other.
        let apiClient = STPAPIClient(publishableKey: publishableKey)
        apiClient.stripeAccount = stripeAccount

        // A test-mode business (every demo business) never shows a field for
        // a real card: the buyer chose a test card in the checkout's Payment
        // section, and the intent is confirmed with it here — the web's
        // `confirmTestModePayment`. "Requires authentication" opens Stripe's
        // own challenge; a decline comes back as Stripe's sentence.
        if TestCard.isTestMode(publishableKey: publishableKey) {
            let params = STPPaymentIntentParams(clientSecret: clientSecret)
            params.paymentMethodId = testCard.paymentMethod
            switch await Self.confirmTestCard(apiClient: apiClient, confirm: { handler, context, done in
                handler.confirmPayment(params, with: context) { status, _, error in done(status, error) }
            }) {
            case .completed: return .completed
            case .canceled: return .canceled
            case .failed(let message): return .failed(message)
            }
        }

        var configuration = PaymentSheet.Configuration()
        configuration.apiClient = apiClient
        configuration.merchantDisplayName = merchantName
        configuration.allowsDelayedPaymentMethods = false
        if let applePay {
            configuration.applePay = .init(merchantId: applePay.merchantID, merchantCountryCode: applePay.countryCode)
        }

        let paymentSheet = PaymentSheet(
            paymentIntentClientSecret: clientSecret,
            configuration: configuration
        )

        guard let presenter = Self.topViewController() else {
            return .failed(L10n.string("checkout.error.generic"))
        }

        return await withCheckedContinuation { continuation in
            paymentSheet.present(from: presenter) { result in
                switch result {
                case .completed:
                    continuation.resume(returning: .completed)
                case .canceled:
                    continuation.resume(returning: .canceled)
                case .failed(let error):
                    continuation.resume(returning: .failed(error.localizedDescription))
                }
            }
        }
        #else
        return .failed("Payments are only available on iOS.")
        #endif
    }

    #if canImport(UIKit)
    /// Runs one `STPPaymentHandler` confirm with a test card, presenting any
    /// authentication challenge over the top view controller.
    private static func confirmTestCard(
        apiClient: STPAPIClient,
        confirm: (STPPaymentHandler, STPAuthenticationContext, @escaping (STPPaymentHandlerActionStatus, Error?) -> Void) -> Void
    ) async -> PaymentPresentation {
        guard let presenter = topViewController() else {
            return .failed(L10n.string("checkout.error.generic"))
        }
        // The shared handler, pointed at this purchase's key and connected
        // account for this confirm (its own initializer is SPI).
        let handler = STPPaymentHandler.shared()
        let previousClient = handler.apiClient
        handler.apiClient = apiClient
        // Put the shared handler back as it was once Stripe answers, so the
        // next confirm (another business, or the wallet) never inherits this
        // purchase's key and connected account.
        defer { handler.apiClient = previousClient }
        let context = TestCardAuthenticationContext(presenter: presenter)
        return await withCheckedContinuation { continuation in
            confirm(handler, context) { status, error in
                // Held until Stripe answers, so the handler isn't released
                // mid-challenge.
                _ = handler
                _ = context
                switch status {
                case .succeeded:
                    continuation.resume(returning: .completed)
                case .canceled:
                    continuation.resume(returning: .canceled)
                case .failed:
                    let message = (error as NSError?)?.localizedDescription.nilIfBlank
                    continuation.resume(returning: .failed(message ?? L10n.string("checkout.error.generic")))
                @unknown default:
                    continuation.resume(returning: .failed(L10n.string("checkout.error.generic")))
                }
            }
        }
    }

    private static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
            ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var top = scene?.keyWindow?.rootViewController
            ?? scene?.windows.first?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
    #endif
}
#if canImport(UIKit)
/// Where Stripe presents a test card's authentication challenge.
private final class TestCardAuthenticationContext: NSObject, STPAuthenticationContext {
    private let presenter: UIViewController

    init(presenter: UIViewController) {
        self.presenter = presenter
    }

    func authenticationPresentingViewController() -> UIViewController { presenter }
}
#endif

#endif
