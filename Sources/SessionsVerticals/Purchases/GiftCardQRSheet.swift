import SwiftUI
import SessionsDesignSystem

/// "Show QR code" on a buyer's own gift card: the card's face, and its link
/// (`/@handle/redeem/gift-card/<CODE>`, ``GiftCardScan/redeemURL``) as a QR
/// code someone else's phone scans to add it to their account there — the
/// camera opens Sessions Go or the web with the code filled in, and the Scan
/// pill of a gift card field reads it too. Ink on white whatever the theme,
/// with a white quiet zone, and the screen at full brightness while it
/// shows, so it scans first time.
struct GiftCardQRSheet: View {
    let code: String
    let url: URL
    let issuer: ProductCardIssuer?

    @Environment(\.brandTheme) private var brand
    @State private var height: CGFloat = 620

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: SessionsSpacing.lg) {
                    GiftCardCodeFace(code: code, issuer: issuer)
                    qr
                    Text(L10n.format("codes.qr.caption %@", table: .codes, issuer?.name ?? ""))
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(Color.sessionsSubduedText)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, SessionsSpacing.md)
                }
                .padding(.horizontal, SessionsSpacing.lg)
                .padding(.top, SessionsSpacing.xs)
                .padding(.bottom, SessionsSpacing.lg)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(brand.surfaceSecondaryBackground)
            .navigationTitle(L10n.string("codes.qr.title", table: .codes))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { SessionsCloseToolbarItem() }
            #endif
        }
        .presentationDetents([.height(height + 64), .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(brand.surfaceSecondaryBackground)
        .fullBrightness()
    }

    /// The business's mark at its centre, as the web's `CheckInQRCode`
    /// draws it for a gift card.
    private var qr: some View {
        CheckInQRCode(url: url, businessName: issuer?.name, iconURL: issuer?.iconURL, size: 232)
            .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
            .accessibilityLabel(L10n.string("codes.qr.title", table: .codes))
    }
}

extension OwnedProduct {
    /// The link a gift card's QR code carries, on `origin` (the Go host):
    /// only for one of the viewer's that's still live and that nobody has
    /// added to their account, so a spent code is never handed on.
    func giftCardRedeemURL(origin: URL) -> URL? {
        guard kind == .giftCard, status == "active", !isRedeemed,
              let handle = businessHandle?.nilIfBlank,
              let code = giftCardCode.flatMap(GiftCardScan.normalize)
        else { return nil }
        return GiftCardScan.redeemURL(origin: origin, handle: handle, code: code)
    }
}
