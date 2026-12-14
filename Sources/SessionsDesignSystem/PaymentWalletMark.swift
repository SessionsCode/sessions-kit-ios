import SwiftUI

/// Apple Pay's or Google Pay's own acceptance mark, as the owners publish it:
/// the official vector artwork in `PaymentCards.xcassets` (`wallet-apple-pay`,
/// `wallet-google-pay`), drawn unaltered — no clip, tint, stroke or shadow,
/// which both forbid — at the width of the ``SessionsCardBrandTile`` it stands
/// in for, so a wallet is never smaller than a card beside it. Leave a quarter
/// of its height clear around it (Apple's rule; Google's half-G is less). The
/// web's `PaymentWalletMark`, from the same art. Decorative: the line beside
/// it names the wallet ("Apple Pay, Visa ending in 4242"). Samsung Pay and
/// Link publish no mark for merchants, so they draw nothing here
/// (``hasMark(_:)``) and are named in words.
public struct PaymentWalletMark: View {
    let wallet: String?
    let width: CGFloat

    public init(wallet: String?, width: CGFloat) {
        self.wallet = wallet
        self.width = width
    }

    public var body: some View {
        if let asset = Self.asset(wallet) {
            Image(asset, bundle: .module)
                .renderingMode(.original)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: width)
                .accessibilityHidden(true)
        }
    }

    /// Whether `wallet` (as `Purchase.cards` names it: `applePay`,
    /// `googlePay`…) has a mark to draw.
    public nonisolated static func hasMark(_ wallet: String?) -> Bool {
        asset(wallet) != nil
    }

    nonisolated static func asset(_ wallet: String?) -> String? {
        switch wallet {
        case "applePay": "wallet-apple-pay"
        case "googlePay": "wallet-google-pay"
        default: nil
        }
    }

    /// Whether `brand` has its own art to draw on a card tile.
    public nonisolated static func brandHasArt(_ brand: String?) -> Bool {
        PaymentCardMark.flatAsset(brand) != nil
    }
}
