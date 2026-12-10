import SwiftUI

/// A card network's mark at text size, in one colour: the foreground style
/// it sits in, so beside "•••• 4242" in subdued text it is subdued too. The
/// web's `PaymentCardIcon tone="monochrome"`, from the same art (the `mono`
/// format of the web's payment-card art,
/// kept as template vectors in `PaymentCards.xcassets`; Amex, which has no
/// mono art there, is its rounded card with the wordmark cut out). A brand
/// without art draws the generic card symbol. Its accessibility label is the
/// brand's name.
public struct PaymentCardMark: View {
    let brand: String?
    /// The card in its brand's own colours (the web's `tone="brand"`) rather
    /// than one colour: where the card itself is what's being picked.
    var colored = false

    /// The glyph's height; its width follows the card's 39:25.
    @ScaledMetric(relativeTo: .caption) private var height: CGFloat = 10

    public init(brand: String?, colored: Bool = false) {
        self.brand = brand
        self.colored = colored
    }

    public var body: some View {
        Group {
            if colored, let asset = Self.flatAsset(brand) {
                Image(asset, bundle: .module)
                    .resizable()
                    .scaledToFill()
                    .frame(width: height * 39 / 25, height: height)
                    .clipShape(RoundedRectangle(cornerRadius: height * 0.16, style: .continuous))
            } else if let asset = Self.asset(brand) {
                Image(asset, bundle: .module)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: height * 39 / 25, height: height)
            } else {
                Image(systemName: "creditcard")
                    .imageScale(.small)
            }
        }
        .accessibilityLabel(Self.name(brand) ?? L10n.string("orders.payment.card", table: .orders))
    }

    /// The asset for a Stripe `card.brand` (`visa`, `american_express`, …);
    /// nil when there's no art for it.
    nonisolated static func asset(_ brand: String?) -> String? {
        switch normalized(brand) {
        case "visa": "card-visa"
        case "mastercard": "card-mastercard"
        case "amex", "americanexpress": "card-amex"
        case "discover": "card-discover"
        case "jcb": "card-jcb"
        case "diners", "dinersclub": "card-diners"
        case "unionpay": "card-unionpay"
        case "maestro": "card-maestro"
        default: nil
        }
    }

    /// The card in its brand's own colours, for where only an `Image` fits
    /// — a menu item's icon, kept untinted (`.original`) so a Mastercard
    /// reads red and amber, not the theme's colour. The generic card symbol
    /// for a brand without art.
    public static func image(_ brand: String?) -> Image {
        if let asset = flatAsset(brand) {
            Image(asset, bundle: .module).renderingMode(.original)
        } else {
            Image(systemName: "creditcard")
        }
    }

    /// The brand's full-colour art, edge to edge, for a card tile
    /// (``SessionsCardBrandTile``); nil when there's no art for it.
    public nonisolated static func flatAsset(_ brand: String?) -> String? {
        asset(brand).map { "\($0)-flat" }
    }

    /// The network's own name, as VoiceOver reads it: "Visa", "American
    /// Express". Nil for no brand. A name, so never translated.
    public nonisolated static func name(_ brand: String?) -> String? {
        guard let brand, !brand.isEmpty else { return nil }
        switch normalized(brand) {
        case "visa": return "Visa"
        case "mastercard": return "Mastercard"
        case "amex", "americanexpress": return "American Express"
        case "discover": return "Discover"
        case "jcb": return "JCB"
        case "diners", "dinersclub": return "Diners Club"
        case "unionpay": return "UnionPay"
        case "maestro": return "Maestro"
        case "interac": return "Interac"
        default: return brand.prefix(1).uppercased() + brand.dropFirst()
        }
    }

    private nonisolated static func normalized(_ brand: String?) -> String {
        (brand ?? "").lowercased().replacingOccurrences(of: "_", with: "").replacingOccurrences(of: "-", with: "")
    }
}

/// "[VISA] •••• 4242": a saved or paying card as one quiet line — the mark
/// and the last four in the same colour. VoiceOver reads "Visa ending in
/// 4242".
public struct PaymentCardLabel: View {
    let brand: String?
    let last4: String?
    var colored = false

    /// `colored` draws the mark in the brand's own colours, as a picker of
    /// cards does; otherwise it takes the text's colour.
    public init(brand: String?, last4: String?, colored: Bool = false) {
        self.brand = brand
        self.last4 = last4
        self.colored = colored
    }

    public var body: some View {
        HStack(alignment: .center, spacing: 4) {
            PaymentCardMark(brand: brand, colored: colored)
            if let last4, !last4.isEmpty {
                Text("•••• \(last4)").monospacedDigit()
            } else {
                Text(PaymentCardMark.name(brand) ?? L10n.string("orders.payment.card", table: .orders))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.spoken(brand: brand, last4: last4))
    }

    /// "Visa ending in 4242".
    public nonisolated static func spoken(brand: String?, last4: String?) -> String {
        let name = PaymentCardMark.name(brand) ?? L10n.string("orders.payment.card", table: .orders)
        guard let last4, !last4.isEmpty else { return name }
        return L10n.format("orders.payment.endingIn %@ %@", table: .orders, name, last4)
    }
}

/// A gift card's last four beside its name, "•••• ABCD", in the row's own
/// subdued caption (never monospaced, whose dots run wide), so it reads as a
/// fact about the card rather than a state. Put it after the name in a
/// baseline `HStack`; the name keeps layout priority, so this only shrinks
/// or truncates once the name is whole. Nil code draws nothing.
public struct GiftCardCodeLabel: View {
    let code: String?

    public init(code: String?) {
        self.code = code
    }

    /// The code's last four, or nil for no code.
    public nonisolated static func last4(_ code: String?) -> String? {
        guard let code = code?.trimmingCharacters(in: .whitespacesAndNewlines), !code.isEmpty else { return nil }
        return String(code.suffix(4))
    }

    public var body: some View {
        if let last4 = Self.last4(code) {
            Text("•••• \(last4)")
                .font(SessionsTypography.caption)
                .foregroundStyle(Color.sessionsSubduedText)
                .lineLimit(1)
                .accessibilityLabel(L10n.format(
                    "orders.payment.endingIn %@ %@",
                    table: .orders,
                    L10n.string("orders.payment.giftCard", table: .orders),
                    last4
                ))
        }
    }
}
