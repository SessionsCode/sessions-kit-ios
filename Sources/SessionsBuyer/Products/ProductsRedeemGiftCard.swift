#if canImport(UIKit)
import SwiftUI
import SessionsAccount
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels
import SessionsVerticals

/// "Redeem a gift card" at the foot of a business's products page, as at the
/// foot of its home: the same row (``BusinessHomeFooter``'s lead) opening the
/// same sheet. The web's Shop page draws the same button under its board.
/// The caller shows it only to a signed-in buyer at a business that sells
/// gift cards.
public struct ProductsRedeemGiftCard: View {
    private let client: GraphQLClient
    private let businessId: ID
    private let handle: String
    private let onRedeemed: () async -> Void

    @Environment(\.brandTheme) private var brand
    @State private var redeeming = false

    public init(client: GraphQLClient, businessId: ID, handle: String, onRedeemed: @escaping () async -> Void = {}) {
        self.client = client
        self.businessId = businessId
        self.handle = handle
        self.onRedeemed = onRedeemed
    }

    public var body: some View {
        BusinessHomeFooter(
            handle: handle,
            socialLinks: [],
            policies: [],
            lead: .init(title: L10n.string("giftcard.redeem.title"), systemImage: "giftcard") {
                redeeming = true
            }
        )
        .sheet(isPresented: $redeeming) {
            RedeemGiftCardSheet(
                model: RedeemGiftCardModel(client: client, businessId: businessId),
                onRedeemed: onRedeemed
            )
            .brandTheme(brand)
            .tint(brand.accentTextColor)
        }
    }
}
#endif
