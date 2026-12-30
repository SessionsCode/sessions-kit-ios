import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// One way to pay, as a row of ``PaymentOptionList``.
enum PaymentMethodKind: Hashable {
    /// The buyer's own card, as its brand's art (a Stripe `card.brand`):
    /// in test mode the test card picked, so choosing the Amex turns the
    /// row's card into an Amex. Ink with a card glyph while the brand isn't
    /// known — a live card is entered next, on Stripe's sheet.
    case card(brand: String? = nil)
    /// A pass or membership the business issued, drawn in its colour with
    /// its mark: the business's brand icon, or its monogram without one.
    case pass(businessName: String, iconURL: URL? = nil, membership: Bool = false, artURL: URL? = nil, remaining: Double? = nil)
    /// A gift card the buyer holds, as the business's small gift card.
    case giftCard(businessName: String, iconURL: URL? = nil)
}

struct PaymentOptionRow<Value: Hashable>: Identifiable {
    let value: Value
    let method: PaymentMethodKind
    /// "Drop-In Class".
    let primary: String
    /// "Uses 2 of 10 left".
    var secondary: String? = nil
    /// The caution Test mode tag after the name: the card's row, on a
    /// business in test mode.
    var tagsTestMode = false
    /// Shown but not choosable: something the buyer holds that can't pay
    /// for this, kept in its usual place so they aren't left wondering where
    /// it went. `secondary` says why ("On hold until Dec 19"). The web's
    /// `PaymentOptionListItem.disabled`.
    var disabled = false
    var id: Value { value }
}

/// The web checkout's `PaymentOptionList`, natively: one hairline-framed
/// list, each row a radio, the method drawn as the card it is, and its name
/// over what it holds; the chosen row carries the accent its radio uses, so
/// the choice reads from across the sheet rather than from the dot alone.
///
/// The radio shows on every row, even when there is only one way to pay, so
/// "Pay with card" always reads as the choice it is. The chosen row holds
/// that method's form (`details`): the test card chooser, or the line that
/// says the card comes next.
struct PaymentOptionList<Value: Hashable, Details: View>: View {
    let rows: [PaymentOptionRow<Value>]
    @Binding var selection: Value
    @ViewBuilder var details: (Value) -> Details

    @Environment(\.brandTheme) private var brand

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                if index > 0 {
                    Rectangle()
                        .fill(Color.primary.opacity(0.1))
                        .frame(height: 1 / 3)
                        .padding(.leading, 14 + 22 + 12)
                }
                rowView(row)
            }
        }
        .background(Color.primary.opacity(0.02))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
        .sensoryFeedback(.selection, trigger: selection)
        .sessionsAnimation(value: selection)
        .accessibilityElement(children: .contain)
    }

    private func rowView(_ row: PaymentOptionRow<Value>) -> some View {
        let selected = row.value == selection
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
            Button {
                selection = row.value
            } label: {
                HStack(spacing: 12) {
                    PaymentRadio(selected: selected, accent: brand.accentColor, disabled: row.disabled)
                    PaymentMethodTile(method: row.method)
                        .opacity(row.disabled ? 0.5 : 1)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: SessionsSpacing.sm) {
                            Text(row.primary)
                                .font(SessionsTypography.rowTitleStrong)
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                        }
                        if let secondary = row.secondary {
                            Text(secondary)
                                .font(SessionsTypography.rowSubtitle)
                                .foregroundStyle(Color.sessionsSubduedText)
                                // A disabled row's reason is the only thing
                                // saying why it can't pay: never cut short.
                                .lineLimit(row.disabled ? nil : 2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 12)
                .padding(.leading, 14)
                .padding(.trailing, row.tagsTestMode ? SessionsSpacing.sm : 14)
                .frame(minHeight: 60)
                .contentShape(Rectangle())
            }
            // `.plain` greys out a disabled label's text by itself, which
            // would fade the name and the reason (the only thing saying why
            // it can't pay); the row dims its radio and tile itself instead.
            .modifier(PaymentRowButtonStyle(disabled: row.disabled))
            // Disabled, not just untappable: VoiceOver names it dimmed, and
            // reads its reason (`secondary`) with it.
            .disabled(row.disabled)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            // A button of its own (it opens what test mode means), so it
            // trails the row rather than sitting in the row's button — the
            // web's trailing tag.
            if row.tagsTestMode {
                TestModeTag()
                    .padding(.trailing, 14)
            }
            }
            if selected, Details.self != EmptyView.self {
                // The chosen method's form, inside its row, lined up under
                // its name.
                details(row.value)
                    .padding(.leading, 14 + 22 + 12)
                    .padding(.trailing, 14)
                    .padding(.bottom, 14)
                    .transition(.sessionsCollapse)
            }
        }
        .background(selected ? brand.accentColor.opacity(0.08) : .clear)
    }
}

