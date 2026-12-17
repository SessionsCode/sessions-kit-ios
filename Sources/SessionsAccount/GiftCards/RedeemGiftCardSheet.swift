// The buyer apps' shared screens are iPhone-only (UIKit, Stripe, passkeys);
// the package still builds on macOS for its tests, so they compile away there.
#if canImport(UIKit)
import SwiftUI
import Observation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels
import SessionsVerticals

/// Redeems a gift-card code against the current business, adding its balance to
/// the viewer's account.
struct RedeemGiftCardMutation: GraphQLOperation {
    static let operationName = "RedeemGiftCard"
    static let document = """
    mutation RedeemGiftCard($code: String!, $business: EntityRef!) {
      redeemGiftCard(code: $code, business: $business) {
        entitlement { id balanceRemaining }
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let code: String
        let business: EntityRef
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct Purchase: Decodable, Sendable {
                let id: ID
                let balanceRemaining: Int?
            }
            let entitlement: Purchase?
            let errors: [OperationErrorData]
        }
        let redeemGiftCard: Payload
    }

    let variables: Variables
}

@MainActor
@Observable
public final class RedeemGiftCardModel {
    enum State: Equatable {
        case idle
        case working
        case redeemed(balance: Int?)
        case failed(String)
    }

    var code = "" {
        // Typing again takes back the last refusal's message.
        didSet { if code != oldValue, case .failed = state { state = .idle } }
    }
    private(set) var state: State = .idle

    private let client: GraphQLClient
    private let businessId: ID

    /// - Parameter code: a code to start with — a gift card link's
    ///   (`/@handle/redeem/gift-card/<CODE>`), filled in for the person to
    ///   confirm, never redeemed on its own.
    public init(client: GraphQLClient, businessId: ID, code: String = "") {
        self.client = client
        self.businessId = businessId
        self.code = code
    }

    var canSubmit: Bool {
        state != .working && !code.trimmingCharacters(in: .whitespaces).isEmpty
    }

    func redeem() async {
        guard let trimmed = code.nilIfBlank else { return }
        state = .working
        do {
            let result = try await client.run(
                RedeemGiftCardMutation(variables: .init(code: trimmed, business: EntityRef(id: businessId)))
            )
            let payload = result.redeemGiftCard
            if let message = payload.errors.combinedMessage {
                state = .failed(message)
                return
            }
            state = .redeemed(balance: payload.entitlement?.balanceRemaining)
        } catch {
            state = .failed(error.sessionsFriendlyMessage)
        }
    }
}

/// A Redeem gift card sheet to put up, with the code it starts with: a
/// gift card link's, or none from the account's row. The sheet is presented
/// by this item, not a flag beside a code: a `sheet(isPresented:)` closure
/// keeps the code from the last time the screen drew, so a link's code set
/// in the same update as the flag came up empty.
public struct RedeemGiftCardRequest: Identifiable, Sendable {
    public let id = UUID()
    public let code: String

    public init(code: String = "") {
        self.code = code
    }
}

/// Redeem a gift card code against one business — the account hub (white
/// label) and a business page (Go) open the same sheet. It draws the
/// checkout's gift card sheet (``CheckoutCodeForm``): the business's card
/// filling in as the code is typed, the same field and the same help, so
/// redeeming and paying with a card look alike.
public struct RedeemGiftCardSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand

    @State var model: RedeemGiftCardModel
    /// The business whose card it is, for the card face; nil takes the
    /// app's own (`\.productCardIssuer`).
    let issuer: ProductCardIssuer?
    /// Called after a successful redemption so the account can refresh.
    let onRedeemed: () async -> Void

    public init(model: RedeemGiftCardModel, issuer: ProductCardIssuer? = nil, onRedeemed: @escaping () async -> Void) {
        _model = State(initialValue: model)
        self.issuer = issuer
        self.onRedeemed = onRedeemed
    }

    private var failure: String? {
        if case .failed(let message) = model.state { return message }
        return nil
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                    CheckoutCodeForm(
                        kind: .giftCard,
                        text: $model.code,
                        error: failure,
                        isEnabled: model.state != .working && !isRedeemed,
                        issuer: issuer
                    ) {
                        redeem()
                    }

                    if case .redeemed(let balance) = model.state {
                        Label(redeemedMessage(balance), systemImage: "checkmark.circle.fill")
                            .font(SessionsTypography.rowTitleStrong)
                            .foregroundStyle(Color.sessionsPositiveText)
                            .transition(.sessionsCollapse)
                        Button(L10n.string("action.done")) { dismiss() }
                            .buttonStyle(.sessions(.secondary))
                            .transition(.sessionsCollapse)
                    } else {
                        Button {
                            redeem()
                        } label: {
                            Text(L10n.string("giftcard.redeem.button"))
                        }
                        .buttonStyle(.sessions(.primary, isLoading: model.state == .working))
                        .disabled(!model.canSubmit)
                        .transition(.sessionsCollapse)
                    }
                }
                .padding(.horizontal, SessionsSpacing.lg)
                .padding(.top, SessionsSpacing.xs)
                .padding(.bottom, SessionsSpacing.lg)
                .sessionsAnimation(value: model.state)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(brand.surfaceSecondaryBackground)
            .navigationTitle(L10n.string("giftcard.redeem.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                SessionsCloseToolbarItem(isEnabled: model.state != .working)
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(brand.surfaceSecondaryBackground)
    }

    private var isRedeemed: Bool {
        if case .redeemed = model.state { return true }
        return false
    }

    private func redeem() {
        guard model.canSubmit else { return }
        Task {
            await model.redeem()
            if case .redeemed = model.state { await onRedeemed() }
        }
    }

    private func redeemedMessage(_ balance: Int?) -> String {
        if let balance {
            return L10n.string("giftcard.redeemed \(Money.format(balance, currencyCode: "CAD", precision: .cents))")
        }
        return L10n.string("giftcard.redeemed.generic")
    }
}
#endif
