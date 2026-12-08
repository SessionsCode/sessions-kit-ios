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

    var code = ""
    private(set) var state: State = .idle

    private let client: GraphQLClient
    private let businessId: ID

    public init(client: GraphQLClient, businessId: ID) {
        self.client = client
        self.businessId = businessId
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

/// Redeem a gift card code against one business — the account hub (white
/// label) and a business page (Go) open the same sheet.
public struct RedeemGiftCardSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand

    @State var model: RedeemGiftCardModel
    /// Called after a successful redemption so the account can refresh.
    let onRedeemed: () async -> Void

    public init(model: RedeemGiftCardModel, onRedeemed: @escaping () async -> Void) {
        _model = State(initialValue: model)
        self.onRedeemed = onRedeemed
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                    Image(systemName: "giftcard")
                        .font(SessionsTypography.heroSymbol)
                        .foregroundStyle(brand.accentTextColor)
                        .frame(maxWidth: .infinity)
                        .padding(.top, SessionsSpacing.lg)

                    Text(L10n.string("giftcard.redeem.description"))
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(Color.sessionsSubduedText)

                    TextField(L10n.string("giftcard.code"), text: $model.code)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()

                    if case .redeemed(let balance) = model.state {
                        Label(redeemedMessage(balance), systemImage: "checkmark.circle.fill")
                            .font(SessionsTypography.rowTitleStrong)
                            .foregroundStyle(Color.sessionsPositiveText)
                            .transition(.sessionsCollapse)
                        Button(L10n.string("action.done")) { dismiss() }
                            .buttonStyle(.sessions(.secondary))
                    } else {
                        Button {
                            Task {
                                await model.redeem()
                                if case .redeemed = model.state { await onRedeemed() }
                            }
                        } label: {
                            Text(L10n.string("giftcard.redeem.button"))
                        }
                        .buttonStyle(.sessions(.primary, isLoading: model.state == .working))
                        .disabled(!model.canSubmit)

                        if case .failed(let message) = model.state {
                            SessionsInlineError(message)
                        }
                    }
                }
                .padding()
                .sessionsAnimation(value: model.state)
            }
            .background(brand.surfaceSecondaryBackground)
            .navigationTitle(L10n.string("giftcard.redeem.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("action.cancel")) { dismiss() }
                }
            }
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