extension PaymentOptionList where Details == EmptyView {
    init(rows: [PaymentOptionRow<Value>], selection: Binding<Value>) {
        self.rows = rows
        self._selection = selection
        self.details = { _ in EmptyView() }
    }
}

/// What the card's row holds once chosen: in test mode the test card
/// chooser, which stands in for the card form; live, the line that says the
/// card is entered next, on Stripe's sheet.
struct CardPaymentDetails: View {
    let testMode: Bool
    @Binding var testCard: TestCard

    var body: some View {
        if testMode {
            TestCardChooser(selection: $testCard)
        } else {
            Text(L10n.string("payment.cardNext"))
                .font(SessionsTypography.rowSubtitle)
                .foregroundStyle(Color.sessionsSubduedText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A payment row's button style: `.plain`, except that a disabled row keeps
/// its text in full ink. The web subdues a disabled row's name; native keeps
/// it in primary ink so the row stays legible, and dims its radio and tile.
private struct PaymentRowButtonStyle: ViewModifier {
    let disabled: Bool

    func body(content: Content) -> some View {
        if disabled {
            content.buttonStyle(UndimmedButtonStyle())
        } else {
            content.buttonStyle(.plain)
        }
    }
}

/// Draws the label as it is, with no dimming when disabled.
private struct UndimmedButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}

/// The radio: a ring that takes the accent, with the accent's dot once chosen.
struct PaymentRadio: View {
    let selected: Bool
    let accent: Color
    /// A row that can't be chosen: a faint ring on a faint fill, as the web's.
    var disabled = false

    var body: some View {
        ZStack {
            Circle()
                .fill(selected ? accent.opacity(0.12) : disabled ? Color.primary.opacity(0.05) : .clear)
            Circle()
                .strokeBorder(selected ? accent : Color.primary.opacity(disabled ? 0.1 : 0.3), lineWidth: 2)
            Circle()
                .fill(accent)
                .frame(width: 11, height: 11)
                .scaleEffect(selected ? 1 : 0.6)
                .opacity(selected ? 1 : 0)
        }
        .frame(width: 22, height: 22)
        .animation(.snappy(duration: 0.15), value: selected)
        .accessibilityHidden(true)
    }
}

/// A payment method as a small wallet card, every method the same size and
/// shape: the buyer's card as its brand's art, a pass or membership as the business's
/// small card (``ProductMiniCard``) — the web's `PaymentMethodArt`.
struct PaymentMethodTile: View {
    let method: PaymentMethodKind
    /// The card's width; its height keeps a wallet card's 44 × 28. The order
    /// summary sets it to its class line's avatar, so the two rows' text
    /// starts on one edge.
    var width: CGFloat = 44

    private var height: CGFloat { (width * 28 / 44).rounded() }

    @Environment(\.brandTheme) private var brand

    var body: some View {
        Group {
            switch method {
            case .card(let cardBrand):
                // The brand's own art, as the web's `PaymentCardTile`; the
                // face turns over when the brand changes.
                SessionsCardBrandTile(brand: cardBrand, width: width, height: height)
                    .shadow(color: .black.opacity(0.15), radius: 1.5, y: 1)
                    .animation(.easeInOut(duration: 0.2), value: cardBrand)
            case .pass(let name, let iconURL, let membership, let artURL, let remaining):
                // The business's small card, exactly as it is drawn everywhere
                // else — its own edge and shadow, nothing layered on top.
                ProductMiniCard(
                    kind: membership ? .membership : .pass,
                    issuer: ProductCardIssuer(name: name, iconURL: iconURL),
                    artURL: artURL,
                    remaining: remaining
                )
                .frame(width: width, height: height)
            case .giftCard(let name, let iconURL):
                ProductMiniCard(
                    kind: .giftCard,
                    issuer: ProductCardIssuer(name: name, iconURL: iconURL),
                    artURL: nil,
                    remaining: nil
                )
                .frame(width: width, height: height)
            }
        }
        .accessibilityHidden(true)
    }
}
