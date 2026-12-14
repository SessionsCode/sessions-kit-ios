import SwiftUI
import SessionsDesignSystem

/// A product's quiet line naming whose it is — "Membership for TREMBLE
/// Ottawa" under its name, "Membership · TREMBLE Ottawa" on the checkout's
/// card — led by the business's small avatar, as the web's
/// `ProductSubheading` leads it. The avatar is decoration: the line says the
/// name.
struct ProductSellerLine: View {
    let text: String
    let seller: ProductSeller
    var font: Font = SessionsTypography.rowSubtitle
    @Environment(VerticalsHost.self) private var host
    /// The web's `tiny` avatar (1rem), growing with the text.
    @ScaledMetric(relativeTo: .subheadline) private var mark: CGFloat = 16

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Avatar(name: seller.name, url: host.absolute(seller.iconURL), size: mark, rounded: true, brandFill: true)
                // Centred on the first line's lowercase letters, however
                // many lines the text wraps to.
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + mark * 0.3 }
                .accessibilityHidden(true)
            Text(text)
                .font(font)
                .foregroundStyle(Color.sessionsSubduedText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
